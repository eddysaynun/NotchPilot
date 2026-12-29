import Foundation

// Counts only. Diagnostics must not retain paths, messages or individual records.
public struct LogHealth: Equatable {
    public fileprivate(set) var files = 0
    public fileprivate(set) var unreadable = 0
    public fileprivate(set) var skipped = 0
    public fileprivate(set) var duplicates = 0

    public init(files: Int = 0, unreadable: Int = 0, skipped: Int = 0, duplicates: Int = 0) {
        self.files = files
        self.unreadable = unreadable
        self.skipped = skipped
        self.duplicates = duplicates
    }
}

// One instance belongs to one serial queue. Read complete lines only, including after rotation.
final class Transcript {
    var session: Session
    var offset: UInt64 = 0
    private var inode: UInt64?
    var modified = Date.distantPast
    private(set) var skipped = 0
    private(set) var unreadable = false
    private var pending = Data()
    private var skipping = false
    private let maxLine = 4 * 1024 * 1024
    private static let fractional = Date.ISO8601FormatStyle(includingFractionalSeconds: true)

    init(_ agent: Agent, _ thread: String) { session = Session(agent: agent, thread: thread) }

    func update(_ url: URL, size: UInt64, number: UInt64, date: Date) {
        let snapshot = url.pathExtension == "json"
        if snapshot && number == inode && date == modified && size == offset && !unreadable { return }
        if snapshot || inode != number || size < offset || (size == offset && modified != date) {
            // The initial session is already empty. Only rebuild it on a re-read.
            if inode != nil { session = Session(agent: session.agent, thread: session.thread) }
            offset = 0
            pending.removeAll()
            skipping = false
            skipped = 0
            inode = number
        }
        modified = date
        unreadable = false
        if snapshot {
            offset = size
            guard size <= 16 * 1024 * 1024 else { skipped = 1; return }
            guard let data = try? Data(contentsOf: url) else { unreadable = true; return }
            guard let record = try? JSONSerialization.jsonObject(with: data) as? JSON else { skipped = 1; return }
            if session.agent.client == .gemini, let rows = record["messages"] as? [JSON] {
                if record["kind"] as? String == "subagent" { session.hidden = true; return }
                for row in rows { ingest(row) }
            } else { ingest(record) }
            return
        }
        guard offset < size else { return }
        guard let file = try? FileHandle(forReadingFrom: url) else { unreadable = true; return }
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
                        if skipping { skipped += 1 }
                        else if !pending.isEmpty { autoreleasepool { consume() } }
                        // Avoid retaining a multi-megabyte buffer per open log.
                        pending.removeAll(keepingCapacity: pending.count <= 64 * 1024)
                        skipping = false
                    }
                    start = end + 1
                }
            }
        } catch { unreadable = true }
    }

    private func consume() {
        guard let record = try? JSONSerialization.jsonObject(with: pending) as? JSON else {
            if !pending.allSatisfy({ $0 == 32 || $0 == 9 || $0 == 13 }) { skipped += 1 }
            return
        }
        ingest(record)
    }

    private func ingest(_ record: JSON) {
        let time: Date
        if let number = record["timestamp"] as? Double {
            time = Date(timeIntervalSince1970: number > 1e11 ? number / 1000 : number)
        } else if let stamp = record["timestamp"] as? String {
            time = (try? Self.fractional.parse(stamp)) ?? (try? Date(stamp, strategy: .iso8601)) ?? modified
        } else { time = modified }
        // A broken timestamp must not overflow a chart slot or keep a task active forever.
        session.ingest(record, at: time > .distantPast && time <= modified.addingTimeInterval(300) ? time : modified)
    }
}

