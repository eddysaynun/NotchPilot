import Foundation
import PilotCore

func verifyProfiles() throws -> Agent {
    let fm = FileManager.default
    let home = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? fm.removeItem(at: home) }
    let id = UUID().uuidString
    let clients: [(Client, String, JSON)] = [
        (.codex, "2020/01/01/rollout-\(id).jsonl", ["type":"event_msg", "payload":["type":"task_started"]]),
        (.claude, "src/\(id).jsonl", ["type":"user", "message":["content":"Build"]]),
        (.copilot, "repo/events.jsonl", ["type":"user.message", "data":["content":"Build"]]),
        (.cursor, "src/agent-transcripts/id/id.jsonl", ["role":"user", "message":["content":[["type":"text","text":"Build"]]]]),
        (.hermes, "agent-run.jsonl", ["role":"user", "content":"Build"]),
        (.gemini, "project/chats/session-1.jsonl", ["type":"user", "content":[["text":"Build"]]]),
        (.pi, "dir/run.jsonl", ["type":"message", "message":["role":"user", "content":"Build"]]),
        (.openClaw, "main/sessions/thread.jsonl", ["type":"message", "message":["role":"user", "content":"Build"]])
    ]
    func write(_ file: URL, _ row: JSON) throws {
        try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try (json(row) + Data([10])).write(to: file)
    }
    for (client, file, row) in clients {
        let path = client.directory + (client == .codex || client == .claude ? "-work" : "")
        try write(home.appendingPathComponent(path + "/" + client.logs + "/" + file), row)
    }
    let agents = Agent.discover(in: home, excluding: [])
    check(agents.count == clients.count && Agent.discover(in: home, excluding: agents).isEmpty, "discover local clients without duplicates")
    var attachment = Session(agent: .codex, thread: id)
    attachment.ingest(["type":"event_msg","payload":["type":"user_message",
        "message":"# Files mentioned by the user:\n" + String(repeating: "x", count: 600) + "\n# My request:\nreview changes"]], at: Date())
    check(attachment.displayTitle == "review changes", "preview omits attachment headers")
    let monitor = Monitor(home: home)
    let sessions = monitor.poll(agents: agents)
    for (client, _, _) in clients {
        let session = sessions.first { $0.agent.client == client }
        check(session?.phase == .running && (client == .codex || session?.prompt == "Build"), "parse " + client.rawValue)
    }
    let replies: [(Client, JSON)] = [
        (.copilot, ["type":"assistant.message", "data":["content":"Done"]]),
        (.cursor, ["role":"assistant", "message":["content":[["type":"text", "text":"Done"]]]]),
        (.hermes, ["role":"assistant", "content":"Done", "finish_reason":"stop"]),
        (.gemini, ["type":"gemini","content":[["text":"Done"]]]),
        (.pi, ["type":"message","message":["role":"assistant","content":[["type":"text","text":"Done"]]]]),
        (.openClaw, ["type":"message","message":["role":"assistant","content":"Done"]])
    ]
    for (client, row) in replies {
        var session = sessions.first { $0.agent.client == client }!
        session.ingest(row, at: Date())
        check(session.phase == .done && session.reply == "Done", "completion " + client.rawValue)
    }
    let gemini = agents.first { $0.client == .gemini }!
    try write(gemini.logs(in: home).appendingPathComponent("project/chats/session-legacy.json"),
              ["messages":[["type":"user","content":"Build"],["type":"gemini","content":"Success"]]])
    check(monitor.poll(agents: agents).contains { $0.agent == gemini && $0.phase == .done && $0.reply == "Success" },
          "Gemini JSON history")
    let codex = agents.first { $0.client == .codex }!
    let renamed = try Agent.make(name: "Work's Codex", client: .codex, path: "~/.codex-work", existing: agents, editing: codex, home: home)
    check(codex.id == renamed.id && monitor.poll(agents: [renamed]).first?.agent == renamed, "rename drops stale monitor entries but keeps hook ID")
    let cfg = HookConfig(agent: renamed, home: home, executable: "/tmp/My App")
    try cfg.setEnabled(true)
    let file = try String(contentsOf: cfg.url, encoding: .utf8)
    check(cfg.enabled && file.contains(renamed.id) && !file.contains(renamed.name), "hook uses stable ID instead of display name")
    try cfg.setEnabled(false)
    let claude = agents.first { $0.client == .claude }!
    let q = try json(["hook_event_name":"PreToolUse","tool_name":"AskUserQuestion","tool_input":["questions":[["question":"Choose", "options":[]]]]])
    check(Approval(agent: claude, bytes: q) != nil, "second Claude profile handles questions")
    let alias = home.appendingPathComponent("alias")
    try fm.createSymbolicLink(at: alias, withDestinationURL: codex.root(in: home))
    check((try? Agent.make(name: "Alias", client: .codex, path: alias.path, existing: agents, home: home)) == nil, "reject aliased source directory")
    check((try? Agent.make(name: "Broken", client: .claude, path: "~/missing", existing: [], home: home)) == nil, "reject missing logs")
    let restored = try JSONDecoder().decode([Agent].self, from: JSONEncoder().encode(agents))
    check(restored == agents, "profile settings round trip")
    let unsupported = HookConfig(agent: gemini, home: home, executable: "test")
    check((try? unsupported.setEnabled(true)) == nil && !fm.fileExists(atPath: unsupported.url.path), "monitor-only sources never write hooks")
    check(monitor.poll(agents: []).isEmpty, "removal clears all monitored sessions")
    return renamed
}

func verifyNotices() {
    var notices = Notices()
    var a = Session(agent: .codex, thread: "a")
    a.phase = .done
    var b = Session(agent: .claude, thread: "b")
    b.phase = .waiting
    notices.append([a, b], seconds: 10, now: 0)
    notices.tick(inside: false, seconds: 10, now: 9)
    notices.tick(inside: true, seconds: 10, now: 9.1)
    notices.tick(inside: true, seconds: 10, now: 100)
    check(notices.current == a && notices.waiting == [b], "hover pauses dismissal")
    notices.tick(inside: false, seconds: 10, now: 101)
    notices.tick(inside: false, seconds: 10, now: 103.9)
    check(notices.current == a, "three seconds grace on leave")
    notices.tick(inside: false, seconds: 10, now: 104)
    check(notices.current == b && notices.waiting.isEmpty, "simultaneous notifications shown in order")
    b.phase = .done
    notices.append([b], seconds: 0, now: 105)
    notices.tick(inside: false, seconds: 0, now: 1000)
    check(notices.current == b && notices.waiting.isEmpty, "manual dismissal and updated task")
    notices.next(seconds: 0, now: 1001)
    check(notices.current == nil, "close last notification")
}
