import CryptoKit
import Foundation

public typealias JSON = [String: Any]

public enum Phase: String, CaseIterable {
    case running = "进行中", waiting = "待回复", done = "已完成", failed = "出错", stopped = "已中断", idle = "无更新"
    public var live: Bool { self == .running || self == .waiting }
}

public struct Limit: Equatable {
    public let used: Double
    public let minutes: Int
    public let resets: Date?
    public var isNearLimit: Bool { QuotaDisplay().warns(self, at: Date()) }
    public var shortWindow: String {
        if minutes.isMultiple(of: 1440) { return "\(minutes / 1440)d" }
        if minutes.isMultiple(of: 60) { return "\(minutes / 60)h" }
        return "\(minutes)m"
    }

    public func resetCountdown(at now: Date) -> String? {
        guard let resets else { return nil }
        let interval = resets.timeIntervalSince(now)
        guard interval > 0 else { return "待同步" }
        guard let whole = Int(exactly: interval.rounded(.down)) else { return nil }
        let seconds = max(1, whole)
        func pair(_ large: Int, _ unit: String, _ small: Int, _ suffix: String) -> String {
            "\(large)\(unit)" + (small == 0 ? "" : "\(small)\(suffix)")
        }
        if seconds >= 86400 { return pair(seconds / 86400, "d", seconds / 3600 % 24, "h") }
        if seconds >= 3600 { return pair(seconds / 3600, "h", seconds / 60 % 60, "m") }
        if seconds >= 60 { return "\(seconds / 60)m" }
        return "\(seconds)s"
    }

    public var label: String {
        if minutes == 10080 { return "7 天" }
        if minutes % 60 == 0 { return "\(minutes / 60) 小时" }
        return "\(minutes) 分钟"
    }
}

public struct AccountQuotas {
    public let accounts: [Session]
    private let pinned: Session?
    public var primary: Session? { primary(at: Date()) }
    public var additional: [Session] {
        let id = primary?.agent.id
        return accounts.filter { $0.agent.id != id }
    }
    public var additionalWarning: Bool { additionalWarning(using: QuotaDisplay(), at: Date()) }

    public func primary(at now: Date) -> Session? {
        // A pin identifies a specific account, even while it awaits a new report.
        pinned ?? accounts.first { $0.limits.contains { !$0.expired(at: now) } } ?? accounts.first
    }

    public func additionalWarning(using display: QuotaDisplay, at now: Date) -> Bool {
        let id = primary(at: now)?.agent.id
        return accounts.contains { $0.agent.id != id && $0.limits.contains { display.warns($0, at: now) } }
    }

    public init(monitored: [Agent], sessions: [Session], preferredID: String? = nil) {
        var latest = [Agent: Session]()
        for session in sessions where !session.limits.isEmpty {
            if let previous = latest[session.agent], previous.limitDate >= session.limitDate { continue }
            latest[session.agent] = session
        }
        // Keep positions stable as different sessions report fresh limits.
        accounts = monitored.compactMap { latest[$0] }
        pinned = accounts.first { $0.agent.id == preferredID }
    }
}

public struct Session: Identifiable, Equatable {
    public let agent: Agent
    public let thread: String
    private static let hex = Array("0123456789ABCDEF".utf8)
    let token: String
    public var privateLabel: String { String(token.prefix(6)) }
    public var id: String { agent.id + "/" + thread }
    public var title = ""
    public var cwd = ""
    public var project: String {
        cwd.isEmpty ? agent.name : URL(fileURLWithPath: cwd).lastPathComponent
    }
    public var model = ""
    public var prompt = ""
    public var reply = ""
    public var activity = ""
    public var updated = Date.distantPast
    // Count distinct sessions that wrote events during each half-hour.
    public private(set) var activitySlots = Set<Int>()
    public var started: Date?
    public var phase = Phase.idle
    // A whole turn may start and finish between polls, leaving the same
    // visible phase. Subsequent quota and metadata records aren't transitions.
    private(set) var phaseRevision = 0
    private(set) var phaseDate: Date?
    private var questionCallID: String?
    public var limits: [Limit] = []
    public var limitDate = Date.distantPast
    public var context: Double?
    public var hidden = false
    public var desktop = true
    public var name: String { !title.isEmpty ? title : (prompt.isEmpty ? project : prompt) }

