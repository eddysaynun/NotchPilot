import SwiftUI
import PilotCore
import ServiceManagement

enum SectionID: String, CaseIterable {
    case sessions = "工作台", usage = "用量", integrations = "接入"
    case general = "通用", theme = "外观", display = "面板", notifications = "通知", sound = "声音"
    case shortcuts = "快捷键", diagnostics = "诊断", about = "关于"
    var symbol: String {
        switch self {
        case .theme: return "circle.lefthalf.filled"
        case .general: return "gearshape"
        case .sessions: return "rectangle.stack"
        case .integrations: return "point.3.connected.trianglepath.dotted"
        case .notifications: return "bell"
        case .display: return "macbook"
        case .sound: return "speaker.wave.2"
        case .usage: return "chart.bar"
        case .shortcuts: return "keyboard"
        case .diagnostics: return "waveform.path.ecg"
        case .about: return "info.circle"
        }
    }
    var title: String {
        switch self {
        case .usage: return "账号用量"
        case .integrations: return "接入管理"
        case .about: return "关于 NotchPilot"
        default: return rawValue
        }
    }
}

@MainActor
func configureManagerWindow(_ window: NSWindow, model: Model) {
    window.appearance = model.prefs.theme.mode.appearance
    window.toolbarStyle = .unified
    window.isReleasedWhenClosed = false
    window.minSize = NSSize(width: 740, height: 560)
    let host = NSHostingController(rootView: ManagerView(model: model))
    host.sizingOptions = []
    window.contentViewController = host
    window.setFrame(NSRect(x: 0, y: 0, width: 960, height: 680), display: false)
}

@MainActor
struct ManagerView: View {
    @ObservedObject private var updates: UpdateController
    init(model: Model) {
        self.model = model
        self.updates = model.updates
    }

    @ObservedObject var model: Model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var sessionQuery = SessionQuery()
    @State private var columns = NavigationSplitViewVisibility.all
    private var palette: Palette {
        model.prefs.theme.interface(scheme == .dark, increasedContrast: contrast == .increased)
    }
    private var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.7.2" }

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            List(selection: $model.section) {
                ForEach([SectionID.sessions, .usage, .integrations], id: \.self) { item in
                    destination(item).badge(item == .sessions ? model.attention : 0)
                }
                Section("偏好设置") {
                    ForEach([SectionID.general, .theme, .display, .notifications, .sound, .shortcuts], id: \.self) {
                        destination($0)
                    }
                }
                Section("支持") {
                    destination(.diagnostics)
                    destination(.about)
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 152, ideal: 174, max: 212)
            .accessibilityLabel("导航")
        } detail: {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .foregroundStyle(palette.fg)
                .background(palette.bg.ignoresSafeArea())
                .font(.system(.body, design: model.prefs.theme.type.design))
                .fontDesign(model.prefs.theme.type.design)
                .navigationTitle(model.section.title)
                .toolbar {
                    ToolbarItemGroup(placement: .primaryAction) {
                        Button { model.showingHistory.toggle() } label: {
                            Label("最近通知", systemImage: "clock.arrow.circlepath")
                        }
                        .help("最近通知")
                        .popover(isPresented: $model.showingHistory) { RecentNotices(model: model) }
                        Button(action: model.refresh) {
                            Label("刷新会话", systemImage: "arrow.clockwise")
                        }
                        .disabled(model.refreshing).keyboardShortcut("r").help("刷新会话 (⌘R)")
                        Button { model.showingHelp = true } label: {
                            Label("使用说明", systemImage: "questionmark.circle")
                        }.help("使用说明 (⌘?)")
                    }
                }
        }
        .sheet(isPresented: $model.showingHelp) {
            HelpView { model.section = $0 }
        }
        .environment(\.palette, palette)
        .onChange(of: model.hiddenText) { _, hidden in
            if hidden { sessionQuery.text = "" }
        }
        .onChange(of: model.prefs.monitored) { _, accounts in
            if let id = sessionQuery.accountID, !accounts.contains(where: { $0.id == id }) {
                sessionQuery.accountID = nil
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if !model.preview { model.readServices() }
        }
    }

    private func destination(_ item: SectionID) -> some View {
        Label(item.rawValue, systemImage: item.symbol).tag(item)
    }

