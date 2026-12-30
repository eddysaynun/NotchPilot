import AppKit
import PilotCore

if CommandLine.arguments.count == 3, ["--claude-quota", "--claude-quota-pass"].contains(CommandLine.arguments[1]) {
    let passThrough = CommandLine.arguments[1] == "--claude-quota-pass"
    let input = FileHandle.standardInput.readDataToEndOfFile()
    if let quota = try? JSONDecoder().decode(ClaudeQuota.self, from: input), !quota.limits.isEmpty {
        Bridge().sendQuota(agentID: CommandLine.arguments[2], quota: quota)
        if !passThrough {
            print(quota.limits.map { "\($0.shortWindow) \($0.used.rounded().formatted())%" }.joined(separator: " · "))
        }
    }
    if passThrough {
        // A renderer such as Ponytail can finish without reading stdin.
        signal(SIGPIPE, SIG_IGN)
        try? FileHandle.standardOutput.write(contentsOf: input)
    }
    exit(0)
}

if CommandLine.arguments.dropFirst().first == "--hook" {
    let bridge = Bridge()
    var data = Data()
    while data.count <= bridge.maxBytes {
        guard let chunk = try? FileHandle.standardInput.read(upToCount: 16384), !chunk.isEmpty else { break }
        data.append(chunk)
    }
    if CommandLine.arguments.count == 3, let id = CommandLine.arguments.last,
       let result = bridge.request(agentID: id, bytes: data), !result.isEmpty {
        FileHandle.standardOutput.write(result)
    }
    exit(0)
}

let app = NSApplication.shared
if CommandLine.arguments.count == 3 && CommandLine.arguments[1] == "--preview" {
    do {
        try MainActor.assumeIsolated { try preview(URL(fileURLWithPath: CommandLine.arguments[2])) }
        exit(0)
    } catch {
        FileHandle.standardError.write(Data("导出预览失败，\(error.localizedDescription)\n".utf8))
        exit(1)
    }
}
let lockURL = FileManager.default.temporaryDirectory.appendingPathComponent("notch-pilot.lock")
let lockFD = open(lockURL.path, O_CREAT | O_RDWR | O_NOFOLLOW, 0o600)
guard lockFD >= 0 && flock(lockFD, LOCK_EX | LOCK_NB) == 0 else { exit(0) }
let controller = MainActor.assumeIsolated { Controller() }
app.setActivationPolicy(.accessory)
app.delegate = controller
app.run()
