import Foundation
import PilotCore

func verifyNotificationChanges() {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    func stamp(_ offset: Double) -> Date { now.addingTimeInterval(offset) }
    func event(_ name: String) -> JSON { ["type": "event_msg", "payload": ["type": name]] }
    var prior = Session(agent: .codex, thread: "fast")
    prior.ingest(event("task_started"), at: stamp(-10))
    prior.ingest(event("task_complete"), at: stamp(-6))
    var current = prior
    current.ingest(event("task_started"), at: stamp(-1))
    current.ingest(event("task_complete"), at: stamp(-0.5))
    func changes(_ old: [Session], _ new: [Session], pause: Date? = nil) -> [Session] {
        Notices.changes(from: old, to: new, since: stamp(-2), now: now, pausedUntil: pause) { $0.phase == .done }
    }
    check(changes([prior], [current]) == [current], "a second short turn finishing between polls still notifies")
    check(changes([], [prior, current]) == [current], "newly found old tasks are not replayed")
    check(Notices.changes(from: [], to: [current], since: nil, now: now, pausedUntil: nil) { _ in true }.isEmpty,
          "first scan never sends notifications")
    check(changes([prior], [current], pause: stamp(600)).isEmpty, "active snooze suppresses task events")
    check(changes([prior], [current], pause: stamp(-0.25)).isEmpty, "waking after a snooze skips its events")
    check(changes([prior], [current], pause: stamp(-0.5)) == [current], "events at the resume boundary are delivered")
    var metadata = current
    metadata.ingest(event("token_count"), at: now)
    metadata.title = "New title"
    check(changes([current], [metadata]).isEmpty, "quota and title updates do not re-notify")
    check(changes([prior], [metadata], pause: stamp(-0.25)).isEmpty,
          "post-pause metadata does not revive a quiet completion")
    let stale = Notices.changes(from: [prior], to: [metadata], since: stamp(-2), now: stamp(50), pausedUntil: nil) { _ in true }
    check(stale.isEmpty, "expired events do not replay after a long sleep")
    let ignored = Notices.changes(from: [prior], to: [current], since: stamp(-2), now: now, pausedUntil: nil) { _ in false }
    check(ignored.isEmpty, "notification policy applies to fast tasks")
    var queue = Notices()
    var pending = Session(agent: .claude, thread: "q")
    pending.phase = .waiting
    let deleted = Session(agent: .second, thread: "removed")
    queue.append([pending, deleted, current], seconds: 0, now: 0)
    pending.phase = .running
    queue.reconcile(with: [pending, metadata], seconds: 0, now: 10) { _ in true }
    check(queue.current == metadata && queue.waiting.isEmpty, "remove resumed and deleted tasks even on manual dismissal")
    queue.reconcile(with: [metadata], seconds: 0, now: 11) { _ in false }
    check(queue.current == nil, "a disabled event is cleared immediately")
    queue.append([current], seconds: 10, now: 20)
    queue.reconcile(with: [metadata], seconds: 10, now: 29) { _ in true }
    check(queue.current == metadata, "refresh visible text without repeating an event")
    queue.tick(inside: false, seconds: 10, now: 30)
    check(queue.current == nil, "reconciliation preserves the original countdown")
    check([NoticePause.quarter, .hour, .fourHours].map { $0.end(from: now).timeIntervalSince(now) } == [900, 3600, 14400],
          "relative snooze durations")
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
    let start = calendar.date(from: DateComponents(year: 2026, month: 3, day: 7, hour: 18))!
    let morning = calendar.date(from: DateComponents(year: 2026, month: 3, day: 8, hour: 9))!
    check(NoticePause.tomorrow.end(from: start, calendar: calendar) == morning, "tomorrow morning respects daylight saving")

    var question = Session(agent: .codex, thread: "parallel-tools")
    question.ingest(["type": "response_item", "payload": ["type": "function_call", "name": "request_user_input",
                                                          "call_id": "ask"]], at: now)
    question.ingest(["type": "response_item", "payload": ["type": "function_call_output", "call_id": "shell"]], at: now)
    check(question.phase == .waiting, "an unrelated tool result does not resolve a pending question")
    question.ingest(["type": "event_msg", "payload": ["type": "item_completed", "item": ["type": "FileChange"]]], at: now)
    check(question.phase == .waiting && question.activity == "等待回答", "a background edit cannot replace the question indicator")
    question.ingest(["type": "response_item", "payload": ["type": "function_call_output", "call_id": "ask"]], at: now)
    check(question.phase == .running, "the corresponding answer resumes the task")
    var claude = Session(agent: .claude, thread: "api-error")
    claude.ingest(["type": "assistant", "isApiErrorMessage": true], at: now)
    claude.ingest(["type": "system", "subtype": "turn_duration"], at: now)
    check(claude.phase == .failed, "duration metadata does not turn an API failure into success")

    let ask = ["type": "tool_use", "id": "ask", "name": "AskUserQuestion"]
    let read = ["type": "tool_use", "id": "read", "name": "Read"]
    claude.ingest(["type": "assistant", "message": ["content": [ask, read]]], at: now)
    check(claude.phase == .waiting, "Claude question takes priority over parallel tools")
    func result(_ id: String) -> JSON {
        ["type": "user", "message": ["content": [["type": "tool_result", "tool_use_id": id]]]]
    }
    claude.ingest(result("read"), at: now)
    check(claude.phase == .waiting, "an unrelated Claude tool result keeps the question open")
    claude.ingest(result("ask"), at: now)
    check(claude.phase == .running, "the matching Claude answer resumes the task")
}
