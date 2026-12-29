import Foundation

public typealias JSON = [String: Any]

public enum Phase: String {
    case running = "进行中", waiting = "待回复", done = "已完成", failed = "出错", stopped = "已中断", idle = "无更新"
    public var live: Bool { self == .running || self == .waiting }
}

public struct Limit: Equatable {
    public let used: Double
    public let minutes: Int
    public let resets: Date?
    public var isNearLimit: Bool { used >= 95 }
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
        if minutes == 10080 { return "本周" }
        if minutes % 60 == 0 { return "\(minutes / 60) 小时" }
        return "\(minutes) 分钟"
    }
}

public struct AccountQuotas {
    public let accounts: [Session]
    public let primary: Session?
    public var additional: [Session] { accounts.filter { $0.agent.id != primary?.agent.id } }
    public var additionalWarning: Bool { additional.contains { $0.limits.contains(where: \.isNearLimit) } }

    public init(monitored: [Agent], sessions: [Session], preferredID: String? = nil) {
        var latest = [Agent: Session]()
        for session in sessions where !session.limits.isEmpty {
            if let previous = latest[session.agent], previous.limitDate >= session.limitDate { continue }
            latest[session.agent] = session
        }
        // Keep positions stable as different sessions report fresh limits.
        accounts = monitored.compactMap { latest[$0] }
        primary = accounts.first { $0.agent.id == preferredID } ?? accounts.first
    }
}

public struct Session: Identifiable, Equatable {
    public let agent: Agent
    public let thread: String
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
    public var limits: [Limit] = []
    public var limitDate = Date.distantPast
    public var context: Double?
    public var hidden = false
    public var desktop = true
    public var name: String { !title.isEmpty ? title : (prompt.isEmpty ? project : prompt) }

    public var promptPreview: String {
        let text = prompt.components(separatedBy: "# My request:").last ?? prompt
        return text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
    public var displayTitle: String {
        if !title.isEmpty && !title.hasPrefix("# Files mentioned") { return title }
        return promptPreview.isEmpty ? project : promptPreview
    }

    public init(agent: Agent, thread: String) {
        self.agent = agent
        desktop = agent.client == .codex
        self.thread = thread
    }

    public mutating func ingest(_ record: JSON, at time: Date) {
        let type = record["type"] as? String ?? ""
        let native = agent.client == .codex || agent.client == .claude
        guard native ? !type.isEmpty : readTranscript(record, at: time) else { return }
        updated = time
        let slot = Int(time.timeIntervalSince1970 / 1800)
        if activitySlots.insert(slot).inserted && activitySlots.count > 48 {
            activitySlots = activitySlots.filter { $0 > slot - 48 }
        }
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
                if p["phase"] as? String == "final_answer" { activity = "生成回复" }
            }
            if event == "function_call" || event == "custom_tool_call" {
                let tool = p["name"] as? String ?? ""
                if ["request_user_input", "request_user_input_async"].contains(tool) {
                    phase = .waiting
                    activity = "等待回答"
                } else if phase == .running {
                    activity = ["exec", "exec_command"].contains(tool) ? "执行命令" : String(tool.prefix(60))
                }
            }
            if event == "function_call_output", phase == .waiting, activity == "等待回答" {
                activity = ""
                phase = .running
            }
        default: break
        }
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
        guard let limits = p["rate_limits"] as? JSON,
              (limits["limit_id"] as? String ?? "codex") == "codex" else { return }
        let values: [Limit] = ["primary", "secondary"].compactMap {
            guard let item = limits[$0] as? JSON, let used = item["used_percent"] as? Double,
                  let minutes = item["window_minutes"] as? Int, minutes > 0 else { return nil }
            return Limit(used: min(100, max(0, used)), minutes: minutes,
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
            if blocks.contains(where: { $0["type"] as? String == "tool_result" }) {
                phase = .running
                activity = ""
            } else { setPrompt(message["content"] as? String ?? content(message)) }
        } else if type == "assistant" {
            model = message["model"] as? String ?? model
            setReply(content(message))
            let tools = (message["content"] as? [JSON] ?? []).filter { $0["type"] as? String == "tool_use" }
            if row["isApiErrorMessage"] as? Bool == true { phase = .failed }
            else if let tool = tools.last?["name"] as? String {
                activity = tool
                phase = tool == "AskUserQuestion" ? .waiting : .running
            } else if message["stop_reason"] as? String == "end_turn" || !content(message).isEmpty {
                phase = .done
            }
        } else if row["subtype"] as? String == "turn_duration" { phase = .done }
    }
}
