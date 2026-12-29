import Foundation

public struct SessionQuery: Equatable {
    public enum Status: Hashable {
        case all, live, phase(Phase)

        func matches(_ phase: Phase) -> Bool {
            switch self {
            case .all: return true
            case .live: return phase.live
            case .phase(let selected): return selected == phase
            }
        }
    }

    public var text = ""
    public var onlyStarred = false
    public var accountID: String?
    public var status: Status = .all
    // Store the actual half-hour, not its position in a moving chart.
    public var slot: Int?

    public init() {}

    public struct Results {
        public fileprivate(set) var rows = [Session]()
        public fileprivate(set) var counts = [Phase: Int]()
        public fileprivate(set) var activity = [Int: Int]()
    }

    public func results(in sessions: [Session], privacy: Bool, stars: StarredSessions = StarredSessions()) -> Results {
        let terms = text.split(whereSeparator: \.isWhitespace).map(String.init)
        var result = Results()
        for s in sessions {
            if onlyStarred && !stars.contains(s) { continue }
            guard accountID == nil || accountID == s.agent.id else { continue }
            if !terms.isEmpty {
                let fields = privacy ? [s.agent.name] : [s.agent.name, s.displayTitle, s.project, s.model, s.thread, s.promptPreview]
                guard terms.allSatisfy({ term in fields.contains { $0.localizedCaseInsensitiveContains(term) } }) else { continue }
            }
            // Each control reports how many rows clicking it would show, even
            // when a different status or time is already selected.
            let inSlot = slot.map { s.activitySlots.contains($0) } ?? true
            if inSlot { result.counts[s.phase, default: 0] += 1 }
            guard status.matches(s.phase) else { continue }
            for time in s.activitySlots { result.activity[time, default: 0] += 1 }
            if inSlot { result.rows.append(s) }
        }
        result.rows.sort(by: stars.precedes)
        return result
    }

    public static func chartSlots(at date: Date) -> ClosedRange<Int> {
        let end = Session.activitySlot(at: date)
        return (end - 47)...end
    }
}

extension Session {
    static func activitySlot(at date: Date) -> Int {
        Int(floor(date.timeIntervalSince1970 / 1800))
    }
}