    @ViewBuilder private var content: some View {
        if model.section == .sessions {
            SessionsView(model: model, query: $sessionQuery)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    switch model.section {
                    case .theme: ThemeSettings(theme: $model.prefs.theme)
                    case .general: general
                    case .integrations: IntegrationsView(model: model)
                    case .notifications: notifications
                    case .display: display
                    case .sound: SoundSettings(model: model)
                    case .usage: usage
                    case .shortcuts: shortcuts
                    case .diagnostics: diagnostics
                    case .about: about
                    case .sessions: EmptyView()
                    }
                }.frame(maxWidth: model.section == .usage || model.section == .integrations ? 940 : 680, alignment: .leading)
                    .padding(.horizontal, 24).padding(.vertical, 22).frame(maxWidth: .infinity)
            }.scrollBounceBehavior(.basedOnSize).id(model.section)
        }
    }

    @ViewBuilder private var general: some View {
        GroupBoxView("启动与交互") {
            Row("power", "登录时启动") {
                if model.startup == .requiresApproval {
                    Button("打开登录项") { SMAppService.openSystemSettingsLoginItems() }
                } else {
                    Switch(label: "登录时启动", value: Binding(get: { model.startup == .enabled }, set: model.changeLogin))
                }
            }
            Divider()
            Row("cursorarrow.motionlines", "悬停展开") { Switch(label: "悬停展开", value: $model.prefs.hover) }
            if model.prefs.hover {
                Divider()
                Row("timer", "展开延迟") {
                    Picker("展开延迟", selection: $model.prefs.hoverDelay) {
                        Text("快速").tag(0.08)
                        Text("标准").tag(0.18)
                        Text("稍慢").tag(0.45)
                    }.labelsHidden().pickerStyle(.segmented).frame(width: 174)
                }
            }
        }
        GroupBoxView("隐私") {
            Row("eye.slash", "隐藏会话内容", "隐藏标题、项目名称和消息正文") {
                Switch(label: "隐藏会话内容", value: $model.prefs.privacy)
            }
        }
    }

    @ViewBuilder private var notifications: some View {
        GroupBoxView {
            Row("bell", "显示面板通知") { Switch(label: "显示面板通知", value: $model.prefs.notify) }
            Divider()
            Row("bell.slash", "暂停任务通知") {
                if let end = model.pauseLabel {
                    Text("至 " + end).foregroundStyle(palette.secondary)
                    Button("立即恢复") { model.prefs.resumeNotifications() }
                } else {
                    Menu("选择时长") {
                        ForEach(NoticePause.allCases, id: \.self) { option in
                            Button(option.rawValue) { model.prefs.pauseUntil = option.end(from: Date()) }
                        }
                    }.frame(width: 112).disabled(!model.prefs.notify)
                }
            }.help("暂停任务提醒和提示音，审批仍正常到达")
            Divider()
            Row("moon", "每日免打扰") {
                if model.prefs.quietHours.enabled {
                    quietTime("开始时间", minutes: $model.prefs.quietHours.start)
                    Text("至").foregroundStyle(palette.secondary)
                    quietTime("结束时间", minutes: $model.prefs.quietHours.end)
                }
                Switch(label: "每日免打扰", value: $model.prefs.quietHours.enabled)
            }.disabled(!model.prefs.notify).help("每天按本地时间暂停任务通知和提示音，审批不受影响")
            if model.prefs.notify, model.prefs.quietHours.enabled,
               model.prefs.quietHours.start == model.prefs.quietHours.end {
                Label("起止时间相同，免打扰未生效", systemImage: "exclamationmark.triangle")
                    .font(.callout).foregroundStyle(palette.warning)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 10)
            }
            Divider()
            Row("star", "仅提醒已关注会话") {
                Switch(label: "仅提醒已关注会话", value: $model.prefs.notifyStarredOnly)
            }.disabled(!model.prefs.notify)
            Divider()
            Row("timer", "停留时间") {
                Picker("停留时间", selection: $model.prefs.seconds) {
                    ForEach([3, 5, 8, 10, 15, 20, 30, 60], id: \.self) { Text("\($0) 秒").tag($0) }
                    Text("手动关闭").tag(0)
                }.labelsHidden().frame(width: 112)
            }.disabled(!model.prefs.notify)
            Divider()
            Row("text.alignleft", "显示结果摘要") {
                Switch(label: "显示结果摘要", value: $model.prefs.summary)
            }.disabled(!model.prefs.notify || model.hiddenText)
        }
        GroupBoxView("通知事件") {
            notification(.done, enabled: $model.prefs.done)
            Divider()
            notification(.waiting, enabled: $model.prefs.waiting)
            Divider()
            notification(.failed, enabled: $model.prefs.failed)
            Divider()
            notification(.stopped, enabled: $model.prefs.stopped)
        }
        if model.prefs.muted.count > 0 {
            GroupBoxView {
                Row("bell.slash", "已静音 \(model.prefs.muted.count) 个会话") {
                    Button("全部恢复") { model.prefs.muted = SessionMarks() }
                }
            }
        }
    }

    @ViewBuilder private func notification(_ phase: Phase, enabled: Binding<Bool>) -> some View {
        if let label = AlertEvent(phase)?.label {
            Row(label.icon, label.title) {
                Button {
                    model.previewToast(phase)
                } label: {
                    Image(systemName: "paperplane").frame(width: 28, height: 28).contentShape(Rectangle())
                }.buttonStyle(HighlightButtonStyle()).help("发送测试通知").accessibilityLabel("发送" + label.title + "测试通知")
                Switch(label: label.title, value: enabled).disabled(!model.prefs.notify)
            }
        }
    }

    // Edit only wall-clock minutes, independent of today's daylight-saving transition.
    private func quietTime(_ label: String, minutes: Binding<Int>) -> some View {
        DatePicker(label, selection: Binding(get: {
            Date(timeIntervalSinceReferenceDate: Double(minutes.wrappedValue) * 60)
        }, set: { date in
            let value = Int(date.timeIntervalSinceReferenceDate / 60)
            minutes.wrappedValue = (value % 1440 + 1440) % 1440
        }), displayedComponents: .hourAndMinute)
            .labelsHidden().environment(\.timeZone, .gmt).fixedSize()
    }

    @ViewBuilder private var display: some View {
        PanelPreview(model: model)
        GroupBoxView {
            Row("rectangle.compress.vertical", "收起尺寸") {
                Picker("收起尺寸", selection: $model.prefs.compact) {
                    Text("紧凑").tag(true)
                    Text("标准").tag(false)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 139)
            }
            Divider()
            Row("waveform", "波形与展开动画") { Switch(label: "波形与展开动画", value: $model.prefs.animate) }
            Divider()
            Row("list.bullet", "最多显示") {
                Picker("最多显示", selection: $model.prefs.rows) {
                    ForEach(3...7, id: \.self) { Text("\($0) 行").tag($0) }
                }.labelsHidden().frame(width: 85)
            }
        }
        GroupBoxView("显示器") {
            Row("display", "面板位置") {
                Picker("面板位置", selection: $model.prefs.primary) {
                    Text("优先刘海屏").tag(false)
                    Text("主显示器").tag(true)
                }.labelsHidden().frame(width: 125)
            }
        }
    }

    @ViewBuilder private var usage: some View {
        let reports = model.usage
        if reports.isEmpty {
            ContentUnavailableView {
                Label("近期会话未报告额度", systemImage: "chart.bar")
            } actions: {
                Button("管理接入") { model.section = .integrations }
            }.frame(minHeight: 156)
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 254), spacing: 14, alignment: .top)],
                      alignment: .leading, spacing: 14) {
                ForEach(reports) { session in
                    GroupBoxView {
                        HStack(spacing: 5) {
                            Text(session.agent.name).font(.headline).lineLimit(1)
                                .truncationMode(.middle).help(session.agent.name)
                            if model.prefs.footer { QuotaPin(model: model, agent: session.agent) }
                            Spacer(minLength: 2)
                            Text(session.limitDate, style: .time).monospacedDigit()
                                .foregroundStyle(palette.secondary).font(.callout)
                                .help("更新于 " + session.limitDate.formatted(date: .abbreviated, time: .standard))
                        }.frame(minHeight: 44)
                        ForEach(session.limits, id: \.minutes) { limit in
                            Divider()
                            QuotaRow(limit: limit, prefs: model.prefs).frame(minHeight: 84)
                        }
                    }
                }
            }
        }
        GroupBoxView("显示与预警") {
            Row("chart.bar", "在刘海面板显示额度") { Switch(label: "在刘海面板显示额度", value: $model.prefs.footer) }
            Divider()
            Row("clock", "顶栏优先周期") {
                Picker("顶栏优先周期", selection: $model.prefs.quotas.window) {
                    ForEach(QuotaDisplay.Window.allCases, id: \.self) { window in
                        Text(window.rawValue).tag(window)
                    }
                }.labelsHidden().pickerStyle(.segmented).frame(width: 212)
            }.disabled(!model.prefs.footer)
            Divider()
            Row("exclamationmark.triangle", "已用额度预警") {
                Picker("已用额度预警", selection: $model.prefs.quotas.warning) {
                    ForEach(QuotaDisplay.Warning.allCases, id: \.self) { value in
                        Text(value == .off ? "关闭" : "\(value.rawValue)%").tag(value)
                    }
                }.labelsHidden().frame(width: 106)
            }
            Divider()
            Row("percent", "显示方式") {
                Picker("显示方式", selection: $model.prefs.remaining) {
                    Text("已用").tag(false)
                    Text("剩余").tag(true)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 120)
            }
        }
    }

    @ViewBuilder private var shortcuts: some View {
        GroupBoxView("全局") {
            Row("keyboard", "展开或收起刘海") {
                Picker("展开或收起刘海", selection: $model.prefs.hotkey) {
                    ForEach(Hotkey.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.labelsHidden().frame(width: 115)
            }
        }
        if model.keyConflict { Text("快捷键无法注册，请换一个组合。").foregroundStyle(palette.warning) }
        GroupBoxView("当前窗口") {
            Row("rectangle.stack", "工作台、用量、接入") { Text("⌘ 1 / 2 / 3").foregroundStyle(palette.secondary) }
            Divider()
            Row("gearshape", "偏好设置") { Text("⌘ ,").foregroundStyle(palette.secondary) }
            Divider()
            Row("magnifyingglass", "搜索工作台会话") { Text("⌘ F").foregroundStyle(palette.secondary) }
            Divider()
            Row("arrow.up.arrow.down", "在列表中选择会话") { Text("↑  ↓").foregroundStyle(palette.secondary) }
            Divider()
            Row("info.circle", "查看会话详情") { Text("空格键").foregroundStyle(palette.secondary) }
            Divider()
            Row("arrow.up.right", "打开选中会话") { Text("Return").foregroundStyle(palette.secondary) }
            Divider()
            Row("arrow.clockwise", "刷新会话") { Text("⌘ R").foregroundStyle(palette.secondary) }
            Divider()
            Row("escape", "清空搜索或收起刘海面板") { Text("Esc").foregroundStyle(palette.secondary) }
            Divider()
            Row("xmark", "关闭管理窗口") { Text("⌘ W").foregroundStyle(palette.secondary) }
            Divider()
            Row("questionmark.circle", "使用说明") { Text("⌘ ?").foregroundStyle(palette.secondary) }
            Divider()
            Row("power", "退出 NotchPilot") { Text("⌘ Q").foregroundStyle(palette.secondary) }
        }
    }

    private func logSummary(_ agent: Agent) -> String {
        if model.prefs.disabled.contains(agent.id) { return "已暂停" }
        guard model.logsAvailable(agent) else { return "目录不可用" }
        guard let health = model.logHealth[agent.id] else { return "正在读取" }
        var fields = ["\(health.files) 个日志文件"]
        if health.unreadable > 0 { fields.append("\(health.unreadable) 个无法读取") }
        if health.skipped > 0 { fields.append("跳过 \(health.skipped) 条异常记录") }
        if health.duplicates > 0 { fields.append("合并 \(health.duplicates) 个重复会话") }
        return fields.joined(separator: " · ")
    }

    @ViewBuilder private var diagnostics: some View {
        GroupBoxView("本机服务") {
            Row("waveform.path.ecg", "会话监控") { Text(model.ready ? "运行中" : "正在读取") }
            Divider()
            Row("checkmark.shield", "审批服务") { Text(model.bridgeReady ? "运行中" : "不可用") }
            Divider()
            Row("keyboard", "全局快捷键") { Text(model.keyConflict ? "注册失败" : model.prefs.hotkey.rawValue) }
        }
        GroupBoxView("近 24 小时日志") {
            if model.prefs.agents.isEmpty { Text("暂无账号").foregroundStyle(palette.secondary).frame(height: 46) }
            ForEach(model.prefs.agents) { agent in
                if agent.id != model.prefs.agents.first?.id { Divider() }
                let url = agent.logs()
                Row("folder", agent.name, logSummary(agent)) {
                    if model.logsAvailable(agent) {
                        Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                    }
                }
            }
        }
        Button("导出诊断报告…", action: export).controlSize(.regular)
    }

    private func export() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "NotchPilot.txt"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let counts = model.prefs.agents.enumerated().map { index, agent in
            let rows = model.sessions.filter { $0.agent == agent }
            return "\(agent.client.rawValue) #\(index + 1)  \(rows.count) 个会话，\(rows.filter { $0.phase.live }.count) 个活跃，审批接入 \(model.integrated.contains(agent))，\(logSummary(agent))"
        }
        let report = ["NotchPilot \(version)", ProcessInfo.processInfo.operatingSystemVersionString,
                      "审批服务可用 \(model.bridgeReady)", "快捷键冲突 \(model.keyConflict)"] + counts
        do { try report.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8) }
        catch { NSAlert(error: error).runModal() }
    }

    private var updateStatus: String {
        if let error = updates.startupError { return error }
        if let version = updates.stagedVersion { return "退出时将安装 v" + version }
        return updates.lastCheck.map { "上次检查 " + $0.formatted(date: .abbreviated, time: .shortened) } ?? ""
    }

    @ViewBuilder private var about: some View {
        VStack(spacing: 8) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 72, height: 72)
            Text("NotchPilot").font(.system(size: 23, weight: .bold, design: .rounded))
            Text("v" + version).foregroundStyle(palette.secondary)
        }.frame(maxWidth: .infinity).padding(.vertical, 8)
        GroupBoxView {
            Row("arrow.triangle.2.circlepath", updates.waitingForApproval ? "等待审批结束后重启" : "软件更新",
                updateStatus) {
                Button("检查更新") { updates.check() }.disabled(!updates.canCheck)
            }
            Divider()
            Row("clock", "自动更新") {
                Switch(label: "自动更新", value: Binding(
                    get: { updates.automaticUpdates }, set: { updates.setAutomaticUpdates($0) }))
                    .disabled(updates.startupError != nil)
            }
            Divider()
            Row("tag", "版本记录") { Link("GitHub Releases ↗", destination: UpdateController.history) }
        }
        GroupBoxView {
            Row("book", "使用说明") { Button("查看") { model.showingHelp = true } }
            Divider()
            Row("folder", "应用位置") { Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL]) } }
            Divider()
            Row("doc.text", "诊断报告") { Button("导出…", action: export) }
            Divider()
            Row("doc.plaintext", "开源许可") {
                Menu("查看") {
                    ForEach(["LICENSE.txt", "THIRD_PARTY_NOTICES.md", "Sparkle-LICENSE.txt"], id: \.self) { file in
                        Button(file == "LICENSE.txt" ? "MIT 许可" : file == "THIRD_PARTY_NOTICES.md" ? "第三方声明" : "Sparkle 许可") {
                            if let url = Bundle.main.url(forResource: file, withExtension: nil) { NSWorkspace.shared.open(url) }
                        }
                    }
                }.fixedSize()
            }
        }
        Text("© 2026 NotchPilot contributors").font(.caption).foregroundStyle(palette.secondary).frame(maxWidth: .infinity)
    }
}

