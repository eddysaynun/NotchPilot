import Foundation
import PilotCore

func verifySessionActions(_ account: Agent) throws {
    let thread = "project-name/agent-transcripts/log.jsonl"
    var focus = Session(agent: account, thread: thread)
    focus.prompt = "prompt-only"
    focus.reply = "reply-only"
    focus.cwd = "/tmp/secret-dir"
    focus.phase = .done
    var running = Session(agent: .codex, thread: thread)
    running.phase = .running
    var waiting = Session(agent: .second, thread: "waiting")
    waiting.phase = .waiting
    var stars = StarredSessions()
    stars.toggle(focus)
    let encoded = try JSONEncoder().encode(stars)
    let stored = String(decoding: encoded, as: UTF8.self)
    check(![thread, "project-name", "jsonl", focus.prompt, focus.reply, focus.cwd, account.name].contains(where: stored.contains),
          "star storage contains no transcript names, directories or content")
    let restored = try JSONDecoder().decode(StarredSessions.self, from: encoded)
    check(restored.contains(focus) && !restored.contains(running), "star round trip isolates accounts")
    var renamed = try JSONSerialization.jsonObject(with: JSONEncoder().encode(account)) as! JSON
    renamed["name"] = "New Name"
    let accountAfterRename = try JSONDecoder().decode(Agent.self, from: json(renamed))
    let reopened = Session(agent: accountAfterRename, thread: thread)
    check(restored.contains(reopened) && reopened.privateLabel == focus.privateLabel && running.privateLabel != focus.privateLabel,
          "opaque private labels and stars survive renaming")
    let sessions = [running, focus, waiting]
    var query = SessionQuery()
    check(query.results(in: sessions, privacy: false, stars: stars).rows == [waiting, focus, running],
          "waiting takes precedence over starred sessions")
    query.onlyStarred = true
    check(query.results(in: sessions, privacy: true, stars: stars).rows == [focus],
          "star filtering works without title access")
    query.status = .live
    check(query.results(in: sessions, privacy: false, stars: stars).rows.isEmpty,
          "star filtering combines with status")
    stars.toggle(focus)
    check(stars == StarredSessions(), "unstar removes unused account entry")
    stars.toggle(running)
    stars.toggle(focus)
    check(stars.count == 2, "session mark count includes separate accounts")
    stars.removeAccount(account.id)
    check(stars.count == 1 && !stars.contains(focus) && stars.contains(running), "detach drops only the removed account's stars")
    check(SessionField.allCases.compactMap { $0.value(in: focus, privacy: false) } == [focus.prompt, focus.reply, focus.cwd, thread],
          "only offer the displayed excerpts, folder and ID for copying")
    check(SessionField.allCases.allSatisfy { $0.value(in: focus, privacy: true) == nil },
          "privacy disallows copying every sensitive field including relative file IDs")
    check(SessionField.allCases.compactMap { $0.value(in: running, privacy: false) } == [thread],
          "empty excerpts do not overwrite clipboard contents")
}
