import Foundation

public enum NoticePause: String, CaseIterable {
    case quarter = "15 分钟", hour = "1 小时", fourHours = "4 小时", tomorrow = "至明早 9 点"

    public func end(from now: Date, calendar: Calendar = .current) -> Date {
        switch self {
        case .quarter: return now.addingTimeInterval(900)
        case .hour: return now.addingTimeInterval(3600)
        case .fourHours: return now.addingTimeInterval(14400)
        case .tomorrow:
            let today = calendar.startOfDay(for: now)
            let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today.addingTimeInterval(86400)
            return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: tomorrow) ?? tomorrow
        }
    }
}

public struct Notices {
    public private(set) var current: Session?
    public private(set) var waiting: [Session] = []
    private var lastTick: TimeInterval = 0
    private var remaining: TimeInterval?
    private var hovered = false

    public init() {}

    public static func changes(from previous: [Session], to sessions: [Session], since: Date?,
                               now: Date, pausedUntil: Date?, quietHours: QuietHours = QuietHours(),
                               allows: (Session) -> Bool) -> [Session] {
        guard let since, (pausedUntil ?? .distantPast) <= now, quietHours.activeEnd(at: now) == nil else { return [] }
        let prior = Dictionary(previous.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let cutoff = max(now.addingTimeInterval(-45), pausedUntil ?? .distantPast)
        return sessions.filter { current in
            let time = current.phaseDate ?? current.updated
            guard time >= cutoff, allows(current), quietHours.activeEnd(at: time) == nil else { return false }
            guard let old = prior[current.id] else { return time >= since }
            return time >= (old.phaseDate ?? .distantPast) &&
                (current.phase != old.phase || current.phaseRevision > old.phaseRevision)
        }
    }

    // Remove obsolete notices even when the user chose manual dismissal.
    // Preserve the countdown if only the title or excerpt changed.
    public mutating func reconcile(with sessions: [Session], seconds: Int, now: TimeInterval,
                                   allows: (Session) -> Bool) {
        guard let current else { return }
        let byID = Dictionary(sessions.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        func latest(_ item: Session) -> Session? {
            guard let match = byID[item.id], item.phase == match.phase, allows(match) else { return nil }
            return match
        }
        waiting = waiting.compactMap(latest)
        if let refreshed = latest(current) { self.current = refreshed }
        else { next(seconds: seconds, now: now) }
    }

    public mutating func append(_ sessions: [Session], seconds: Int, now: TimeInterval) {
        for session in sessions {
            waiting.removeAll { $0.id == session.id }
            if current?.id == session.id {
                current = session
                restart(seconds: seconds, now: now)
            } else { waiting.append(session) }
        }
        if current == nil { next(seconds: seconds, now: now) }
    }

    public mutating func next(seconds: Int, now: TimeInterval) {
        current = waiting.isEmpty ? nil : waiting.removeFirst()
        restart(seconds: seconds, now: now)
    }

    public mutating func restart(seconds: Int, now: TimeInterval) {
        remaining = seconds > 0 ? TimeInterval(seconds) : nil
        lastTick = now
        hovered = false
    }

    public mutating func tick(inside: Bool, seconds: Int, now: TimeInterval) {
        guard current != nil, var left = remaining else { return }
        if !inside {
            left = hovered ? max(left, 3) : left - max(0, now - lastTick)
        }
        hovered = inside
        lastTick = now
        remaining = left
        if left <= 0 { next(seconds: seconds, now: now) }
    }
}