    var requestText: String {
        guard prompt.utf8.contains(UInt8(ascii: "#")),
              let marker = prompt.range(of: "# My request:", options: [.backwards, .literal]) else { return prompt }
        return String(prompt[marker.upperBound...])
    }
    public var promptPreview: String {
        requestText.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
    public var displayTitle: String {
        if !title.isEmpty && !title.hasPrefix("# Files mentioned") { return title }
        let preview = promptPreview
        return preview.isEmpty ? project : preview
    }

    public init(agent: Agent, thread: String) {
        self.agent = agent
        desktop = agent.client == .codex
        self.thread = thread
        let digest = SHA256.hash(data: Data((agent.id + "/" + thread).utf8))
        var bytes = [UInt8]()
        bytes.reserveCapacity(SHA256.Digest.byteCount * 2)
        for byte in digest {
            bytes.append(Self.hex[Int(byte >> 4)])
            bytes.append(Self.hex[Int(byte & 15)])
        }
        token = String(decoding: bytes, as: UTF8.self)
    }

    // Rotated or copied logs can describe the same thread. Its newest record
    // owns the visible state, but a previous file may hold the last quota report.
    mutating func mergeHistory(from other: Session) {
        activitySlots.formUnion(other.activitySlots)
        trimActivity()
        if other.limitDate > limitDate {
            limits = other.limits
            limitDate = other.limitDate
        }
    }

    private mutating func trimActivity() {
        if activitySlots.count > 48, let latest = activitySlots.max() {
            activitySlots = activitySlots.filter { $0 > latest - 48 }
        }
    }

    public mutating func ingest(_ record: JSON, at time: Date) {
        guard time > .distantPast, time < .distantFuture else { return }
        let prior = phase
        defer {
            if prior != phase {
                phaseRevision += 1
                phaseDate = time
                if phase != .waiting { questionCallID = nil }
            }
        }
        let type = record["type"] as? String ?? ""
        let native = agent.client == .codex || agent.client == .claude
        guard native ? !type.isEmpty : readTranscript(record, at: time) else { return }
        updated = time
        let slot = Self.activitySlot(at: time)
        if activitySlots.insert(slot).inserted { trimActivity() }
        guard native else { return }
        if agent.client == .claude { readClaude(record, type); return }
        guard let p = record["payload"] as? JSON else { return }
        let event = (p["type"] as? String ?? "").lowercased()
        switch type {
        case "session_meta":
            cwd = p["cwd"] as? String ?? cwd
            desktop = p["originator"] as? String == "Codex Desktop"
            hidden = p["source"] is JSON || p["agent_role"] is String
        case "turn_context":
            model = p["model"] as? String ?? model
            cwd = p["cwd"] as? String ?? cwd
        case "event_msg":
            switch event {
            case "task_started", "turn_started":
                started = time
                phase = .running
                activity = ""
                reply = ""
            case "task_complete", "turn_complete":
                phase = .done
                setReply(p["last_agent_message"] as? String)
            case "turn_aborted", "task_aborted": phase = .stopped
            case "error", "task_failed":
                phase = .failed
                setReply(p["message"] as? String)
            case "user_message": setPrompt(p["message"] as? String)
            case "agent_message": setReply(p["message"] as? String)
            case "token_count": usage(p, time)
            case "item_completed":
                guard let item = p["item"] as? JSON, let kind = item["type"] as? String else { break }
                switch kind {
                case "UserMessage": setPrompt(content(item))
                case "AgentMessage": setReply(content(item))
                case _ where phase != .running: break
                case "CommandExecution": activity = "执行命令"
                case "FileChange": activity = "编辑文件"
                case "WebSearch": activity = "搜索网页"
                case "McpToolCall": activity = String((item["tool"] as? String ?? "调用工具").prefix(80))
                default: break
                }
            default: break
            }
        case "response_item":
            if event == "message", p["role"] as? String == "assistant" {
                setReply(content(p))
                if phase == .running, p["phase"] as? String == "final_answer" { activity = "生成回复" }
            }
            if event == "function_call" || event == "custom_tool_call" {
                let tool = p["name"] as? String ?? ""
                if ["request_user_input", "request_user_input_async"].contains(tool) {
                    waitForAnswer(p["call_id"] as? String)
                } else if phase == .running {
                    activity = ["exec", "exec_command"].contains(tool) ? "执行命令" : String(tool.prefix(60))
                }
            }
            if phase == .waiting, event == "function_call_output" || event == "custom_tool_call_output",
               questionCallID == nil || questionCallID == p["call_id"] as? String {
                activity = ""
                phase = .running
            }
        default: break
        }
    }

    private mutating func waitForAnswer(_ id: String?) {
        phase = .waiting
        activity = "等待回答"
        questionCallID = id
    }

    private func content(_ p: JSON) -> String {
        (p["content"] as? [JSON] ?? []).compactMap { $0["text"] as? String }.joined(separator: "\n")
    }

    private mutating func setPrompt(_ raw: String?) {
        guard let raw, !raw.isEmpty else { return }
        let request = raw.hasPrefix("# Files mentioned") ? raw.components(separatedBy: "# My request:").last ?? raw : raw
        prompt = String(request.trimmingCharacters(in: .whitespacesAndNewlines).prefix(512))
        if phase != .running { started = updated; reply = "" }
        phase = .running
        activity = ""
    }

    private mutating func setReply(_ raw: String?) {
        guard let raw, !raw.isEmpty else { return }
        reply = String(raw.prefix(3000))
    }

    private mutating func usage(_ p: JSON, _ time: Date) {
        if let info = p["info"] as? JSON, let last = info["last_token_usage"] as? JSON,
           let tokens = last["total_tokens"] as? Double, let window = info["model_context_window"] as? Double, window > 0 {
            context = min(1, max(0, tokens / window))
        }
        guard time >= limitDate, let limits = p["rate_limits"] as? JSON,
              (limits["limit_id"] as? String ?? "codex") == "codex" else { return }
        var seen = Set<Int>()
        let values: [Limit] = ["primary", "secondary"].compactMap {
            guard let item = limits[$0] as? JSON, let used = item["used_percent"] as? Double, (0...100).contains(used),
                  let minutes = item["window_minutes"] as? Int, minutes > 0,
                  seen.insert(minutes).inserted else { return nil }
            return Limit(used: used, minutes: minutes,
                         resets: (item["resets_at"] as? Double).map(Date.init(timeIntervalSince1970:)))
        }
        if !values.isEmpty { self.limits = values; limitDate = time }
    }

    private mutating func readClaude(_ row: JSON, _ type: String) {
        if row["isSidechain"] as? Bool == true { hidden = true; return }
        cwd = row["cwd"] as? String ?? cwd
        let message = row["message"] as? JSON ?? [:]
        if type == "user" {
            if row["isMeta"] as? Bool == true { return }
            let blocks = message["content"] as? [JSON] ?? []
            let results = blocks.filter { $0["type"] as? String == "tool_result" }
            if !results.isEmpty {
                if let questionCallID, !results.contains(where: { $0["tool_use_id"] as? String == questionCallID }) { return }
                phase = .running
                activity = ""
            } else { setPrompt(message["content"] as? String ?? content(message)) }
        } else if type == "assistant" {
            model = message["model"] as? String ?? model
            let text = content(message)
            setReply(text)
            let tools = (message["content"] as? [JSON] ?? []).filter { $0["type"] as? String == "tool_use" }
            if row["isApiErrorMessage"] as? Bool == true { phase = .failed }
            else if let ask = tools.first(where: { $0["name"] as? String == "AskUserQuestion" }) {
                waitForAnswer(ask["id"] as? String)
            } else if let tool = tools.last?["name"] as? String {
                guard phase != .waiting else { return }
                activity = tool
                phase = .running
            } else if message["stop_reason"] as? String == "end_turn" || !text.isEmpty {
                phase = .done
            }
        } else if row["subtype"] as? String == "turn_duration", phase == .running { phase = .done }
    }
}
