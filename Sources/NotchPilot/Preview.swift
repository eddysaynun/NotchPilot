import AppKit
import SwiftUI
import PilotCore

// Reproducible screenshots with synthetic content only.
@MainActor func preview(_ folder: URL) throws {
    func capture<Content: View>(_ name: String, _ content: Content, size: CGSize? = nil, dark: Bool? = nil) throws {
        let view = NSHostingView(rootView: content)
        let frame = NSRect(origin: .zero, size: size ?? view.fittingSize)
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        if let dark { window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua) }
        window.isOpaque = false
        window.backgroundColor = .clear
        view.sizingOptions = []
        window.contentView = view
        window.displayIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        view.layoutSubtreeIfNeeded()
        let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name + ".png"))
    }

    let model = Model(prefs: Preferences(), preview: true)
    model.ready = true
    model.bar = 32
    for (i, title) in ["调整搜索页的筛选逻辑", "为账单导出添加自动化测试", "修复深色模式下的导航栏", "更新本地开发文档", "整理最近一周的提交记录"].enumerated() {
        var s = Session(agent: [.codex, .second, .codex, .claude, .second][i], thread: "00000000-0000-4000-8000-00000000000\(i)")
        s.title = title
        s.cwd = "/Projects/" + ["Atlas", "Ledger", "Atlas", "studio", "Ledger"][i]
        s.model = "gpt-5"
        s.prompt = ["搜索页需要支持按时间筛选，并保留上次使用的条件。", "补充导出空账单和跨月账单的测试。", "切换到深色模式时，导航栏文字看不清。", "同步更新本地启动步骤。", "按项目整理本周的提交。"][i]
        s.reply = "筛选条件已经保存到本地，正在检查搜索页重新打开后的显示效果。"
        if i == 3 { s.reply = "已更新安装步骤和常用命令示例。" }
        s.context = 0.38
        let date = Date().addingTimeInterval(-Double(i * 95))
        if s.agent.client != .claude {
            let limit: JSON = ["used_percent": s.agent == .codex ? 23.0 : 47.0, "window_minutes": 10080,
                               "resets_at": Date().addingTimeInterval(s.agent == .codex ? 588600 : 20430).timeIntervalSince1970]
            let short: JSON = ["used_percent": s.agent == .codex ? 16.0 : 98.0, "window_minutes": 300,
                               "resets_at": Date().addingTimeInterval(s.agent == .codex ? 9300 : -60).timeIntervalSince1970]
            let event: JSON = ["type": "token_count", "rate_limits": ["primary": short, "secondary": limit]]
            s.ingest(["type": "event_msg", "payload": event], at: date)
        }
        for slot in 0..<48 where (slot * (3 + i) + i) % 13 < (slot < 21 ? 2 : 7) {
            s.ingest(["type":"event_msg"], at: Date().addingTimeInterval(Double(slot-47) * 1800))
        }
        s.updated = date
        s.started = date
        s.phase = [.running, .running, .running, .done, .stopped][i]
        s.activity = ["搜索网页", "执行命令", "编辑文件", "", ""][i]
        model.sessions.append(s)
    }

    model.prefs.stars.toggle(model.sessions[0])
    let test: JSON = ["hook_event_name": "PermissionRequest", "tool_name": "Bash", "cwd": "/Projects/Atlas",
                      "tool_input": ["command": "swift build", "description": "构建应用"]]
    let approval = Approval(agent: .codex, bytes: try JSONSerialization.data(withJSONObject: test))!
    for name in ["compact", "notice", "list", "detail", "quota", "approval"] {
        model.expanded = name != "compact" && name != "notice"
        model.toast = name == "notice" ? model.sessions[3] : nil
        if name == "detail" { model.page = .details(model.sessions[0].id) }
        if name == "quota" { model.page = .quota }
        if name == "approval" { model.requests = [approval]; model.page = .approvals }
        try capture(name, PanelView(model: model), size: model.size)
    }

    model.requests = []
    model.bridgeReady = true
    model.logHealth = [
        Agent.codex.id: LogHealth(files: 2),
        Agent.second.id: LogHealth(files: 3, duplicates: 1),
        Agent.claude.id: LogHealth(files: 1, skipped: 2)
    ]
    let light = model.prefs.theme.effective(false)
    try capture("help", HelpView { _ in }.environment(\.palette, light), dark: false)
    for section in SectionID.allCases {
        model.section = section
        try capture("\(section)", ManagerView(model: model), size: CGSize(width: 840, height: 660))
    }

    model.section = .sessions
    model.requests = [approval]
    model.sessions[1].phase = .waiting
    model.sessions[1].activity = "等待回答"
    model.sessions[2].title = String(repeating: "处理超长标题和路径", count: 15)
    try capture("sessions-small", ManagerView(model: model), size: CGSize(width: 740, height: 560), dark: false)
    model.section = .notifications
    model.prefs.pauseUntil = NoticePause.hour.end(from: Date())
    model.prefs.notifyStarredOnly = true
    model.page = .list
    try capture("notifications-paused", ManagerView(model: model), size: CGSize(width: 840, height: 660))
    try capture("list-paused", PanelView(model: model), size: model.size)
    model.prefs.pauseUntil = nil
    model.requests = []
    model.prefs.quotaAccountID = Agent.codex.id
    model.prefs.quotas.window = .fiveHours
    let week: JSON = ["used_percent": 96.0, "window_minutes": 10080]
    let short: JSON = ["used_percent": 42.0, "window_minutes": 300, "resets_at": Date().timeIntervalSince1970 + 4500]
    let quota: JSON = ["type": "token_count", "rate_limits": ["primary": short, "secondary": week]]
    model.sessions[0].ingest(["type": "event_msg", "payload": quota], at: Date())
    model.page = .quota
    try capture("quota-warning", PanelView(model: model), size: model.size)
    let id = model.sessions[0].id
    try capture("inspector", SessionInspector(model: model, id: id).environment(\.palette, light), dark: false)
    model.prefs.privacy = true
    try capture("inspector-private", SessionInspector(model: model, id: id).environment(\.palette, light), dark: false)
    model.page = .list
    try capture("list-private", PanelView(model: model), size: model.size)
}
