import CoreGraphics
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
    try config.setQuotaEnabled(true)
    check(config.quotaEnabled && !config.enabled, "Claude status line is separate from approvals")
    try config.setEnabled(true)
    try config.setQuotaEnabled(false)
    check(!config.quotaEnabled && config.enabled, "removing quota sync preserves approvals")
    try config.setEnabled(false)
    let original = "printf 'original: '; /bin/cat\n# multi-line renderer"
    let customStatus: JSON = ["type": "command", "command": original, "padding": 2]
    try json(["statusLine": customStatus]).write(to: config.url)
    let shared = HookConfig(agent: .claude, home: home, executable: home.appendingPathComponent("Pilot's App").path)
    try shared.setQuotaEnabled(true)
    let first = try Data(contentsOf: config.url)
    try shared.setQuotaEnabled(true)
    check(shared.quotaEnabled && (try? Data(contentsOf: config.url)) == first, "enable shared status line only once")
    var settings = try JSONSerialization.jsonObject(with: first) as! JSON
    let line = settings["statusLine"] as! JSON
    let renderer = line["command"] as! String
    check(renderer.contains(original) && line["padding"] as? Int == 2, "preserve status line options and command")
    let process = Process(), pipe = Pipe(), input = Pipe()
    process.executableURL = URL(fileURLWithPath: "/bin/sh")
    process.arguments = ["-c", renderer]
    process.standardInput = input
    process.standardOutput = pipe
    try process.run()
    input.fileHandleForWriting.write(Data("unchanged\n".utf8))
    try input.fileHandleForWriting.close()
    let output = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    check(process.terminationStatus == 0 && output == Data("original: unchanged\n".utf8), "renderer works if NotchPilot is moved")
    settings["later"] = true
    try json(settings).write(to: config.url)
    try shared.setQuotaEnabled(false)
    let unwrapped = try JSONSerialization.jsonObject(with: Data(contentsOf: config.url)) as! JSON
    check(!shared.quotaEnabled && (unwrapped["statusLine"] as? NSDictionary)?.isEqual(to: customStatus) == true &&
          unwrapped["later"] as? Bool == true, "disable restores command without rolling back newer edits")
    let unsupported = try json(["statusLine": ["type": "unsupported", "command": "unknown"]])
    try unsupported.write(to: config.url)
    check((try? shared.setQuotaEnabled(true)) == nil && (try? Data(contentsOf: config.url)) == unsupported,
          "keep unsupported status line types intact")

    let question: JSON = ["hook_event_name":"PreToolUse", "tool_name":"AskUserQuestion",
                          "tool_input": ["questions": [["question": "Which?", "options": [["label":"Swift"]]]]]]
    let bytes = try json(question)
    check(Approval(agent: .codex, bytes: bytes) == nil, "ignore unsupported event")
    let request = Approval(agent: .claude, bytes: bytes)!
    let answer = request.response(allow: true, answers: ["Which?":"Swift"])
    check(request.response(allow: true) == nil && answer != nil && String(decoding: answer!, as: UTF8.self).contains("answers"), "require explicit answers")
    check(request.response(allow: true, answers: ["Which?": " \n\t　"]) == nil, "blank custom text cannot answer an approval")
    let multiple = try json(["hook_event_name": "PreToolUse", "tool_name": "AskUserQuestion",
                              "tool_input": ["questions": [["question": "A", "options": []], ["question": "B", "options": []]]]])
    let form = Approval(agent: .claude, bytes: multiple)!
    check(!form.hasAllAnswers(["A": "Yes"]) && !form.hasAllAnswers(["A": "Yes", "B": " "])
          && form.hasAllAnswers(["A": "Yes", "B": "继续"]), "each question needs a non-blank answer")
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
    let selected = AccountQuotas(monitored: [.codex, .second, custom], sessions: sessions, preferredID: custom.id)
    check(selected.primary == third && selected.accounts == [a, b, third], "preferred quota leaves details in integration order")
    check(selected.additional == [a, b] && !selected.additionalWarning, "exclude selected account from count and warning")
    let paused = AccountQuotas(monitored: [.codex, custom], sessions: sessions, preferredID: Agent.second.id)
    check(paused.primary == a && paused.additional == [third] && paused.additionalWarning, "paused preference falls back to first monitored quota")
    let missing = AccountQuotas(monitored: [.codex, .second], sessions: [a], preferredID: Agent.second.id)
    check(missing.primary == a && missing.additional.isEmpty, "missing quota falls back without a placeholder")
}

