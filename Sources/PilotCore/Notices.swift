import Foundation

public struct Notices {
    public private(set) var current: Session?
    public private(set) var waiting: [Session] = []
    private var lastTick: TimeInterval = 0
    private var remaining: TimeInterval?
    private var hovered = false

    public init() {}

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
