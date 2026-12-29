import Foundation
import PilotCore

func verifyQuotaDisplay() throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let later = now.addingTimeInterval(100)
    func value(_ minutes: Int, _ used: Double, _ reset: Double? = nil) -> JSON {
        var data: JSON = ["used_percent": used, "window_minutes": minutes]
        if let reset { data["resets_at"] = now.timeIntervalSince1970 + reset }
        return data
    }
    func report(_ agent: Agent, _ a: JSON, _ b: JSON) -> Session {
        var session = Session(agent: agent, thread: "quota")
        let event: JSON = ["type": "token_count", "rate_limits": ["primary": a, "secondary": b]]
        session.ingest(["type": "event_msg", "payload": event], at: now)
        return session
    }
    let main = report(.codex, value(300, 40, 1000), value(10080, 95, 100))
    let other = report(.second, value(300, 98, 80), value(10080, 90))
    let short = main.limits[0], week = main.limits[1]
    var display = QuotaDisplay()
    check(display.selected(from: [], at: now) == nil, "missing quota is not a zero balance")
    check(display.selected(from: main.limits, at: now) == week, "default shows highest usage among current windows")
    check(display.selected(from: main.limits, at: later) == short, "an expired week stops overriding the current short window")
    check(display.warns(week, at: now) && !display.warns(week, at: later), "warnings end exactly at reset")
    display.window = .fiveHours
    check(display.selected(from: main.limits, at: now) == short, "short preference overrides higher weekly usage")
    check(display.selected(from: [week], at: now) == week, "unavailable preference falls back to a reported window")
    display.window = .sevenDays
    check(display.selected(from: main.limits, at: later) == short, "expired preference falls back to another valid window")
    let late = now.addingTimeInterval(2000)
    check(display.selected(from: main.limits, at: late) == week && week.expired(at: late),
          "all windows expired keeps the preferred label for pending sync")
    let quotas = AccountQuotas(monitored: [.codex, .second], sessions: [main, other])
    check(quotas.additionalWarning(using: display, at: now) && !quotas.additionalWarning(using: display, at: later),
          "overflow warning ignores a past reset on another account")
    display.warning = .ninety
    check(quotas.additionalWarning(using: display, at: later), "threshold is inclusive, even without a reset date")
    display.warning = .off
    check(!display.warns(week, at: now) && !quotas.additionalWarning(using: display, at: now), "disable every quota warning")
    let restored = try JSONDecoder().decode(QuotaDisplay.self, from: JSONEncoder().encode(display))
    check(display == restored, "quota policy preferences round trip")
    let tied = report(.codex, value(10080, 60), value(300, 60))
    check(QuotaDisplay().selected(from: tied.limits, at: now)?.minutes == 300, "tie prefers the shorter window")
    let repeated = report(.codex, value(300, 9), value(300, 10))
    check(repeated.limits.count == 1 && repeated.limits.first?.used == 9, "first value wins for duplicate window IDs")

    let stale = report(.codex, value(300, 100, 10), value(10080, 99, 15))
    let automatic = AccountQuotas(monitored: [.codex, .second], sessions: [stale, other])
    check(automatic.primary(at: now) == stale && automatic.primary(at: later) == other,
          "automatic header skips accounts without a live cycle at reset")
    check(!automatic.additionalWarning(using: QuotaDisplay(), at: now.addingTimeInterval(20)),
          "a newly featured account cannot also trigger the overflow warning")
    let pinned = AccountQuotas(monitored: [.codex, .second], sessions: [stale, other], preferredID: Agent.codex.id)
    check(pinned.primary(at: later) == stale && pinned.additionalWarning(using: QuotaDisplay(), at: now.addingTimeInterval(20)),
          "a pinned account stays visible as pending without hiding other account warnings")
    let waiting = AccountQuotas(monitored: [.codex, .second], sessions: [stale, report(.second, value(300, 1, 5), value(10080, 3, 5))])
    check(waiting.primary(at: later) == stale, "fully expired accounts retain their order until fresh data arrives")
    let invalid = report(.codex, value(300, -1), value(10080, 110))
    check(invalid.limits.isEmpty, "invalid percentages do not appear as empty or exhausted quotas")
    var replay = main
    let delayed: JSON = ["type": "token_count", "rate_limits": ["primary": value(300, 99)]]
    replay.ingest(["type": "event_msg", "payload": delayed], at: now.addingTimeInterval(-10))
    check(replay.limits == main.limits && replay.limitDate == now, "earlier quota events cannot overwrite a newer report")
}
