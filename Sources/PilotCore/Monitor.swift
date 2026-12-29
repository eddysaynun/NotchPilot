import Foundation

// One instance belongs to one serial queue. Read complete lines only, including after rotation.
final class Transcript {
    var session: Session
    var offset: UInt64 = 0
    var inode: UInt64 = 0
    var modified = Date.distantPast
    private var pending = Data()
    private var skipping = false
    private let maxLine = 4 * 1024 * 1024
    private let dates: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    init(_ agent: Agent, _ thread: String) { session = Session(agent: agent, thread: thread) }

    func update(_ url: URL, size: UInt64, number: UInt64, date: Date) {
        if inode != number || size < offset || (size == offset && modified != date) {
            session = Session(agent: session.agent, thread: session.thread)
            offset = 0
            pending.removeAll()
            skipping = false
            inode = number
        }
        modified = date
        guard offset < size, let file = try? FileHandle(forReadingFrom: url) else { return }
        defer { try? file.close() }
        do {
            try file.seek(toOffset: offset)
            while offset < size, let chunk = try file.read(upToCount: Int(min(size - offset, 512 * 1024))) {
                if chunk.isEmpty { break }
                offset += UInt64(chunk.count)
                var start = chunk.startIndex
                while start < chunk.endIndex {
                    let end = chunk[start...].firstIndex(of: 10) ?? chunk.endIndex
                    if pending.count + end - start > maxLine { skipping = true }
                    if !skipping { pending.append(chunk[start..<end]) }
                    if end < chunk.endIndex {
                        if !skipping { autoreleasepool { consume() } }
                        pending.removeAll(keepingCapacity: true)
                        skipping = false
                    }
                    start = end + 1
                }
            }
        } catch { return }
    }

    private func consume() {
        guard let record = try? JSONSerialization.jsonObject(with: pending) as? JSON else { return }
        let time = (record["timestamp"] as? String).flatMap(dates.date(from:)) ?? modified
        session.ingest(record, at: time)
    }
}

public final class Monitor {
    private let home: URL
    private let files = FileManager.default
    private var streams = [URL: Transcript]()
    private var indexes = [Agent: [String: String]]()
    private var indexDates = [Agent: Date]()
    private var lastScan = Date.distantPast

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser) { self.home = home }

    private func index(_ agent: Agent) {
        guard agent != .claude else { return }
        let url = home.appendingPathComponent(agent.folder + "/session_index.jsonl")
        guard let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
              date != indexDates[agent], let data = try? Data(contentsOf: url) else { return }
        var titles = [String: String]()
        for line in data.split(separator: 10) {
            guard let row = try? JSONSerialization.jsonObject(with: Data(line)) as? JSON,
                  let id = row["id"] as? String, let title = row["thread_name"] as? String else { continue }
            titles[id] = String(title.prefix(180))
        }
        indexes[agent] = titles
        indexDates[agent] = date
    }

    private func discover(_ agent: Agent, _ now: Date, full: Bool) {
        var base = home.appendingPathComponent(agent.folder + (agent == .claude ? "/projects" : "/sessions"))
        if !full && agent != .claude {
            let calendar = Calendar(identifier: .gregorian)
            base.appendPathComponent(String(format: "%04d/%02d/%02d", calendar.component(.year, from: now),
                                            calendar.component(.month, from: now), calendar.component(.day, from: now)))
        }
        let keys: [URLResourceKey] = [.isDirectoryKey, .contentModificationDateKey, .isRegularFileKey]
        guard let enumerator = files.enumerator(at: base, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else { return }
        for case let url as URL in enumerator {
            if url.hasDirectoryPath {
                if url.lastPathComponent == "subagents" || (agent == .claude && url.deletingLastPathComponent().path != base.path) {
                    enumerator.skipDescendants()
                }
                continue
            }
            guard url.pathExtension == "jsonl", streams[url] == nil,
                  let info = try? url.resourceValues(forKeys: Set(keys)), info.isRegularFile == true,
                  let date = info.contentModificationDate, now.timeIntervalSince(date) < 86400 else { continue }
            let stem = url.deletingPathExtension().lastPathComponent
            let id = agent == .claude ? stem : String(stem.suffix(36))
            if UUID(uuidString: id) != nil { streams[url] = Transcript(agent, id) }
        }
    }

    public func poll(now: Date = Date(), force: Bool = false, disabled: Set<Agent> = []) -> [Session] {
        let full = force || now.timeIntervalSince(lastScan) >= 25
        if full { lastScan = now }
        for agent in disabled {
            indexes.removeValue(forKey: agent)
            indexDates.removeValue(forKey: agent)
        }
        for agent in Agent.allCases where !disabled.contains(agent) {
            index(agent)
            discover(agent, now, full: full)
        }
        var result = [Session]()
        for (url, stream) in streams {
            guard !disabled.contains(stream.session.agent), let info = try? files.attributesOfItem(atPath: url.path),
                  let date = info[.modificationDate] as? Date, now.timeIntervalSince(date) < 86400,
                  let size = info[.size] as? UInt64, let number = info[.systemFileNumber] as? UInt64 else {
                streams.removeValue(forKey: url)
                continue
            }
            stream.update(url, size: size, number: number, date: date)
            var session = stream.session
            guard !session.hidden, session.updated != .distantPast else { continue }
            session.title = indexes[session.agent]?[session.thread] ?? ""
            if session.phase.live && now.timeIntervalSince(session.updated) > 900 { session.phase = .idle }
            result.append(session)
        }
        return result.sorted { $0.updated > $1.updated }
    }
}
