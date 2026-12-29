import Foundation

// Only the two account-wide windows cross the local bridge. Claude's status
// line input may also contain project paths and other session information.
public struct ClaudeQuota: Codable {
    private struct Window: Codable {
        let used_percentage: Double
        let resets_at: Double?
    }
    private struct Windows: Codable {
        let five_hour: Window?
        let seven_day: Window?
    }
    private let rate_limits: Windows?

    public var limits: [Limit] {
        [(300, rate_limits?.five_hour), (10080, rate_limits?.seven_day)].compactMap { minutes, window in
            guard let window, (0...100).contains(window.used_percentage) else { return nil }
            return Limit(used: window.used_percentage, minutes: minutes,
                         resets: window.resets_at.map(Date.init(timeIntervalSince1970:)))
        }
    }
}

public struct HermesQuota: Decodable {
    private struct Window: Decodable {
        let label: String
        let used_percent: Double?
        let resets_at: String?
    }
    private let windows: [Window]

    public var limits: [Limit] {
        var seen = Set<Int>()
        return windows.compactMap { window in
            guard let used = window.used_percent, (0...100).contains(used) else { return nil }
            let minutes: Int
            switch window.label.lowercased() {
            case "session", "current session", "5h": minutes = 300
            case "weekly", "current week", "7d": minutes = 10080
            default: return nil // Model-specific windows and dollar balances are not account limits.
            }
            guard seen.insert(minutes).inserted else { return nil }
            let reset = window.resets_at.flatMap {
                (try? Date($0, strategy: .iso8601)) ??
                (try? Date($0, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
            }
            return Limit(used: used, minutes: minutes, resets: reset)
        }
    }
}
