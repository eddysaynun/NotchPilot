import Foundation

public typealias StarredSessions = SessionMarks

// A thread ID can itself contain project directories. Only an opaque token
// is kept in preferences, scoped to an account that can be removed or renamed.
public struct SessionMarks: Codable, Equatable {
    private var tokens = [String: Set<String>]()

    public init() {}
    public var count: Int { tokens.values.reduce(0) { $0 + $1.count } }

    public func contains(_ session: Session) -> Bool {
        tokens[session.agent.id]?.contains(session.token) == true
    }

    public mutating func toggle(_ session: Session) {
        let id = session.agent.id
        if contains(session) {
            tokens[id]?.remove(session.token)
            if tokens[id]?.isEmpty == true { tokens[id] = nil }
        } else {
            tokens[id, default: []].insert(session.token)
        }
    }

    public mutating func removeAccount(_ id: String) {
        tokens[id] = nil
    }

    public func precedes(_ a: Session, _ b: Session) -> Bool {
        if (a.phase == .waiting) != (b.phase == .waiting) { return a.phase == .waiting }
        let left = contains(a), right = contains(b)
        if left != right { return left }
        if a.phase.live != b.phase.live { return a.phase.live }
        let lhs = a.phase.live ? a.started ?? .distantPast : a.updated
        let rhs = b.phase.live ? b.started ?? .distantPast : b.updated
        return lhs == rhs ? a.id < b.id : lhs > rhs
    }
}

public enum SessionField: String, CaseIterable {
    case prompt = "复制提示词节选", reply = "复制回复节选", folder = "复制项目路径", thread = "复制会话 ID"

    public func value(in session: Session, privacy: Bool) -> String? {
        guard !privacy else { return nil }
        let text: String
        switch self {
        case .prompt: text = session.prompt
        case .reply: text = session.reply
        case .folder: text = session.cwd
        case .thread: text = session.thread
        }
        return text.isEmpty ? nil : text
    }
}
