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
    var done = true
    var waiting = true
    var failed = true
    var seconds = 5
    var sound = false
    var chime = "Pop"
    var volume = 0.5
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
    var rows = 5
    var footer = true
    var remaining = false
    var hotkey = Hotkey.control
    var disabled = Set<Agent>()

    static func load(_ defaults: UserDefaults = .standard) -> Self {
        if let data = defaults.data(forKey: "preferences.v2"),
           let saved = try? JSONDecoder().decode(Self.self, from: data) { return saved }
        if defaults === UserDefaults.standard, let previous = UserDefaults.standard.persistentDomain(forName: "com.heyedwardchen.PulseIsland"),
           let data = previous["preferences.v2"] as? Data, let saved = try? JSONDecoder().decode(Self.self, from: data) {
            defaults.set(data, forKey: "preferences.v2")
            return saved
        }
        var values = Self()
        for (key, path) in ["hover": \Self.hover, "notify": \Self.notify, "primary": \Self.primary,
                            "privacy": \Self.privacy, "sound": \Self.sound] {
            if let value = defaults.object(forKey: key) as? Bool { values[keyPath: path] = value }
        }
        return values
    }

    func play(test: Bool = false) {
        guard sound || test, let tone = NSSound(named: chime) else { return }
        tone.stop()
        tone.volume = Float(volume)
        tone.play()
    }
    func shouldNotify(_ phase: Phase) -> Bool {
        notify && ((phase == .done && done) || (phase == .waiting && waiting) || (phase == .failed && failed))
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
        integrated = Set(Agent.allCases.filter { config($0).enabled })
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
        alert.messageText = (enable ? "接入" : "移除") + " " + agent.rawValue + " 审批？"
        alert.informativeText = "将备份并更新 ~/" + agent.settings + "，保留其他钩子。" +
            (enable ? "请先停用其他应用的同类审批，避免重复处理。\n\n" +
             (agent == .claude ? "包含工具授权和 AskUserQuestion。请重新打开 Claude Code 会话。" :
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
