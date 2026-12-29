import Foundation

public struct Question: Decodable {
    public struct Option: Decodable {
        public let label: String
        public let description: String?
    }
    public let question: String
    public let options: [Option]
    public let multiSelect: Bool?
}

public struct Approval: Identifiable {
    public let id = UUID()
    public let agent: Agent
    public let tool: String
    public let cwd: String
    public let details: String
    public let questions: [Question]
    public let deadline = Date().addingTimeInterval(55)
    private let input: JSON

    public init?(agent: Agent, bytes: Data) {
        guard agent.client.supportsApproval, let record = try? JSONSerialization.jsonObject(with: bytes) as? JSON,
              let event = record["hook_event_name"] as? String,
              let tool = record["tool_name"] as? String, !tool.isEmpty,
              let input = record["tool_input"] as? JSON,
              let data = try? JSONSerialization.data(withJSONObject: input, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
              let details = String(data: data, encoding: .utf8) else { return nil }
        if tool == "AskUserQuestion" {
            guard agent.client == .claude, event == "PreToolUse", let items = input["questions"] as? [JSON],
                  let value = try? JSONSerialization.data(withJSONObject: items),
                  let list = try? JSONDecoder().decode([Question].self, from: value), !list.isEmpty,
                  Set(list.map(\.question)).count == list.count else { return nil }
            questions = list
        } else {
            guard event == "PermissionRequest" else { return nil }
            questions = []
        }
        self.input = input
        self.agent = agent
        self.tool = tool
        self.cwd = record["cwd"] as? String ?? ""
        self.details = details
    }

    public func hasAllAnswers(_ answers: [String: String]) -> Bool {
        questions.allSatisfy { question in
            answers[question.question]?.contains(where: { !$0.isWhitespace }) == true
        }
    }

    public func response(allow: Bool, answers: [String: String] = [:]) -> Data? {
        guard Date() < deadline else { return nil }
        let output: JSON
        if questions.isEmpty {
            output = ["hookEventName": "PermissionRequest", "decision": ["behavior": allow ? "allow" : "deny"]]
        } else {
            guard allow, hasAllAnswers(answers) else { return nil }
            var result = input
            result["answers"] = answers
            output = ["hookEventName": "PreToolUse", "permissionDecision": "allow", "updatedInput": result]
        }
        return try? JSONSerialization.data(withJSONObject: ["hookSpecificOutput": output])
    }
}

public struct HookConfig {
    public let agent: Agent
    public let url: URL
    public let executable: String
    public init(agent: Agent, home: URL = FileManager.default.homeDirectoryForCurrentUser, executable: String) {
        self.agent = agent
        url = agent.settings(in: home)
        self.executable = executable
    }
    private var quotedPath: String { "'" + executable.replacingOccurrences(of: "'", with: "'\\''") + "'" }
    private func invocation(_ option: String) -> String {
        let id = agent.id.replacingOccurrences(of: "'", with: "'\\''")
        return "\(quotedPath) \(option) '\(id)'"
    }
    private var command: String { invocation("--hook") }
    private var statusCommand: String { invocation("--claude-quota") }
    // Keep the original command inline so removal never restores an outdated
    // settings file. If the app was moved, the existing renderer still works.
    private var statusPrefix: String {
        "if [ -x \(quotedPath) ]; then \(invocation("--claude-quota-pass")); else /bin/cat; fi | (\n"
    }
    private let statusSuffix = "\n)"
    private func originalStatus(_ command: String) -> String? {
        guard command.hasPrefix(statusPrefix), command.hasSuffix(statusSuffix) else { return nil }
        return String(command.dropFirst(statusPrefix.count).dropLast(statusSuffix.count))
    }
    private var events: [String] { agent.client == .claude ? ["PermissionRequest", "PreToolUse"] : ["PermissionRequest"] }
    private func owns(_ group: JSON) -> Bool {
        guard let list = group["hooks"] as? [JSON], list.count == 1 else { return false }
        return list.first?["command"] as? String == command
    }
    private func read() throws -> JSON {
        guard FileManager.default.fileExists(atPath: url.path) else { return [:] }
        guard let object = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? JSON,
              object["hooks"] == nil || object["hooks"] is JSON else { throw CocoaError(.fileReadCorruptFile) }
        return object
    }
    public var enabled: Bool {
        guard agent.client.supportsApproval, let hooks = (try? read())?["hooks"] as? JSON else { return false }
        return (hooks["PermissionRequest"] as? [JSON] ?? []).contains(where: owns)
    }
    public var quotaEnabled: Bool {
        guard agent.client == .claude, let line = (try? read())?["statusLine"] as? JSON,
              line["type"] as? String == "command", let cmd = line["command"] as? String else { return false }
        return cmd == statusCommand || originalStatus(cmd) != nil
    }

    public func setQuotaEnabled(_ enabled: Bool) throws {
        guard agent.client == .claude else { throw CocoaError(.featureUnsupported) }
        var root = try read()
        guard let existing = root["statusLine"] else {
            guard enabled else { return }
            root["statusLine"] = ["type": "command", "command": statusCommand]
            return try save(root)
        }
        let conflict = NSError(domain: "NotchPilot", code: 1, userInfo: [
            NSLocalizedDescriptionKey: "无法安全合并当前状态栏，已保留原配置。"
        ])
        guard var line = existing as? JSON, line["type"] as? String == "command",
              let cmd = line["command"] as? String, !cmd.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { throw conflict }
        if cmd == statusCommand {
            if enabled { return }
            root.removeValue(forKey: "statusLine")
        } else if let original = originalStatus(cmd) {
            if enabled { return }
            line["command"] = original
            root["statusLine"] = line
        } else {
            guard enabled, !cmd.contains("--claude-quota") else { throw conflict }
            line["command"] = statusPrefix + cmd + statusSuffix
            root["statusLine"] = line
        }
        try save(root)
    }
    public func setEnabled(_ enabled: Bool) throws {
        guard agent.client.supportsApproval else { throw CocoaError(.featureUnsupported) }
        var root = try read()
        var hooks = root["hooks"] as? JSON ?? [:]
        for event in events {
            guard hooks[event] == nil || hooks[event] is [JSON] else { throw CocoaError(.fileReadCorruptFile) }
            var entries = (hooks[event] as? [JSON] ?? []).filter { !owns($0) }
            if enabled {
                var group: JSON = ["hooks": [["command": command, "type": "command", "timeout": 65]]]
                if event == "PreToolUse" { group["matcher"] = "^AskUserQuestion$" }
                entries.append(group)
            }
            if entries.isEmpty { hooks.removeValue(forKey: event) } else { hooks[event] = entries }
        }
        root["hooks"] = hooks
        try save(root)
    }
    private func save(_ root: JSON) throws {
        let fm = FileManager.default
        let data = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: url.path) {
            let attrs = try fm.attributesOfItem(atPath: url.path)
            guard attrs[.type] as? FileAttributeType == .typeRegular else { throw CocoaError(.fileWriteNoPermission) }
            try fm.copyItem(at: url, to: url.appendingPathExtension("pilot-\(UUID().uuidString).bak"))
        }
        try data.write(to: url, options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