struct GroupSurface: View {
    @Environment(\.palette) private var palette
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.displayScale) private var scale

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        let strong = palette.highContrast || contrast == .increased
        shape.fill(palette.group)
            .overlay(shape.strokeBorder(strong ? palette.secondary : palette.separator, lineWidth: strong ? 1 : 1 / scale))
    }
}

struct GroupBoxView<Content: View>: View {
    let title: String
    let content: Content
    init(_ title: String = "", @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !title.isEmpty {
                Text(title).font(.headline).padding(.leading, 2).accessibilityAddTraits(.isHeader)
            }
            VStack(spacing: 0) { content }.padding(.horizontal, 15)
                .background { GroupSurface() }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct Row<Content: View>: View {
    let icon: String
    let title: String
    @Environment(\.palette) private var palette
    let subtitle: String
    let content: Content
    init(_ icon: String, _ title: String, _ subtitle: String = "", @ViewBuilder content: () -> Content) {
        self.icon = icon
        self.title = title
        self.subtitle = subtitle
        self.content = content()
    }
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 14)).foregroundStyle(palette.secondary)
                .frame(width: 20).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                if !subtitle.isEmpty { Text(subtitle).font(.callout).foregroundStyle(palette.secondary).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer()
            content
        }.frame(minHeight: subtitle.isEmpty ? 44 : 58)
    }
}

struct Switch: View {
    let label: String
    @Binding var value: Bool
    var body: some View {
        // Applying the switch style to the whole window disables menu picker items.
        Toggle(label, isOn: $value)
            .toggleStyle(.switch).labelsHidden().accessibilityLabel(label).controlSize(.regular)
    }
}
