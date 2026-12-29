import Foundation

public struct QuotaDisplay: Codable, Equatable {
    public enum Window: String, CaseIterable, Codable {
        case highest = "已用最高", fiveHours = "5 小时", sevenDays = "7 天"

        var minutes: Int? {
            switch self {
            case .highest: return nil
            case .fiveHours: return 300
            case .sevenDays: return 10080
            }
        }
    }

    public enum Warning: Int, CaseIterable, Codable {
        case eighty = 80, ninety = 90, ninetyFive = 95, exhausted = 100, off = 0
    }

    public var window = Window.highest
    public var warning = Warning.ninetyFive
    public init() {}

    // Never show a previous cycle's percentage in preference to a live one.
    // With no current data, keep a window label so the UI can say "待同步".
    public func selected(from limits: [Limit], at now: Date) -> Limit? {
        let current = limits.filter { !$0.expired(at: now) }
        let candidates = current.isEmpty ? limits : current
        if let minutes = window.minutes, let match = candidates.first(where: { $0.minutes == minutes }) {
            return match
        }
        return candidates.max { lhs, rhs in
            lhs.used == rhs.used ? lhs.minutes > rhs.minutes : lhs.used < rhs.used
        }
    }

    public func warns(_ limit: Limit, at now: Date) -> Bool {
        warning != .off && !limit.expired(at: now) && limit.used >= Double(warning.rawValue)
    }
}

extension Limit {
    public func expired(at now: Date) -> Bool {
        resets.map { $0 <= now } ?? false
    }
}
