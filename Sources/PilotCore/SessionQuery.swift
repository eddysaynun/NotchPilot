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

    public enum Order: String, Codable {
        case priority, newest, oldest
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
        public fileprivate(set) var excerpts = [String: String]()
    }

    public func results(in sessions: [Session], privacy: Bool, stars: SessionMarks = SessionMarks(),
                        order: Order = .priority) -> Results {
        let terms = text.split(whereSeparator: \.isWhitespace).map { Term(String($0)) }
        var result = Results()
        sessionLoop: for s in sessions {
            if onlyStarred && !stars.contains(s) { continue }
            guard accountID == nil || accountID == s.agent.id else { continue }
            var excerpt: String?
            for term in terms {
                if s.agent.name.localizedCaseInsensitiveContains(term.text) { continue }
                guard !privacy else { continue sessionLoop }
                if s.displayTitle.localizedCaseInsensitiveContains(term.text) ||
                    s.project.localizedCaseInsensitiveContains(term.text) { continue }
                guard let match = term.excerpt(in: s) else { continue sessionLoop }
                if excerpt == nil { excerpt = match }
            }
            // Each control reports how many rows clicking it would show, even
            // when a different status or time is already selected.
            let inSlot = slot.map { s.activitySlots.contains($0) } ?? true
            if inSlot { result.counts[s.phase, default: 0] += 1 }
            guard status.matches(s.phase) else { continue }
            for time in s.activitySlots { result.activity[time, default: 0] += 1 }
            if inSlot {
                result.rows.append(s)
                if let excerpt { result.excerpts[s.id] = excerpt }
            }
        }
        if order == .priority { result.rows.sort(by: stars.precedes) }
        else {
            result.rows.sort { a, b in
                if a.updated == b.updated { return a.id < b.id }
                return order == .newest ? a.updated > b.updated : a.updated < b.updated
            }
        }
        return result
    }

    // Compile each literal once for scanning long replies. Only normalize the
    // displayed excerpt, never a full transcript on every keystroke.
    private struct Term {
        let text: String
        let literal: NSRegularExpression?

        init(_ text: String) {
            self.text = text
            literal = try? NSRegularExpression(pattern: text, options: [.caseInsensitive, .ignoreMetacharacters])
        }

        func excerpt(in session: Session) -> String? {
            for (label, value) in [("路径", session.cwd), ("模型", session.model), ("ID", session.thread),
                                   ("提示词", session.requestText), ("回复", session.reply)] where !value.isEmpty {
                guard let range = match(in: value) else { continue }
                let start = value.index(range.lowerBound, offsetBy: -10, limitedBy: value.startIndex) ?? value.startIndex
                let snippet = value[start...].prefix(80).split(whereSeparator: \.isWhitespace).joined(separator: " ")
                return label + " · " + (start == value.startIndex ? "" : "…") + snippet
            }
            return nil
        }

        func match(in value: String) -> Range<String.Index>? {
            if let literal, value.utf8.count > 256 {
                let range = literal.rangeOfFirstMatch(in: value, range: NSRange(location: 0, length: value.utf16.count))
                return Range(range, in: value)
            }
            return value.range(of: text, options: .caseInsensitive, locale: .current)
        }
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