func verifyPanelHover() {
    let frame = CGRect(x: -850, y: 867, width: 260, height: 33)
    func hit(_ x: CGFloat, _ y: CGFloat, expanded: Bool = false, gap: CGFloat = 180) -> Bool {
        PanelHover.contains(CGPoint(x: x, y: y), frame: frame, gap: gap, expanded: expanded)
    }
    check(hit(-720, 900) && hit(-720, 884) && hit(-720, 862), "notch center includes top edge and camera lip")
    check(hit(-830, 882) && hit(-610, 882) && !hit(-870, 882), "both visible wings without adjacent menu items")
    check(!hit(-720, 901) && !hit(-720, 860) && !hit(-830, 862) && !hit(-720, 862, gap: 0), "limit extra hover area to the notch")
    check(hit(-720, 900, expanded: true), "top edge stays inside after expanding")
    var hover = PanelHover()
    func update(_ t: Double, inside: Bool, open: Bool = false, hold: Bool = false, delay: Double? = 0.18) -> PanelHover.Action? {
        hover.update(inside: inside, expanded: open, delay: delay, keepOpen: hold, now: t)
    }
    check(update(0, inside: true) == nil && update(0.19, inside: true) == .expand, "expand after configured hover delay")
    check(update(1, inside: false, open: true) == nil && update(1.46, inside: false, open: true) == .collapse, "unfixed panel closes on leave")
    hover.dismissed(suppressHover: false)
    check(update(1.5, inside: true) == nil && update(1.7, inside: true) == .expand, "immediate re-entry after automatic collapse")
    hover.dismissed()
    check(update(2, inside: true) == nil && update(3, inside: true) == nil, "dismissal requires leaving before reopening")
    _ = update(4, inside: false)
    check(update(5, inside: true, delay: nil) == nil && update(6, inside: true, delay: nil) == nil, "respect disabled hover")
    hover.openedManually(now: 7)
    check(update(9, inside: false, open: true) == nil && update(10, inside: false, open: true) == .collapse, "shortcut gives time to reach panel without pinning")
    hover.openedManually(now: 11)
    _ = update(11.1, inside: true, open: true)
    _ = update(11.2, inside: false, open: true)
    check(update(11.7, inside: false, open: true) == .collapse, "entering cancels shortcut grace")
    check(update(20, inside: false, open: true, hold: true) == nil && update(30, inside: false, open: true, hold: true) == nil, "manual pin and approvals stay open")
}

let claudeStatus = try JSONDecoder().decode(ClaudeQuota.self, from: json([
    "session_id": "private", "rate_limits": ["five_hour": ["used_percentage": 28.5, "resets_at": 1800000000],
                                             "seven_day": ["used_percentage": 64]]
]))
check(claudeStatus.limits.map(\.minutes) == [300, 10080] && claudeStatus.limits.first?.resets?.timeIntervalSince1970 == 1800000000,
      "Claude status line quota windows and reset timestamp")
let encodedStatus = try JSONEncoder().encode(claudeStatus)
check(!String(decoding: encodedStatus, as: UTF8.self).contains("private"), "strip unrelated status data before IPC")
let noStatus = try JSONDecoder().decode(ClaudeQuota.self, from: Data("{}".utf8))
check(noStatus.limits.isEmpty, "missing subscription never reports zero usage")
let hermesStatus = try JSONDecoder().decode(HermesQuota.self, from: json([
    "windows": [
        ["label": "Session", "used_percent": 0, "resets_at": "2026-12-30T11:00:00+00:00"],
        ["label": "Current week", "used_percent": 75.5, "resets_at": "2026-12-31T11:00:00.123Z"],
        ["label": "Opus week", "used_percent": 99], ["label": "API key quota", "used_percent": 40],
        ["label": "Weekly", "used_percent": 51]
    ]
]))
check(hermesStatus.limits.map(\.used) == [0, 75.5] && hermesStatus.limits.allSatisfy { $0.resets != nil },
      "Hermes account windows exclude duplicates, model-specific limits and credit balances")

verifyPanelHover()
verifyQuotaCountdown()
try verifyQuotaDisplay()
try verifyFiles()
try verifyLogHealth()
try verifySessionQuery()
let customCodex = try verifyProfiles()
try verifySessionActions(customCodex)
verifyAccountQuotas(customCodex)
verifyNotices()
verifyNotificationChanges()
try verifyAlertSettings()
verifyNoticeHistory()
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
let receivedQuota = DispatchSemaphore(value: 0)
check(bridge.listen(agents: { Agent.defaults + [customCodex] }, quota: { agent, limits in
    if agent == .claude && limits == claudeStatus.limits { receivedQuota.signal() }
}) { request, reply in
    reply(request.agent == .claude ? nil : request.response(allow: request.agent == .second || request.agent == customCodex))
}, "private test socket")
DispatchQueue.global().async {
    bridge.sendQuota(agentID: Agent.claude.id, quota: claudeStatus)
    check(receivedQuota.wait(timeout: .now() + 1) == .success, "quota delivery without an approval prompt")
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
