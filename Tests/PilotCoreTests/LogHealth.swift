import Foundation
import PilotCore

func verifyLogHealth() throws {
    let files = FileManager.default
    let home = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? files.removeItem(at: home) }
    let logs = Agent.codex.logs(in: home)
    let index = Agent.codex.root(in: home).appendingPathComponent("session_index.jsonl")
    try files.createDirectory(at: logs, withIntermediateDirectories: true)
    let monitor = Monitor(home: home)
    let id = UUID().uuidString
    let old = logs.appendingPathComponent("a-\(id).jsonl")
    let current = logs.appendingPathComponent("b-\(id).jsonl")
    let now = Date().timeIntervalSince1970
    func event(_ payload: JSON, at time: Double) throws -> Data {
        try json(["type": "event_msg", "payload": payload, "timestamp": time]) + Data([10])
    }
    func scan(_ force: Bool = false) -> [Session] { monitor.poll(force: force, agents: [.codex]) }
    func stats() -> LogHealth? { monitor.health[Agent.codex.id] }
    let quota: JSON = ["primary": ["used_percent": 42.0, "window_minutes": 300]]
    try event(["type": "token_count", "rate_limits": quota], at: now - 3600).write(to: old)
    let done = try event(["type": "task_complete", "last_agent_message": "ok"], at: now)
    let bad = Data(" \r\n\nnot-json\n".utf8) + Data(repeating: 65, count: 4 * 1024 * 1024 + 1) + Data([10])
    try (bad + done + Data("{".utf8)).write(to: current)
    try json(["id": id, "thread_name": "Indexed"]).write(to: index)
    let result = scan()
    check(result.count == 1 && result[0].phase == .done && result[0].title == "Indexed" && result[0].reply == "ok",
          "duplicate files return the latest thread once")
    check(result[0].activitySlots.count == 2 && result[0].limits.first?.used == 42,
          "merging duplicate threads retains activity and last quota")
    check(stats()?.files == 2 && stats()?.duplicates == 1 && stats()?.skipped == 2 && stats()?.unreadable == 0,
          "count invalid and oversized records, not blanks or incomplete tails")
    try files.removeItem(at: index)
    check(scan().first?.title == "" && stats()?.skipped == 2, "deleted title index and stable skip counts")
    try files.removeItem(at: old)
    check(scan().first?.limits.isEmpty == true && stats()?.duplicates == 0, "removed copy leaves no stale merged data")
    try event(["type": "task_started"], at: 1e150).write(to: current, options: .atomic)
    let rotated = scan().first
    check(rotated?.phase == .running && abs(rotated!.updated.timeIntervalSinceNow) < 30 && stats()?.skipped == 0,
          "rotation resets counters and an impossible timestamp uses file time")
    for (stamp, fraction) in [("2024-01-01T00:00:00Z", 0.0), ("2024-01-01T00:00:00.123456Z", 0.123456),
                              ("2024-01-01T08:00:00.500+08:00", 0.5)] {
        let row = try json(["type": "event_msg", "timestamp": stamp, "payload": ["type": "task_complete"]])
        try (row + Data([10])).write(to: current, options: .atomic)
        let actual = scan().first?.updated.timeIntervalSince1970 ?? 0
        check(abs(actual - 1704067200 - fraction) < 0.001, "read ISO timestamp " + stamp)
    }

    let folder = Agent.claude.logs(in: home).appendingPathComponent("test")
    try files.createDirectory(at: folder, withIntermediateDirectories: true)
    let first = folder.appendingPathComponent(id + ".jsonl")
    let line = try json(["type": "user", "message": ["content": "Hi"]]) + Data([10])
    try line.write(to: first)
    let accounts: [Agent] = [.codex, .claude]
    check(monitor.poll(agents: accounts).count == 2, "identical thread IDs across accounts stay separate")
    let file = try FileHandle(forWritingTo: first)
    try file.seekToEnd()
    try file.write(contentsOf: json(["type": "assistant", "message": ["stop_reason": "end_turn"]]) + Data([10]))
    try file.close()
    check(monitor.poll(agents: accounts).first { $0.agent == .claude }?.phase == .done,
          "unchanged folder still polls tracked files")
    try line.write(to: folder.appendingPathComponent(UUID().uuidString + ".jsonl"))
    try files.setAttributes([.modificationDate: Date().addingTimeInterval(-5)], ofItemAtPath: folder.path)
    check(monitor.poll(agents: accounts).count == 3, "directory change discovers new files between full scans")

    // File writes need not change the parent directory timestamp. Even when
    // the folder stays cached, a resumed log must reappear on the next sweep.
    let sweep = Date()
    let resumed = folder.appendingPathComponent(UUID().uuidString + ".jsonl")
    try line.write(to: resumed)
    try files.setAttributes([.modificationDate: sweep.addingTimeInterval(-90000)], ofItemAtPath: resumed.path)
    check(monitor.poll(now: sweep, force: true, agents: accounts).count == 3, "old transcripts start outside the 24-hour window")
    let handle = try FileHandle(forWritingTo: resumed)
    try handle.seekToEnd()
    try handle.write(contentsOf: json(["type": "assistant", "message": ["stop_reason": "end_turn"]]) + Data([10]))
    try handle.close()
    try files.setAttributes([.modificationDate: sweep.addingTimeInterval(1)], ofItemAtPath: resumed.path)
    let incremental = monitor.poll(now: sweep.addingTimeInterval(24), agents: accounts)
    let since = monitor.lastFullScan
    check(incremental.count == 3 && since == sweep, "unchanged leaf directory stays cached between sweeps")
    let next = sweep.addingTimeInterval(25)
    let discovered = monitor.poll(now: next, agents: accounts)
    check(discovered.count == 4, "periodic full scan rediscovers a resumed old file")
    func changes(_ pause: Date?) -> [Session] {
        Notices.changes(from: incremental, to: discovered, since: since, now: next, pausedUntil: pause) { $0.phase == .done }
    }
    check(changes(nil).map(\.thread) == [resumed.deletingPathExtension().lastPathComponent],
          "a resumed task completed between full scans notifies when rediscovered")
    check(changes(sweep.addingTimeInterval(10)).isEmpty, "late discovery respects a snooze that already ended")
    try files.setAttributes([.modificationDate: sweep.addingTimeInterval(-90000)], ofItemAtPath: resumed.path)
    check(monitor.poll(now: sweep.addingTimeInterval(26), agents: accounts).count == 3,
          "tracked logs expire even inside a cached directory")
    try files.setAttributes([.modificationDate: sweep.addingTimeInterval(27)], ofItemAtPath: resumed.path)
    check(monitor.poll(now: sweep.addingTimeInterval(27), force: true, agents: accounts).count == 4,
          "manual refresh rediscovers old files without waiting for the next sweep")

    let ask = try json(["type": "response_item", "payload": ["type": "function_call", "name": "request_user_input", "call_id": "q"]])
    try (ask + Data([10])).write(to: current, options: .atomic)
    let quiet = monitor.poll(now: sweep.addingTimeInterval(1800), agents: accounts)
    check(quiet.first { $0.agent == .codex }?.phase == .waiting, "silence while waiting for a person is not inactivity")
    check(quiet.contains { $0.agent == .claude && $0.phase == .idle },
          "silent running tasks still time out")
    check(monitor.poll(agents: []).isEmpty && monitor.health.isEmpty, "disabling all monitors removes diagnostics")
}
