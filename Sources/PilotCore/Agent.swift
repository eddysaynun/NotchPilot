import Foundation

public enum Client: String, Codable, CaseIterable {
    case codex = "Codex", claude = "Claude Code", cursor = "Cursor", hermes = "Hermes"
    case gemini = "Gemini CLI", copilot = "Copilot CLI", pi = "Pi", openClaw = "OpenClaw (JSONL)"

    public var supportsApproval: Bool { self == .codex || self == .claude }
    var settings: String { self == .codex ? "hooks.json" : "settings.json" }
    public var directory: String {
        switch self {
        case .codex: return ".codex"
        case .claude: return ".claude"
        case .cursor: return ".cursor"
        case .hermes: return ".hermes"
        case .gemini: return ".gemini"
        case .copilot: return ".copilot"
        case .pi: return ".pi/agent"
        case .openClaw: return ".openclaw"
        }
    }
    public var logs: String {
        switch self {
        case .codex, .hermes, .pi: return "sessions"
        case .claude, .cursor: return "projects"
        case .gemini: return "tmp"
        case .copilot: return "session-state"
        case .openClaw: return "agents"
        }
    }
}

public struct Agent: Identifiable, Codable, Hashable {
    // The original three IDs are also used by existing hooks and saved monitor switches.
    public static let codex = Agent(id: "Codex A", name: "Codex A", client: .codex, folder: ".codex")
    public static let second = Agent(id: "Codex B", name: "Codex B", client: .codex, folder: ".codex-b")
    public static let claude = Agent(id: "Claude Code", name: "Claude Code", client: .claude, folder: ".claude")
    public static let defaults = [codex, second, claude]

    public let id: String
    public let name: String
    public let client: Client
    private let folder: String

    public func root(in home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        folder.hasPrefix("/") ? URL(fileURLWithPath: folder, isDirectory: true) : home.appendingPathComponent(folder, isDirectory: true)
    }
    public func logs(in home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        root(in: home).appendingPathComponent(client.logs, isDirectory: true)
    }
    public func settings(in home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        root(in: home).appendingPathComponent(client.settings)
    }
    public var isPrimary: Bool { id == Agent.codex.id }
    public var isSecond: Bool { id == Agent.second.id }

    public static func readable(_ url: URL) -> Bool {
        var directory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &directory)
            && directory.boolValue && FileManager.default.isReadableFile(atPath: url.path)
    }

    public enum Validation: LocalizedError {
        case name, duplicateName, path, logs(String), duplicateFolder
        public var errorDescription: String? {
            switch self {
            case .name: return "请输入 1 到 32 个字符的账号名称"
            case .duplicateName: return "该名称已使用"
            case .path: return "请选择本机目录或输入完整路径"
            case .logs(let folder): return "找不到可读取的 \(folder) 日志目录"
            case .duplicateFolder: return "该目录已接入"
            }
        }
    }

    public static func make(name: String, client: Client, path: String, existing: [Agent],
                            editing old: Agent? = nil, home: URL = FileManager.default.homeDirectoryForCurrentUser) throws -> Agent {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...32).contains(name.count), name.rangeOfCharacter(from: .controlCharacters) == nil else { throw Validation.name }
        let others = existing.filter { $0.id != old?.id }
        guard !others.contains(where: { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) else { throw Validation.duplicateName }
        let path = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard path.hasPrefix("/") || path.hasPrefix("~/") else { throw Validation.path }
        var root = path.hasPrefix("~/") ? home.appendingPathComponent(String(path.dropFirst(2))) : URL(fileURLWithPath: path)
        root = root.standardizedFileURL
        if root.lastPathComponent == client.logs && !readable(root.appendingPathComponent(client.logs)) {
            root.deleteLastPathComponent()
        }
        let logs = root.appendingPathComponent(client.logs)
        guard readable(logs) else { throw Validation.logs(client.logs) }
        let canonical = logs.resolvingSymlinksInPath().path
        guard !others.contains(where: {
            $0.root(in: home).resolvingSymlinksInPath().path == root.resolvingSymlinksInPath().path ||
            $0.logs(in: home).resolvingSymlinksInPath().path == canonical
        }) else { throw Validation.duplicateFolder }
        let preset = defaults.first { $0.client == client && $0.root(in: home).path == root.path }
        let id: String
        if let old, old.client == client, old.root(in: home).path == root.path { id = old.id }
        else { id = preset?.id ?? UUID().uuidString }
        return Agent(id: id, name: name, client: client, folder: preset?.folder ?? root.path)
    }

    public static func suggestedName(for client: Client, existing: [Agent], preferred: String? = nil) -> String {
        let base = preferred ?? client.rawValue
        var name = base, number = 2
        while existing.contains(where: { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) {
            name = base + " \(number)"
            number += 1
        }
        return name
    }

    // Inspect only top-level client directories. Additional profiles require explicit opt-in.
    public static func discover(in home: URL = FileManager.default.homeDirectoryForCurrentUser, excluding existing: [Agent]) -> [Agent] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: home.path)) ?? []
        var found = [Agent]()
        for client in Client.allCases {
            let folders = [client.directory] + names.filter { $0.hasPrefix(client.directory + "-") }.sorted()
            for folder in folders {
                let preset = defaults.first { $0.folder == folder }
                let suffix = folder.dropFirst(client.directory.count).dropFirst()
                let base = preset?.name ?? String((client.rawValue + (suffix.isEmpty ? "" : " " + suffix)).prefix(28))
                let accounts = existing + found
                let name = suggestedName(for: client, existing: accounts, preferred: base)
                if let agent = try? make(name: name, client: client, path: "~/" + folder, existing: accounts, home: home) {
                    found.append(agent)
                }
            }
        }
        return found
    }
}
