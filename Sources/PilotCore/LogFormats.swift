import Foundation

extension Session {
    // Normalize message-oriented transcripts. Never use tool arguments, tool output or reasoning as a reply.
    mutating func readTranscript(_ row: JSON, at time: Date) -> Bool {
        let type = row["type"] as? String ?? ""
        if agent.client == .copilot {
            let data = row["data"] as? JSON ?? [:]
            let content = data["content"] as? String
            switch type {
            case "session.start":
                cwd = (data["context"] as? JSON)?["cwd"] as? String ?? cwd
                return false
            case "user.message":
                prompt = String((content ?? "").prefix(512))
                started = time; reply = ""; phase = .running
            case "assistant.turn_start", "tool.execution_start", "tool.execution_complete": phase = .running
            case "assistant.message":
                reply = String((content ?? "").prefix(3000))
                phase = (data["toolRequests"] as? [JSON] ?? []).isEmpty ? .done : .running
            case "permission.requested", "user_input.requested": phase = .waiting
            case "assistant.turn_end", "session.idle": phase = .done
            case "session.error": phase = .failed; reply = String((data["message"] as? String ?? "").prefix(3000))
            case "abort", "session.abort": phase = .stopped
            default: return false
            }
            return true
        }

        if row["kind"] as? String == "subagent" { hidden = true; return false }
        let message = row["message"] as? JSON ?? row
        let role = message["role"] as? String ?? row["role"] as? String ?? type
        cwd = row["cwd"] as? String ?? (row["directories"] as? [String])?.first ?? cwd
        model = message["model"] as? String ?? model
        let parts = message["content"] as? [JSON] ?? []
        let text = message["content"] as? String ?? parts.compactMap { part -> String? in
            guard part["thought"] as? Bool != true, (part["type"] as? String ?? "text") == "text" else { return nil }
            return part["text"] as? String
        }.joined(separator: "\n")
        switch role {
        case "user":
            guard !text.isEmpty else { return false }
            prompt = String(text.replacingOccurrences(of: "<user_query>", with: "").replacingOccurrences(of: "</user_query>", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines).prefix(512))
            reply = ""; activity = ""; started = time; phase = .running
        case "tool", "toolResult": activity = ""; phase = .running
        case "assistant", "gemini":
            let reason = message["stopReason"] as? String ?? message["finish_reason"] as? String ?? ""
            let calls = message["toolCalls"] as? [JSON] ?? message["tool_calls"] as? [JSON] ?? []
            let call = calls.last ?? parts.last { $0["type"] as? String == "toolCall" }
            if !text.isEmpty { reply = String(text.prefix(3000)) }
            if reason == "error" { phase = .failed }
            else if reason == "aborted" { phase = .stopped }
            else if call != nil || ["toolUse", "tool_calls"].contains(reason) {
                activity = call?["name"] as? String ?? "调用工具"
                phase = call?["status"] as? String == "awaiting_approval" ? .waiting : .running
            } else if !text.isEmpty || reason == "stop" { phase = .done }
            else { return false }
        case "error": phase = .failed; reply = String(text.prefix(3000))
        default: return false
        }
        return true
    }
}
