import Foundation
import PilotCore

func check(_ ok: Bool, _ label: String) {
    guard ok else {
        FileHandle.standardError.write(Data(("FAIL " + label + "\n").utf8))
        exit(1)
    }
    print("PASS", label)
}

func json(_ obj: JSON) throws -> Data { try JSONSerialization.data(withJSONObject: obj) }

func verifyFiles() throws {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: home) }
    let base = home.appendingPathComponent(".codex/sessions/2026/01/01")
    try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    let id = UUID().uuidString
    let url = base.appendingPathComponent("rollout-" + id + ".jsonl")
    let index = home.appendingPathComponent(".codex/session_index.jsonl")
    try json(["id": id, "thread_name": "Test"]).write(to: index)
    let monitor = Monitor(home: home)
    var data = Data()
    func event(_ name: String, _ other: JSON = [:]) throws -> Data {
        var p = other
        p["type"] = name
        return try json(["type": "event_msg", "payload": p]) + Data([10])
    }
    data += try event("task_started")
    data += try event("user_message", ["message": "foo"])
    data += try event("token_count", ["rate_limits": ["primary": ["window_minutes": 300, "used_percent": 32.5]]])
    data += Data("bad-data\n".utf8)
    let done = try event("task_complete", ["last_agent_message": "完成"])
    data += done.dropLast(3)
    try data.write(to: url)
    var s = monitor.poll().first!
    check(s.phase == .running && s.prompt == "foo" && s.title == "Test", "partial line, corrupt input and title")
    check(s.activitySlots.count == 1, "coalesce activity within a half hour")
    check(s.limits.first?.used == 32.5, "quota parsing")
    let file = try FileHandle(forWritingTo: url)
    try file.seekToEnd()
    try file.write(contentsOf: done.suffix(3))
    try file.close()
    s = monitor.poll().first!
    check(s.phase == .done && s.reply == "完成", "incremental completion")
    check(monitor.poll(agents: []).isEmpty, "disabled monitor clears loaded sessions")
    check(monitor.poll(force: true).first?.title == "Test", "re-enabled monitor reads old directories")
    try event("task_started").write(to: url, options: .atomic)
    s = monitor.poll().first!
    check(s.phase == .running && s.reply.isEmpty, "file rotation")
    check(monitor.poll(now: Date().addingTimeInterval(920)).first?.phase == .idle, "inactive session")
    try FileManager.default.removeItem(at: url)
    check(monitor.poll().isEmpty, "removed transcript")

    var claude = Session(agent: .claude, thread: id)
    claude.ingest(["type": "user","message": ["content": "hello"]], at: Date())
    claude.ingest(["type":"assistant", "message":["content":[["type":"tool_use","name":"AskUserQuestion"]]]], at: Date())
    check(claude.phase == .waiting, "Claude waiting")
    claude.ingest(["type": "assistant", "message": ["stop_reason": "end_turn", "content": [["type": "text","text":"OK"]]]], at: Date())
    check(claude.phase == .done && claude.reply == "OK", "Claude completion")
    let config = HookConfig(agent: .claude, home: home, executable: "/tmp/Test App")
    try FileManager.default.createDirectory(at: config.url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let existing: JSON = ["test": true, "hooks": ["Stop": [["hooks": [["command": "keep"]]]]]]
    try json(existing).write(to: config.url)
    try config.setEnabled(true)
    try config.setEnabled(true)
    check(config.enabled, "enable hook twice")
    try config.setEnabled(false)
    let restored = try JSONSerialization.jsonObject(with: Data(contentsOf: config.url)) as! NSDictionary
    check(restored.isEqual(to: existing) && !config.enabled, "preserve unrelated hooks and settings")

    let question: JSON = ["hook_event_name":"PreToolUse", "tool_name":"AskUserQuestion",
                          "tool_input": ["questions": [["question": "Which?", "options": [["label":"Swift"]]]]]]
    let bytes = try json(question)
    check(Approval(agent: .codex, bytes: bytes) == nil, "ignore unsupported event")
    let request = Approval(agent: .claude, bytes: bytes)!
    let answer = request.response(allow: true, answers: ["Which?":"Swift"])
    check(request.response(allow: true) == nil && answer != nil && String(decoding: answer!, as: UTF8.self).contains("answers"), "require explicit answers")
}

