import Foundation

// Resolve titles against the live session list. History never copies prompts,
// replies, paths or approval parameters, and is intentionally not Codable.
public struct NoticeHistory: Equatable {
    public struct Entry: Identifiable, Equatable {
        public let id = UUID()
        public let phase: Phase
        public let time: Date
        fileprivate let token: String

        public func session(in sessions: [Session]) -> Session? {
            sessions.first { $0.token == token }
        }
    }

    public private(set) var entries = [Entry]()
    public init() {}

    public mutating func record(_ changes: [Session]) {
        let events = changes.compactMap { session -> Entry? in
            guard AlertEvent(session.phase) != nil else { return nil }
            return Entry(phase: session.phase, time: session.phaseDate ?? session.updated, token: session.token)
        }
        entries = Array((events + entries).sorted { $0.time > $1.time }.prefix(30))
    }

    public mutating func retainSessions(in sessions: [Session]) {
        guard !entries.isEmpty else { return }
        let active = Set(sessions.map(\.token))
        entries.removeAll { !active.contains($0.token) }
    }
}