public final class Monitor {
    public private(set) var health = [String: LogHealth]()
    private let home: URL
    private let files = FileManager.default
    private var streams = [URL: Transcript]()
    private var indexes = [Agent: [String: String]]()
    private struct IndexStamp: Equatable {
        let date: Date
        let size: Int?
        let number: UInt64?
    }
    private var indexStamps = [Agent: IndexStamp]()
    private var leafDates = [URL: Date]()
    private var tracked = Set<Agent>()
    public private(set) var lastFullScan = Date.distantPast

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser) { self.home = home }

    private func index(_ agent: Agent) {
        guard agent.client == .codex else { return }
        let url = agent.root(in: home).appendingPathComponent("session_index.jsonl")
        guard let info = try? files.attributesOfItem(atPath: url.path),
              let date = info[.modificationDate] as? Date else {
            indexes[agent] = nil
            indexStamps[agent] = nil
            return
        }
        let stamp = IndexStamp(date: date, size: info[.size] as? Int, number: info[.systemFileNumber] as? UInt64)
        guard stamp != indexStamps[agent], let data = try? Data(contentsOf: url) else { return }
        var titles = [String: String]()
        for line in data.split(separator: 10) {
            guard let row = try? JSONSerialization.jsonObject(with: Data(line)) as? JSON,
                  let id = row["id"] as? String, let title = row["thread_name"] as? String else { continue }
            titles[id] = String(title.prefix(180))
        }
        indexes[agent] = titles
        indexStamps[agent] = stamp
    }

    // Already tracked files are always polled. Only skip listing unchanged leaf
    // folders, and forget this cache on full scans to find resumed old files.
    private func unchanged(_ directory: URL) -> Bool {
        guard let date = try? directory.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else { return false }
        return leafDates.updateValue(date, forKey: directory) == date
    }

    private func discover(_ agent: Agent, _ now: Date, full: Bool) {
        var base = agent.logs(in: home)
        if !full && agent.client == .codex {
            let calendar = Calendar(identifier: .gregorian)
            base.appendPathComponent(String(format: "%04d/%02d/%02d", calendar.component(.year, from: now),
                                            calendar.component(.month, from: now), calendar.component(.day, from: now)))
        }
        if agent.client == .hermes && unchanged(base) { return }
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
                let leaf: Bool
                switch agent.client {
                case .claude, .copilot, .pi: leaf = depth == 1
                case .gemini, .openClaw: leaf = depth == 2
                case .cursor: leaf = depth == 3
                case .codex, .hermes: leaf = false
                }
                if skip || url.lastPathComponent == "subagents" || (leaf && unchanged(url)) {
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
        let full = force || enabled != tracked || now < lastFullScan || now.timeIntervalSince(lastFullScan) >= 25
        if full { lastFullScan = now; leafDates.removeAll(keepingCapacity: true) }
        for agent in tracked.subtracting(enabled) {
            indexes.removeValue(forKey: agent)
            indexStamps.removeValue(forKey: agent)
        }
        if enabled != tracked {
            streams = streams.filter { enabled.contains($0.value.session.agent) }
            tracked = enabled
        }
        for agent in agents {
            index(agent)
            discover(agent, now, full: full)
        }
        var result = [String: (session: Session, url: URL)]()
        health = [:]
        for agent in agents { health[agent.id] = LogHealth() }
        for (url, stream) in streams {
            guard let info = try? files.attributesOfItem(atPath: url.path),
                  let date = info[.modificationDate] as? Date, now.timeIntervalSince(date) < 86400,
                  let size = info[.size] as? UInt64, let number = info[.systemFileNumber] as? UInt64 else {
                streams.removeValue(forKey: url)
                continue
            }
            stream.update(url, size: size, number: number, date: date)
            var session = stream.session
            let account = session.agent.id
            health[account]?.files += 1
            health[account]?.skipped += stream.skipped
            if stream.unreadable { health[account]?.unreadable += 1 }
            guard !session.hidden, session.updated != .distantPast else { continue }
            var source = url
            if let previous = result[session.id] {
                health[account]?.duplicates += 1
                var other = previous.session
                if other.updated > session.updated || (other.updated == session.updated && previous.url.path < url.path) {
                    swap(&session, &other)
                    source = previous.url
                }
                session.mergeHistory(from: other)
            }
            if let title = indexes[session.agent]?[session.thread] { session.title = title }
            if session.phase == .running && now.timeIntervalSince(session.updated) > 900 { session.phase = .idle }
            result[session.id] = (session, source)
        }
        return result.values.map(\.session).sorted {
            $0.updated == $1.updated ? $0.id < $1.id : $0.updated > $1.updated
        }
    }
}