func verifyQuotaCountdown() {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    func limit(_ seconds: Double?, minutes: Int = 10080) -> Limit {
        var primary: JSON = ["used_percent": 19.0, "window_minutes": minutes]
        if let seconds { primary["resets_at"] = now.timeIntervalSince1970 + seconds }
        var session = Session(agent: .codex, thread: "quota")
        let payload: JSON = ["type": "token_count", "rate_limits": ["primary": primary]]
        session.ingest(["type": "event_msg", "payload": payload], at: now)
        return session.limits[0]
    }
    check(limit(nil).shortWindow == "7d" && limit(nil, minutes: 300).shortWindow == "5h" &&
          limit(nil, minutes: 30).shortWindow == "30m", "quota window labels")
    let week = limit(6 * 86400 + 19 * 3600)
    check(week.resetCountdown(at: now) == "6d19h", "quota reset days and hours")
    check(limit(86400).resetCountdown(at: now) == "1d" && limit(86399).resetCountdown(at: now) == "23h59m", "quota reset day boundary")
    check(limit(20400).resetCountdown(at: now) == "5h40m" && limit(60).resetCountdown(at: now) == "1m", "quota reset hours and minutes")
    let last = limit(59)
    check(last.resetCountdown(at: now) == "59s" && last.resetCountdown(at: now.addingTimeInterval(58.8)) == "1s", "quota final minute")
    check(last.resetCountdown(at: now.addingTimeInterval(59)) == "待同步" && limit(-60).resetCountdown(at: now) == "待同步", "expired quota awaits new report")
    check(limit(nil).resetCountdown(at: now) == nil, "no countdown without a reset date")
}

func verifyAccountQuotas(_ custom: Agent) {
    func report(_ agent: Agent, _ used: Double, at time: Double) -> Session {
        var session = Session(agent: agent, thread: UUID().uuidString)
        let limit: JSON = ["window_minutes": 300, "used_percent": used]
        let event: JSON = ["type": "token_count", "rate_limits": ["primary": limit]]
        session.ingest(["type": "event_msg", "payload": event], at: Date(timeIntervalSince1970: time))
        return session
    }
    let a = report(.codex, 30, at: 20), b = report(.second, 20, at: 10)
    let third = report(custom, 96, at: 30)
    let sessions = [third, b, Session(agent: .claude, thread: "no-limits"), a, report(.codex, 15, at: 5)]
    func quotas(_ agents: [Agent]) -> AccountQuotas { AccountQuotas(monitored: agents, sessions: sessions) }
    check(quotas([.claude]).accounts.isEmpty, "no placeholders for clients without quota data")
    let single = quotas([.claude, custom])
    check(single.primary == third && single.additional.isEmpty, "one custom quota account")
    let pair = quotas([.second, .claude, .codex])
    check(pair.primary == b && pair.additional == [a], "latest quota per monitored account in integration order")
    let many = quotas([.codex, .claude, .second, custom])
    check(many.accounts == [a, b, third] && many.additional == [b, third] && many.additionalWarning, "third quota visible in details and overflow warning")
    check(quotas([.second, custom]).additionalWarning, "second account triggers overflow warning")
    check(!quotas([custom, .codex, .second]).additionalWarning, "overflow warning excludes primary account")
}

verifyQuotaCountdown()
try verifyFiles()
let customCodex = try verifyProfiles()
verifyAccountQuotas(customCodex)
verifyNotices()
if CommandLine.arguments.contains("--live") {
    let now = Date()
    let monitor = Monitor()
    let sessions = monitor.poll()
    print("Loaded", sessions.count, "sessions in", -now.timeIntervalSinceNow, "s")
    for agent in Agent.defaults {
        let group = sessions.filter { $0.agent == agent }
        print(agent.name, group.count, "total,", group.filter { $0.phase.live }.count, "active, quota:", group.first?.limits.map(\.used) ?? [])
    }
    let start = Date()
    _ = monitor.poll()
    print("Next read:", -start.timeIntervalSinceNow, "s")
}

let name = "pilot-check-\(getpid())"
let bridge = Bridge(name: name)
let fixture = try json(["hook_event_name":"PermissionRequest","tool_name":"Bash","tool_input":["command":"pwd"]])
check(bridge.request(agentID: Agent.codex.id, bytes: fixture) == nil, "no server leaves default prompt intact")
check(bridge.listen(agents: { Agent.defaults + [customCodex] }) { request, reply in
    reply(request.agent == .claude ? nil : request.response(allow: request.agent == .second || request.agent == customCodex))
}, "private test socket")
DispatchQueue.global().async {
    for (agent, match) in [(Agent.codex,"deny"),(.second,"allow"),(.claude,""),(customCodex,"allow")] {
        let result = bridge.request(agentID: agent.id, bytes: fixture)
        let value = String(decoding: result ?? Data(), as: UTF8.self)
        check(result != nil && (match.isEmpty ? value.isEmpty : value.contains(match)), "IPC " + agent.name)
    }
    check(bridge.request(agentID: "unknown", bytes: fixture)?.isEmpty == true, "unknown account gets no decision")
    try? FileManager.default.removeItem(at: FileManager.default.temporaryDirectory.appendingPathComponent(name + ".sock"))
    exit(0)
}
DispatchQueue.main.asyncAfter(deadline: .now() + 5) { check(false, "IPC timeout") }
dispatchMain()
