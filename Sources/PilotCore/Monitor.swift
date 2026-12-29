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
        if url.pathExtension == "json" {
            guard (number != inode || date != modified || size != offset), size <= 16 * 1024 * 1024,
                  let data = try? Data(contentsOf: url), let record = try? JSONSerialization.jsonObject(with: data) as? JSON else { return }
            inode = number
            modified = date
            offset = size
            session = Session(agent: session.agent, thread: session.thread)
            if session.agent.client == .gemini, let rows = record["messages"] as? [JSON] {
                if record["kind"] as? String == "subagent" { session.hidden = true; return }
                for row in rows { ingest(row) }
            } else { ingest(record) }
            return
        }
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
        ingest(record)
    }

    private func ingest(_ record: JSON) {
        let time: Date
        if let number = record["timestamp"] as? Double {
            time = Date(timeIntervalSince1970: number > 1e11 ? number / 1000 : number)
        } else if let stamp = record["timestamp"] as? String {
            time = dates.date(from: stamp) ?? (try? Date(stamp, strategy: .iso8601)) ?? modified
        } else { time = modified }
        session.ingest(record, at: time)
    }
}

public final class Monitor {
    private let home: URL
    private let files = FileManager.default
    private var streams = [URL: Transcript]()
    private var indexes = [Agent: [String: String]]()
    private var indexDates = [Agent: Date]()
    private var tracked = Set<Agent>()
    private var lastScan = Date.distantPast

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser) { self.home = home }

    private func index(_ agent: Agent) {
        guard agent.client == .codex else { return }
        let url = agent.root(in: home).appendingPathComponent("session_index.jsonl")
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
        var base = agent.logs(in: home)
        if !full && agent.client == .codex {
            let calendar = Calendar(identifier: .gregorian)
            base.appendPathComponent(String(format: "%04d/%02d/%02d", calendar.component(.year, from: now),
                                            calendar.component(.month, from: now), calendar.component(.day, from: now)))
        }
        let keys: [URLResourceKey] = [.isDirectoryKey, .contentModificationDateKey, .isRegularFileKey]
        guard let enumerator = files.enumerator(at: base, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else { return }
        for case let url as URL in enumerator {
            if url.hasDirectoryPath {
                let parent = url.deletingLastPathComponent()
                let depth = enumerator.level
                let skip: Bool
                switch agent.client {
                case .claude, .copilot, .pi: skip = depth > 1
                case .hermes: skip = true
                case .gemini: skip = depth > 1 && (depth > 2 || url.lastPathComponent != "chats")
                case .openClaw: skip = depth > 1 && (depth > 2 || url.lastPathComponent != "sessions")
                case .cursor: skip = depth > 3 || (depth == 2 && url.lastPathComponent != "agent-transcripts") ||
                        (depth == 3 && parent.lastPathComponent != "agent-transcripts")
                case .codex: skip = false
                }
                if skip || url.lastPathComponent == "subagents" {
                    enumerator.skipDescendants()
                }
                continue
            }
            let snapshot = url.pathExtension == "json" && agent.client == .gemini
            guard (url.pathExtension == "jsonl" || snapshot), streams[url] == nil,
                  let info = try? url.resourceValues(forKeys: Set(keys)), info.isRegularFile == true,
                  let date = info.contentModificationDate, now.timeIntervalSince(date) < 86400 else { continue }
            let stem = url.deletingPathExtension().lastPathComponent
            let parent = url.deletingLastPathComponent()
            let id: String
            switch agent.client {
            case .codex, .claude:
                id = agent.client == .codex ? String(stem.suffix(36)) : stem
                guard UUID(uuidString: id) != nil else { continue }
            case .copilot:
                guard stem == "events", enumerator.level == 2 else { continue }
                id = parent.lastPathComponent
            default:
                if agent.client == .gemini && (!stem.hasPrefix("session-") || parent.lastPathComponent != "chats") { continue }
                if agent.client == .openClaw && parent.lastPathComponent != "sessions" { continue }
                if agent.client == .cursor && !url.pathComponents.contains("agent-transcripts") { continue }
                id = url.pathComponents.suffix(enumerator.level).joined(separator: "/")
            }
            streams[url] = Transcript(agent, id)
        }
    }

    public func poll(now: Date = Date(), force: Bool = false, agents: [Agent] = Agent.defaults) -> [Session] {
        let enabled = Set(agents)
        let full = force || enabled != tracked || now.timeIntervalSince(lastScan) >= 25
        if full { lastScan = now }
        for agent in tracked.subtracting(enabled) {
            indexes.removeValue(forKey: agent)
            indexDates.removeValue(forKey: agent)
        }
        if enabled != tracked {
            streams = streams.filter { enabled.contains($0.value.session.agent) }
            tracked = enabled
        }
        for agent in agents {
            index(agent)
            discover(agent, now, full: full)
        }
        var result = [Session]()
        for (url, stream) in streams {
            guard let info = try? files.attributesOfItem(atPath: url.path),
                  let date = info[.modificationDate] as? Date, now.timeIntervalSince(date) < 86400,
                  let size = info[.size] as? UInt64, let number = info[.systemFileNumber] as? UInt64 else {
                streams.removeValue(forKey: url)
                continue
            }
            stream.update(url, size: size, number: number, date: date)
            var session = stream.session
            guard !session.hidden, session.updated != .distantPast else { continue }
            if let title = indexes[session.agent]?[session.thread] { session.title = title }
            if session.phase.live && now.timeIntervalSince(session.updated) > 900 { session.phase = .idle }
            result.append(session)
        }
        return result.sorted { $0.updated > $1.updated }
    }
}
