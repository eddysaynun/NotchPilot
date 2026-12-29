import AppKit
import PilotCore

extension Model {
    func quotaEnabled(_ agent: Agent) -> Bool {
        switch agent.client {
        case .codex: return true
        case .claude: return claudeQuotas.contains(agent.id)
        case .hermes: return prefs.hermesQuotas?.contains(agent.id) == true
        default: return false
        }
    }

    func recordQuota(_ agent: Agent, limits: [Limit]) {
        guard quotaEnabled(agent), prefs.monitored.contains(agent) else { return }
        // Keep standalone reports out of task counts, search, and notifications.
        var report = Session(agent: agent, thread: "account-quota")
        report.limits = limits
        report.limitDate = Date()
        quotaReports[agent.id] = limits.isEmpty ? nil : report
        if page == .quota { resize() }
    }

    @discardableResult
    func changeQuotaSync(_ agent: Agent, enable: Bool) -> Bool {
        let dialog = NSAlert()
        dialog.messageText = (enable ? "启用" : "关闭") + " " + agent.name + " 额度同步？"
        switch agent.client {
        case .claude:
            dialog.informativeText = enable
                ? "将备份 settings.json，保留已有状态栏的显示，并向 NotchPilot 同步 5 小时和 7 天额度。重新打开 Claude Code 会话后生效。"
                : "将备份设置并移除额度同步，恢复原来的状态栏命令。重新打开 Claude Code 会话后生效。"
        case .hermes:
            if enable && HermesUsage.executable == nil {
                dialog.messageText = "未找到 Hermes 命令行工具"
                dialog.runModal()
                return false
            }
            dialog.informativeText = enable
                ? "每 5 分钟调用本机 hermes usage --json，由 Hermes 使用当前配置向服务商查询额度。仅保留本次运行的额度数据。"
                : "停止定时查询，清除内存中的 Hermes 额度。"
        default: return false
        }
        dialog.addButton(withTitle: enable ? "启用" : "关闭")
        dialog.addButton(withTitle: "取消")
        guard dialog.runModal() == .alertFirstButtonReturn else { return false }
        if agent.client == .claude {
            do { try config(agent).setQuotaEnabled(enable) }
            catch { NSAlert(error: error).runModal(); return false }
            readServices()
        } else {
            var ids = prefs.hermesQuotas ?? []
            if enable { ids.insert(agent.id) } else { ids.remove(agent.id) }
            prefs.hermesQuotas = ids
        }
        if !enable {
            quotaReports[agent.id] = nil
            quotaErrors[agent.id] = nil
            if prefs.quotaAccountID == agent.id { prefs.quotaAccountID = nil }
        }
        return true
    }

    func refreshHermes(force: Bool) {
        for agent in prefs.monitored where agent.client == .hermes && quotaEnabled(agent) {
            let id = agent.id
            guard !querying.contains(id), force || (nextQuery[id] ?? .distantPast) <= Date() else { continue }
            nextQuery[id] = Date().addingTimeInterval(300)
            querying.insert(id)
            DispatchQueue.global(qos: .utility).async {
                let result = HermesUsage.fetch(home: agent.root())
                DispatchQueue.main.async {
                    self.querying.remove(id)
                    guard self.prefs.monitored.contains(agent), self.quotaEnabled(agent) else { return }
                    self.quotaErrors[id] = result.error
                    self.recordQuota(agent, limits: result.limits)
                }
            }
        }
    }
}

enum HermesUsage {
    static var executable: URL? {
        let local = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin/hermes")
        return [local, URL(fileURLWithPath: "/opt/homebrew/bin/hermes"), URL(fileURLWithPath: "/usr/local/bin/hermes")]
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    static func fetch(home: URL) -> (limits: [Limit], error: String?) {
        guard let executable else { return ([], "未安装 Hermes") }
        let task = Process()
        task.executableURL = executable
        task.arguments = ["usage", "--json"]
        var environment = ProcessInfo.processInfo.environment
        environment["HERMES_HOME"] = home.path
        task.environment = environment
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        task.standardInput = FileHandle.nullDevice
        do { try task.run() } catch { return ([], "无法启动 Hermes") }
        DispatchQueue.global().asyncAfter(deadline: .now() + 20) {
            if task.isRunning { task.terminate() }
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        guard task.terminationStatus == 0, let quota = try? JSONDecoder().decode(HermesQuota.self, from: data)
        else { return ([], "查询失败") }
        return quota.limits.isEmpty ? ([], "无周期额度") : (quota.limits, nil)
    }
}
