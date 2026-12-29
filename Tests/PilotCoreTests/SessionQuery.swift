import Foundation
import PilotCore

func verifySessionQuery() throws {
    let boundary = Date(timeIntervalSince1970: 1_800_000_000)
    let slots = SessionQuery.chartSlots(at: boundary)
    let previous = SessionQuery.chartSlots(at: boundary.addingTimeInterval(-1))
    check(slots.count == 48 && previous.upperBound == slots.upperBound - 1, "chart advances at the half-hour boundary")

    func task(_ id: String, phase: Phase, account: Agent = .codex, time: Double = 0) -> Session {
        var s = Session(agent: account, thread: id)
        let date = boundary.addingTimeInterval(time)
        s.ingest(["type": "event_msg", "payload": ["type": "user_message", "message": "Revise layout"]], at: date)
        s.ingest(["type": "event_msg"], at: date)
        s.phase = phase
        s.title = "Build"
        s.cwd = "/tmp/Atlas"
        s.model = "sample-model"
        return s
    }
    var waiting = task("w", phase: .waiting, time: -600)
    waiting.ingest(["type": "event_msg"], at: boundary)
    let a = task("a", phase: .running)
    let b = task("b", phase: .running)
    let failed = task("issue-42", phase: .failed, account: .second, time: -2)
    let done = task("d", phase: .done, time: -1801)
    let sessions = [done, b, a, failed, waiting]
    var query = SessionQuery()
    func snapshot(_ privacy: Bool = false) -> SessionQuery.Results { query.results(in: sessions, privacy: privacy) }
    check(snapshot().rows == [waiting, a, b, failed, done], "waiting first, stable ID on equal start times")
    check(snapshot().activity[slots.upperBound] == 3 && snapshot().activity[previous.upperBound] == 2,
          "count each session once per activity slot")
    query.slot = previous.upperBound
    query.status = .live
    check(snapshot().rows == [waiting] && snapshot().counts[.failed] == 1 && snapshot().activity[slots.upperBound] == 3,
          "counts predict the results of changing time or status")
    query.status = .phase(.failed)
    query.text = "  ATLAS  sample-model \n 42 "
    query.accountID = Agent.second.id
    check(snapshot().rows == [failed], "combine account, status, time and multiple case-insensitive terms")
    query.accountID = Agent.codex.id
    check(snapshot().rows.isEmpty && snapshot().counts.isEmpty && snapshot().activity.isEmpty,
          "account filtering also scopes the overview")
    query = SessionQuery()
    let sameName = try JSONDecoder().decode(Agent.self, from: json([
        "id": "other", "name": Agent.codex.name, "client": Client.codex.rawValue, "folder": "/other"
    ]))
    query.accountID = Agent.codex.id
    let alias = task("a", phase: .running, account: sameName)
    check(query.results(in: [alias, a], privacy: false).rows == [a], "account identity is independent of its display name")
    query.accountID = nil
    for term in ["Build", "Atlas", "issue-42", "sample-model", "Revise"] {
        query.text = term
        check(!snapshot().rows.isEmpty && snapshot(true).rows.isEmpty && snapshot(true).activity.isEmpty,
              "privacy mode keeps hidden fields out of search: " + term)
    }
    query.text = "codex b"
    check(snapshot(true).rows == [failed], "privacy permits searching account names")
    query.text = "  \t "
    check(snapshot().rows.count == sessions.count, "ignore whitespace-only queries")
    for phase in Phase.allCases {
        query.status = .phase(phase)
        check(snapshot().rows == sessions.filter { $0.phase == phase }.sorted(by: StarredSessions().precedes),
              "specific phase filter " + phase.rawValue)
    }
}
