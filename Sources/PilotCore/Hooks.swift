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

    public func response(allow: Bool, answers: [String: String] = [:]) -> Data? {
        guard Date() < deadline else { return nil }
        let output: JSON
        if questions.isEmpty {
            output = ["hookEventName": "PermissionRequest", "decision": ["behavior": allow ? "allow" : "deny"]]
        } else {
            guard allow, questions.allSatisfy({ !(answers[$0.question] ?? "").isEmpty }) else { return nil }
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
    private func invocation(_ option: String) -> String {
        let path = executable.replacingOccurrences(of: "'", with: "'\\''")
        let id = agent.id.replacingOccurrences(of: "'", with: "'\\''")
        return "'\(path)' \(option) '\(id)'"
    }
    private var command: String { invocation("--hook") }
    private var statusCommand: String { invocation("--claude-quota") }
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
        guard agent.client == .claude, let line = (try? read())?["statusLine"] as? JSON else { return false }
        return line["command"] as? String == statusCommand
    }

    public func setQuotaEnabled(_ enabled: Bool) throws {
        guard agent.client == .claude else { throw CocoaError(.featureUnsupported) }
        var root = try read()
        if let existing = root["statusLine"] {
            guard (existing as? JSON)?["command"] as? String == statusCommand else {
                throw NSError(domain: "NotchPilot", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: "Claude Code 已配置其他状态栏，已保留原配置。"
                ])
            }
        }
        if enabled { root["statusLine"] = ["type": "command", "command": statusCommand] }
        else { root.removeValue(forKey: "statusLine") }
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
