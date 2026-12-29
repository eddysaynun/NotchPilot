import Foundation


// One same-user, same-binary Unix connection per interactive request. Closing it
// without returning a decision delegates to the original client.
public struct Bridge {
    let path: String
    public init(name: String = "notch-pilot") {
        path = FileManager.default.temporaryDirectory.appendingPathComponent(name + ".sock").path
    }
    public let maxBytes = 128 * 1024
    private func endpoint(_ operation: (UnsafePointer<sockaddr>, socklen_t) -> Int32) -> Int32 {
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        guard path.utf8.count < MemoryLayout.size(ofValue: addr.sun_path) else { return -1 }
        withUnsafeMutableBytes(of: &addr.sun_path) { $0.copyBytes(from: path.utf8) }
        let length = socklen_t(MemoryLayout<sockaddr_un>.size)
        addr.sun_len = UInt8(length)
        return withUnsafePointer(to: &addr) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { operation($0, length) }
        }
    }

    private func trusted(_ fd: Int32) -> Bool {
        var uid = uid_t(), gid = gid_t(), pid = pid_t()
        var length = socklen_t(MemoryLayout<pid_t>.size)
        func binary(_ pid: pid_t) -> String? {
            var bytes = [CChar](repeating: 0, count: 4096)
            return proc_pidpath(pid, &bytes, 4096) > 0 ? String(cString: bytes) : nil
        }
        guard getpeereid(fd, &uid, &gid) == 0, uid == getuid(),
              getsockopt(fd, SOL_LOCAL, LOCAL_PEERPID, &pid, &length) == 0,
              let selfPath = binary(getpid()), selfPath == binary(pid) else { return false }
        var flag: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &flag, 4)
        var timeout = timeval(tv_sec: 3, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        return true
    }

    private func sendAll(_ data: Data, _ fd: Int32) -> Bool {
        data.withUnsafeBytes { bytes in
            var off = 0
            while off < bytes.count {
                let n = Darwin.send(fd, bytes.baseAddress!.advanced(by: off), bytes.count - off, 0)
                guard n > 0 else { return false }
                off += n
            }
            return true
        }
    }
    private func readAll(_ fd: Int32, seconds: Int) -> Data? {
        var timeout = timeval(tv_sec: seconds, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        var buffer = [UInt8](repeating: 0, count: 8192)
        var result = Data()
        while result.count <= maxBytes * 2 {
            let n = recv(fd, &buffer, buffer.count, 0)
            if n == 0 { return result }
            if n < 0 { break }
            result.append(buffer, count: n)
        }
        return nil
    }

    public func request(agentID: String, bytes: Data) -> Data? {
        exchange(agentID: agentID, bytes: bytes, timeout: 58)
    }
    private func exchange(agentID: String, bytes: Data, timeout: Int) -> Data? {
        guard bytes.count <= maxBytes else { return nil }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        guard endpoint({ connect(fd, $0, $1) }) == 0, trusted(fd),
              sendAll(Data((agentID + "\n").utf8) + bytes, fd) else { return nil }
        shutdown(fd, SHUT_WR)
        return readAll(fd, seconds: timeout)
    }

    public func sendQuota(agentID: String, quota: ClaudeQuota) {
        guard let data = try? JSONEncoder().encode(quota) else { return }
        _ = exchange(agentID: "quota:" + agentID, bytes: data, timeout: 1)
    }

    public func listen(agents: @escaping () -> [Agent], quota: @escaping (Agent, [Limit]) -> Void = { _,_ in },
                       _ receive: @escaping (Approval, @escaping (Data?) -> Void) -> Void) -> Bool {
        let server = socket(AF_UNIX, SOCK_STREAM, 0)
        guard server >= 0 else { return false }
        unlink(path)
        guard endpoint({ bind(server, $0, $1) }) == 0, chmod(path, 0o600) == 0, Darwin.listen(server, 6) == 0 else {
            close(server)
            return false
        }
        DispatchQueue.global(qos: .utility).async {
            while true {
                let fd = accept(server, nil, nil)
                if fd < 0 { if errno == EINTR { continue }; break }
                DispatchQueue.global(qos: .utility).async {
                    guard self.trusted(fd), let data = self.readAll(fd, seconds: 2), let sep = data.firstIndex(of: 10) else {
                        close(fd)
                        return
                    }
                    let id = String(decoding: data[..<sep], as: UTF8.self)
                    DispatchQueue.main.async {
                        if id.hasPrefix("quota:") {
                            defer { close(fd) }
                            guard let agent = agents().first(where: { $0.client == .claude && $0.id == id.dropFirst(6) }),
                                  let report = try? JSONDecoder().decode(ClaudeQuota.self, from: data.suffix(from: sep + 1))
                            else { return }
                            quota(agent, report.limits)
                            return
                        }
                        guard let agent = agents().first(where: { $0.id == id }),
                              let request = Approval(agent: agent, bytes: data.suffix(from: sep + 1)) else {
                            close(fd)
                            return
                        }
                        receive(request) { result in
                            if let result, Date() < request.deadline { _ = self.sendAll(result, fd) }
                            close(fd)
                        }
                    }
                }
            }
        }
        return true
    }
}
