import SwiftUI
import PilotCore
import ServiceManagement

enum Hotkey: String, Codable, CaseIterable {
    case control = "⌃ ⌥ I", command = "⌘ ⌥ I", shift = "⌃ ⇧ I", none = "关闭"
}

struct Preferences: Codable, Equatable {
    var hover = true
    var hoverDelay = 0.18
    var primary = false
    var privacy = false
    var notify = true
    var pauseUntil: Date?
    private var starsOnly: Bool?
    var notifyStarredOnly: Bool {
        get { starsOnly == true }
        set { starsOnly = newValue }
    }
    private var schedule: QuietHours?
    var quietHours: QuietHours {
        get { schedule ?? QuietHours() }
        set { schedule = newValue }
    }
    mutating func resumeNotifications(at now: Date = Date()) {
        pauseUntil = nil
        schedule?.resume(at: now)
    }
    var done = true
    var waiting = true
    var failed = true
    var seconds = 10
    private var timingVersion: Int? = 1
    private var interrupted: Bool?
    var stopped: Bool {
        get { interrupted ?? true }
        set { interrupted = newValue }
    }
    private var showResult: Bool?
    var summary: Bool {
        get { showResult ?? true }
        set { showResult = newValue }
    }
    var sound = false
    var chime = PilotTone.pixelDone.id
    var volume = 0.5
    // A missing key in older preferences means all events followed the saved chime.
    private var eventSounds: EventSounds? = .pixel
    var tones: EventSounds {
        get { eventSounds ?? EventSounds() }
        set { eventSounds = newValue }
    }
    var animate = true
    private var appearance: Theme?
    var theme: Theme {
        get { appearance ?? Theme() }
        set { appearance = newValue }
    }
    private var wide: Bool?
    var compact: Bool {
        get { wide != true }
        set { wide = !newValue }
    }
    var rows = 3
    var footer = true
    var quotaAccountID: String?
    var hermesQuotas: Set<String>?
    var remaining = false
    private var quotaDisplay: QuotaDisplay?
    var quotas: QuotaDisplay {
        get { quotaDisplay ?? QuotaDisplay() }
        set { quotaDisplay = newValue }
    }
    var hotkey = Hotkey.control
    private var ordering: SessionQuery.Order?
    var sessionOrder: SessionQuery.Order {
        get { ordering ?? .priority }
        set { ordering = newValue }
    }
    private var favorites: SessionMarks?
    var stars: SessionMarks {
        get { favorites ?? SessionMarks() }
        set { favorites = newValue }
    }
    private var mutedSessions: SessionMarks?
    var muted: SessionMarks {
        get { mutedSessions ?? SessionMarks() }
        set { mutedSessions = newValue }
    }
    var disabled = Set<String>()
    private var sources: [Agent]?
    var agents: [Agent] {
        get { sources ?? Agent.defaults }
        set { sources = newValue }
    }
    var monitored: [Agent] { agents.filter { !disabled.contains($0.id) } }

    mutating func replace(_ old: Agent?, with agent: Agent?) {
        var list = agents
        if let old, let index = list.firstIndex(of: old) {
            if agent?.id != old.id {
                hermesQuotas?.remove(old.id)
                favorites?.removeAccount(old.id)
                mutedSessions?.removeAccount(old.id)
            }
            if quotaAccountID == old.id { quotaAccountID = agent?.id }
            let paused = disabled.remove(old.id) != nil
            list.remove(at: index)
            if let agent {
                list.insert(agent, at: index)
                if paused { disabled.insert(agent.id) }
            }
        } else if let agent {
            list.append(agent)
        }
        agents = list
    }

    static func load(_ defaults: UserDefaults = .standard) -> Self {
        func decoded(_ data: Data) -> Self? {
            guard var saved = try? JSONDecoder().decode(Self.self, from: data) else { return nil }
            if saved.timingVersion == nil {
                if saved.seconds == 5 { saved.seconds = 10 }
                saved.timingVersion = 1
                if let migrated = try? JSONEncoder().encode(saved) { defaults.set(migrated, forKey: "preferences.v2") }
            }
            return saved
        }
        if let data = defaults.data(forKey: "preferences.v2"), let saved = decoded(data) { return saved }
        if defaults === UserDefaults.standard, let previous = UserDefaults.standard.persistentDomain(forName: "com.heyedwardchen.PulseIsland"),
           let data = previous["preferences.v2"] as? Data, let saved = decoded(data) {
            if let migrated = try? JSONEncoder().encode(saved) { defaults.set(migrated, forKey: "preferences.v2") }
            return saved
        }
        var values = Self()
        values.agents = Agent.defaults.filter { Agent.readable($0.logs()) || FileManager.default.fileExists(atPath: $0.settings().path) }
        for (key, path) in ["hover": \Self.hover, "notify": \Self.notify, "primary": \Self.primary,
                            "privacy": \Self.privacy, "sound": \Self.sound] {
            if let value = defaults.object(forKey: key) as? Bool { values[keyPath: path] = value }
        }
        return values
    }

    func shouldNotify(_ session: Session) -> Bool {
        guard notify, !muted.contains(session), !notifyStarredOnly || stars.contains(session) else { return false }
        let phase = session.phase
        return (phase == .done && done) || (phase == .waiting && waiting) || (phase == .failed && failed) || (phase == .stopped && stopped)
    }
    func percent(_ limit: Limit) -> String {
        "\(Int((remaining ? 100 - limit.used : limit.used).rounded()))%"
    }
    var quotaTitle: String { remaining ? "剩余额度" : "已用额度" }
}

extension Model {
    func config(_ agent: Agent) -> HookConfig {
        HookConfig(agent: agent, executable: Bundle.main.executableURL!.path)
    }
    func readServices() {
        guard !preview else { return }
        discoverAccounts()
        integrated = Set(prefs.agents.filter { config($0).enabled })
        claudeQuotas = Set(prefs.agents.filter { config($0).quotaEnabled }.map(\.id))
        quotaReports = quotaReports.filter { quotaEnabled($0.value.agent) }
        startup = SMAppService.mainApp.status
    }
    func changeLogin(_ enable: Bool) {
        do {
            if enable { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch { NSAlert(error: error).runModal() }
        readServices()
    }
    func changeHook(_ agent: Agent, enable: Bool) {
        let cfg = config(agent)
        let alert = NSAlert()
        alert.messageText = (enable ? "接入" : "移除") + " " + agent.name + " 审批？"
        alert.informativeText = "将备份并更新 " + (cfg.url.path as NSString).abbreviatingWithTildeInPath + "，保留其他钩子。" +
            (enable ? "请先停用其他应用的同类审批，避免重复处理。\n\n" +
             (agent.client == .claude ? "包含工具授权和 AskUserQuestion。请重新打开 Claude Code 会话。" :
                "仅接收 PermissionRequest。请在 Codex 中审核并信任新钩子。") +
             "\n\n55 秒未处理会交回原应用。" : "")
        alert.addButton(withTitle: enable ? "接入" : "移除")
        alert.addButton(withTitle: "取消")
        if alert.runModal() == .alertFirstButtonReturn {
            do { try cfg.setEnabled(enable) }
            catch { NSAlert(error: error).runModal() }
        }
        readServices()
    }
}
