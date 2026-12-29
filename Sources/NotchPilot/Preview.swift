import AppKit
import SwiftUI
import PilotCore

// Reproducible screenshots with synthetic content only.
@MainActor func preview(_ folder: URL) throws {
    let model = Model(prefs: Preferences(), preview: true)
    model.ready = true
    model.bar = 32
    for (i, title) in ["调整搜索页的筛选逻辑", "为账单导出添加自动化测试", "修复深色模式下的导航栏", "更新本地开发文档", "整理最近一周的提交记录"].enumerated() {
        var s = Session(agent: [.codex, .second, .codex, .claude, .second][i], thread: UUID().uuidString)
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
            let event: JSON = ["type": "token_count", "rate_limits": ["primary": limit]]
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

    let test: JSON = ["hook_event_name": "PermissionRequest", "tool_name": "Bash", "cwd": "/Projects/Atlas",
                      "tool_input": ["command": "swift build", "description": "构建应用"]]
    let approval = Approval(agent: .codex, bytes: try JSONSerialization.data(withJSONObject: test))!
    for name in ["compact", "notice", "list", "detail", "quota", "approval"] {
        model.expanded = name != "compact" && name != "notice"
        model.toast = name == "notice" ? model.sessions[3] : nil
        if name == "detail" { model.page = .details(model.sessions[0].id) }
        if name == "quota" { model.page = .quota }
        if name == "approval" { model.requests = [approval]; model.page = .approvals }
        let frame = NSRect(origin: .zero, size: model.size)
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        let view = NSHostingView(rootView: PanelView(model: model))
        view.sizingOptions = []
        window.contentView = view
        window.displayIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.12))
        view.layoutSubtreeIfNeeded()
        let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name + ".png"))
    }

    model.requests = []
    model.bridgeReady = true
    let help = NSHostingView(rootView: HelpView { _ in }.environment(\.palette, model.prefs.theme.effective(false)))
    help.setFrameSize(help.fittingSize)
    help.layoutSubtreeIfNeeded()
    let helpBitmap = help.bitmapImageRepForCachingDisplay(in: help.bounds)!
    help.cacheDisplay(in: help.bounds, to: helpBitmap)
    try helpBitmap.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent("help.png"))

    for section in SectionID.allCases {
        model.section = section
        let frame = NSRect(x: 0, y: 0, width: 840, height: 660)
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        let view = NSHostingView(rootView: ManagerView(model: model))
        view.sizingOptions = []
        window.contentView = view
        window.displayIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.08))
        view.layoutSubtreeIfNeeded()
        let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent("\(section).png"))
    }
}
