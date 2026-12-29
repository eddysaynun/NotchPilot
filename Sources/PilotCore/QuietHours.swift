import Foundation

// Wall-clock minutes in the Mac's current time zone, including across midnight.
public struct QuietHours: Codable, Equatable {
    public var enabled = false { didSet { if enabled != oldValue { skippedEnd = nil } } }
    public var start = 22 * 60 { didSet { if start != oldValue { skippedEnd = nil } } }
    public var end = 8 * 60 { didSet { if end != oldValue { skippedEnd = nil } } }
    private var skippedEnd: Date?

    public init() {}

    public func activeEnd(at now: Date, calendar: Calendar = .current) -> Date? {
        guard enabled, start != end, (0..<1440).contains(start), (0..<1440).contains(end) else { return nil }
        func boundary(_ minute: Int, on day: Date) -> Date? {
            calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: day,
                          matchingPolicy: .nextTime, repeatedTimePolicy: .first)
        }
        guard let todayStart = boundary(start, on: now) else { return nil }
        let endDay: Date
        if now < todayStart {
            guard start > end else { return nil }
            endDay = now
        } else if start > end {
            guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) else { return nil }
            endDay = tomorrow
        } else {
            endDay = now
        }
        guard let until = boundary(end, on: endDay), until > now, until != skippedEnd else { return nil }
        return until
    }

    // An early resume affects just this occurrence, even if the app restarts.
    public mutating func resume(at now: Date, calendar: Calendar = .current) {
        if let until = activeEnd(at: now, calendar: calendar) { skippedEnd = until }
    }

    public func pauseEnd(at now: Date, manual: Date?, calendar: Calendar = .current) -> Date? {
        if let manual, manual > now {
            return activeEnd(at: manual, calendar: calendar) ?? manual
        }
        return activeEnd(at: now, calendar: calendar)
    }
}
