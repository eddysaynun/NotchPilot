import Foundation
import PilotCore

func verifyAlertSettings() throws {
    var sounds = EventSounds()
    check(AlertEvent.allCases.allSatisfy { sounds.tone(for: $0, default: "Purr") == "Purr" },
          "all events inherit the user's existing sound")
    check(Set(PilotTone.allCases.map(\.id)).count == 16, "built-in sound IDs are distinct")
    for (pack, name) in [(EventSounds.pixel, "Pixel"), (.glow, "Glow")] {
        let expected = ["Done", "Waiting", "Failed", "Stopped", "Approval"].map { "pilot:" + name + $0 }
        let events: [AlertEvent] = [.done, .waiting, .failed, .stopped, .approval]
        check(events.map { pack.tone(for: $0, default: "Pop") } == expected,
              "\(name) routes each event to its own built-in clip")
    }
    sounds = .distinct
    check(Set(AlertEvent.allCases.compactMap { sounds.tone(for: $0, default: "Pop") }).count == 5,
          "the classic palette distinguishes tasks and approvals")
    func task(_ phase: Phase) -> Session {
        var item = Session(agent: .codex, thread: phase.rawValue)
        item.phase = phase
        return item
    }
    let batch = [task(.done), task(.failed), task(.waiting)]
    check(sounds.tone(for: batch, default: "Pop") == sounds[.waiting] &&
          sounds.tone(for: batch.reversed(), default: "Pop") == sounds[.waiting],
          "waiting for input has sound priority regardless of scan order")
    sounds[.waiting] = EventSounds.silent
    check(sounds.tone(for: batch, default: "Pop") == sounds[.failed],
          "muted events do not swallow other sounds in a batch")
    sounds[.failed] = EventSounds.inherited
    sounds[.done] = "local:Chime.wav"
    sounds[.approval] = EventSounds.silent
    let restored = try JSONDecoder().decode(EventSounds.self, from: JSONEncoder().encode(sounds))
    check(restored == sounds && restored.tone(for: batch, default: "Glass") == "Glass" &&
          restored.tone(for: .approval, default: "Pop") == nil &&
          restored.tone(for: .done, default: "Glass") == "local:Chime.wav", "event sounds survive saving and changing defaults")
    check(sounds.tone(for: [task(.idle), task(.running), task(.waiting)], default: "Pop") == nil,
          "no sound for a batch without an audible event")

    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "America/Los_Angeles")!
    func date(_ day: Int, _ hour: Int, _ minute: Int = 0, month: Int = 3) -> Date {
        cal.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }
    var schedule = QuietHours()
    let start = date(7, 22), end = date(8, 8)
    func until(_ time: Date) -> Date? { schedule.activeEnd(at: time, calendar: cal) }
    check(until(start) == nil, "daily quiet hours are opt-in")
    schedule.enabled = true
    check(until(start.addingTimeInterval(-1)) == nil && until(start) == end && until(date(8, 0)) == end &&
          until(end.addingTimeInterval(-1)) == end && until(end) == nil, "overnight quiet hours respect local time across DST")
    check(schedule.pauseEnd(at: date(7, 21), manual: date(7, 23), calendar: cal) == end &&
          schedule.pauseEnd(at: date(8, 1), manual: date(8, 10), calendar: cal) == date(8, 10),
          "a manual pause and daily quiet hours can extend each other")
    schedule.resume(at: date(8, 1), calendar: cal)
    schedule = try JSONDecoder().decode(QuietHours.self, from: JSONEncoder().encode(schedule))
    check(until(date(8, 6)) == nil && until(date(8, 22)) == date(9, 8), "early resume skips just one occurrence across relaunch")
    schedule.start = 21 * 60
    check(until(date(8, 6)) == end, "editing a schedule cancels the temporary exception")
    schedule.start = 12 * 60 + 30
    schedule.end = 13 * 60 + 15
    check(until(date(8, 12, 29)) == nil && until(date(8, 12, 30)) == date(8, 13, 15) &&
          until(date(8, 13, 15)) == nil && until(date(8, 23)) == nil, "same-day interval includes start but not end")
    schedule.end = schedule.start
    check(until(date(8, 13)) == nil, "equal times do not silently mute the entire day")
    schedule.start = 22 * 60
    schedule.end = 2 * 60 + 30
    check(until(start) == date(8, 3), "a non-existent spring clock time advances to the next available time")
    schedule.end = 1 * 60 + 30
    let fallEnd = date(1, 1, 30, month: 11)
    check(until(fallEnd.addingTimeInterval(-10)) == fallEnd && until(fallEnd.addingTimeInterval(1800)) == nil,
          "repeated fall hour does not restart an ended quiet period")

    let wall = Calendar.current
    let noon = wall.date(from: DateComponents(year: 2026, month: 5, day: 18, hour: 12))!
    schedule.start = 11 * 60
    schedule.end = 12 * 60
    var delayed = task(.done), fresh = task(.done)
    delayed.updated = noon.addingTimeInterval(-2)
    fresh.updated = noon
    let changes = Notices.changes(from: [], to: [delayed, fresh], since: noon.addingTimeInterval(-10),
                                  now: noon.addingTimeInterval(1), pausedUntil: nil, quietHours: schedule) { _ in true }
    check(changes == [fresh], "on wake, skip late quiet events and deliver the exact resume boundary")
    let paused = Notices.changes(from: [], to: [delayed], since: noon.addingTimeInterval(-10),
                                 now: delayed.updated, pausedUntil: nil, quietHours: schedule) { _ in true }
    check(paused.isEmpty, "quiet hours suppress task notices even without a manual pause")
}

func verifyNoticeHistory() {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    var history = NoticeHistory()
    var s = Session(agent: .codex, thread: "private-project/session")
    s.ingest(["type": "event_msg", "payload": ["type": "task_complete"]], at: now)
    s.ingest(["type": "event_msg", "payload": ["type": "token_count"]], at: now.addingTimeInterval(20))
    history.record([s])
    s.ingest(["type": "event_msg", "payload": ["type": "task_started"]], at: now.addingTimeInterval(30))
    history.record([s])
    let first = history.entries.first
    check(history.entries.count == 1 && first?.phase == .done && first?.time == now &&
          first?.session(in: [s])?.phase == .running, "history keeps original event time and phase while resolving the live session")
    var other = Session(agent: .second, thread: s.thread)
    other.phase = .waiting
    check(first?.session(in: [other]) == nil, "history never resolves an identically named thread on another account")
    for index in 1...32 {
        other.updated = now.addingTimeInterval(Double(index))
        history.record([other])
    }
    history.record([Session(agent: .codex, thread: "idle")])
    check(history.entries.count == 30 && history.entries.last?.time == now.addingTimeInterval(3) &&
          history.entries.first?.time == now.addingTimeInterval(32), "history is bounded, newest event first")
    history.retainSessions(in: [s])
    check(history.entries.isEmpty, "removing an account or transcript forgets associated history")
}
