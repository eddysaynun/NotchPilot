import AppKit
import SwiftUI
@preconcurrency import PilotCore
import Carbon.HIToolbox
import ServiceManagement

final class Panel: NSPanel {
    override var canBecomeKey: Bool { true }
    var crownClick: ((NSPoint) -> Bool)?
    private var consumed = false
    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown {
            consumed = crownClick?(event.locationInWindow) == true
            if consumed { return }
        }
        if event.type == .leftMouseUp && consumed { consumed = false; return }
        super.sendEvent(event)
    }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

@MainActor
final class Controller: NSObject, NSApplicationDelegate {
    let model = Model()
    private let monitor = Monitor()
    private let queue = DispatchQueue(label: "pilot.monitor", qos: .utility)
    private var polling = false
    private var previousScan: Date?
    private var manager: NSWindow?
    private var refreshQueued = false
    private var panel: Panel!
    private var item: NSStatusItem!
    private var hotKey: EventHotKeyRef?
    private var timer: Timer?
    private var panelHover = PanelHover()
    private var showingMenu = false
    private var pending: [UUID: (Data?) -> Void] = [:]
    private var notices = Notices()
    private var uptime: TimeInterval { ProcessInfo.processInfo.systemUptime }
    private var lastFrame = NSRect.zero

    func applicationDidFinishLaunching(_ notification: Notification) {
        panel = Panel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                      backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 2)
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        let host = NSHostingView(rootView: PanelView(model: model))
        host.sizingOptions = []
        panel.contentView = host
        panel.crownClick = { [weak self] point in
            guard let self, !self.model.expanded,
                  point.y >= self.panel.frame.height - self.model.bar - 2 else { return false }
            self.toggle()
            return true
        }
        model.close = { [weak self] in self?.collapse() }
        model.resize = { [weak self] in self?.layout() }
        model.menu = { [weak self] in self?.openManager(.display) }
        model.manage = { [weak self] in self?.openManager(.sessions) }
        model.apply = { [weak self] old in self?.apply(old) }
        model.refresh = { [weak self] in
            self?.model.readServices()
            self?.model.refreshHermes(force: true)
            self?.poll(force: true)
        }
        model.previewToast = { [weak self] phase in self?.testToast(phase) }
        model.dismissToast = { [weak self] in self?.nextNotice() }
        model.respond = { [weak self] id, data in self?.answer(id, data) }
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "location.north.circle", accessibilityDescription: "NotchPilot")
            button.toolTip = "NotchPilot · 打开工作台"
            button.target = self
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.action = #selector(statusClicked)
        }
        model.updates.startIfPackaged()
        setupKey()
        screenChanged()
        NotificationCenter.default.addObserver(self, selector: #selector(screenChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(wake),
                                                         name: NSWorkspace.didWakeNotification, object: nil)
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53, self?.model.expanded == true { self?.collapse(); return nil }
            return event
        }
        model.readServices()
        model.bridgeReady = Bridge().listen(agents: { [weak self] in self?.model.prefs.agents ?? [] },
                                           quota: { [weak self] in self?.model.recordQuota($0, limits: $1) }) { [weak self] request, reply in
            guard let self else { reply(nil); return }
            self.pending[request.id] = reply
            self.model.requests.append(request)
            if !self.model.hiddenText && self.model.requests.count == 1 {
                self.expand(page: .approvals)
            }
            self.model.prefs.play()
            DispatchQueue.main.asyncAfter(deadline: .now() + 55) { self.answer(request.id, nil) }
        }
        poll(force: true)
        if CommandLine.arguments.contains("--settings") { openManager(.theme) }
        Timer.scheduledTimer(withTimeInterval: 1.6, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }.tolerance = 0.3
        timer = Timer.scheduledTimer(withTimeInterval: 0.09, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.hover() }
        }
        timer?.tolerance = 0.025
    }

    private func setupKey() {
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, ctx in
            guard let ctx else { return OSStatus(eventNotHandledErr) }
            let target = Unmanaged<Controller>.fromOpaque(ctx).takeUnretainedValue()
            target.toggle()
            return noErr
        }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), nil)
        registerKey()
    }

    private func registerKey() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
        model.keyConflict = false
        let modifiers: Int
        switch model.prefs.hotkey {
        case .none: return
        case .control: modifiers = controlKey | optionKey
        case .command: modifiers = cmdKey | optionKey
        case .shift: modifiers = controlKey | shiftKey
        }
        let status = RegisterEventHotKey(UInt32(kVK_ANSI_I), UInt32(modifiers),
                            EventHotKeyID(signature: 0x50554c53, id: 1), GetApplicationEventTarget(), 0, &hotKey)
        model.keyConflict = status != noErr
    }

    private func answer(_ id: UUID, _ result: Data?) {
        guard let callback = pending.removeValue(forKey: id) else { return }
        callback(result)
        model.requests.removeAll { $0.id == id }
        model.updates.resumeIfSafe()
        if model.requests.isEmpty && model.page == .approvals {
            if model.pinned { model.show(.list) } else { collapse() }
        }
    }

    private func poll(force: Bool = false) {
        model.refreshHermes(force: false)
        if model.quotaReports.values.contains(where: { $0.limitDate.timeIntervalSinceNow < -86400 }) {
            model.quotaReports = model.quotaReports.filter { $0.value.limitDate.timeIntervalSinceNow >= -86400 }
        }
        if force { model.refreshing = true }
        if polling {
            if force { refreshQueued = true }
            return
        }
        polling = true
        let agents = model.prefs.monitored
        let began = Date()
        queue.async { [monitor] in
            let sessions = monitor.poll(force: force, agents: agents)
            DispatchQueue.main.async { self.publish(sessions, began: began) }
        }
    }

    private func publish(_ sessions: [Session], began: Date) {
        polling = false
        if refreshQueued {
            refreshQueued = false
            poll(force: true)
            return
        }
        if model.refreshing { model.refreshing = false }
        let since = previousScan
        previousScan = began
        guard model.sessions != sessions || !model.ready else { return }
        let previous = model.sessions
        model.sessions = sessions
        defer { model.ready = true; layout() }
        guard model.ready, model.prefs.notify else { return }
        let changed = sessions.filter { current in
            guard model.prefs.shouldNotify(current.phase), current.updated.timeIntervalSinceNow > -45 else { return false }
            if let prior = previous.first(where: { $0.id == current.id }) { return prior.phase != current.phase }
            // Short tasks can start and finish between two polls.
            return since.map { current.updated >= $0 } ?? false
        }
        guard !changed.isEmpty else { return }
        model.prefs.play()
        guard !model.expanded else { return }
        notices.append(changed, seconds: model.prefs.seconds, now: uptime)
        syncNotice()
    }

    private func syncNotice() {
        if model.toast != notices.current { model.toast = notices.current }
        if model.queuedNotices != notices.waiting.count { model.queuedNotices = notices.waiting.count }
        layout()
    }

    private func nextNotice() {
        notices.next(seconds: model.prefs.seconds, now: uptime)
        if notices.current == nil { panelHover.dismissed() }
        syncNotice()
    }

    private func clearNotices() {
        notices = Notices()
        model.toast = nil
        model.queuedNotices = 0
    }

    private func testToast(_ phase: Phase) {
        collapse()
        var session = Session(agent: .codex, thread: "preview")
        session.title = "测试通知 · 构建应用"
        session.cwd = "/Projects/NotchPilot"
        session.phase = phase
        switch phase {
        case .failed: session.reply = "构建失败，请查看错误日志"
        case .waiting: session.activity = "等待你确认下一步操作"
        case .stopped: session.activity = "已停止执行构建命令"
        default: session.reply = "构建成功，所有检查通过"
        }
        model.prefs.play()
        notices.append([session], seconds: model.prefs.seconds, now: uptime)
        syncNotice()
    }

    private func apply(_ old: Preferences) {
        let p = model.prefs
        if p.theme.mode != old.theme.mode { manager?.appearance = p.theme.mode.appearance }
        if p.hotkey != old.hotkey { registerKey() }
        if p.agents != old.agents { model.readServices() }
        if p.hermesQuotas != old.hermesQuotas || p.monitored != old.monitored {
            for agent in p.monitored where agent.client == .hermes {
                if !old.monitored.contains(agent) || old.hermesQuotas?.contains(agent.id) != true {
                    model.nextQuery[agent.id] = nil
                }
            }
            model.refreshHermes(force: false)
        }
        if p.monitored != old.monitored {
            previousScan = nil
            let retained = Set(p.monitored)
            model.quotaReports = model.quotaReports.filter { retained.contains($0.value.agent) }
            model.sessions.removeAll { !retained.contains($0.agent) }
            if case .details(let id) = model.page, !model.sessions.contains(where: { $0.id == id }) {
                model.page = .list
            }
            clearNotices()
            poll(force: true)
        }
        if !p.notify { clearNotices() }
        if p.seconds != old.seconds { notices.restart(seconds: p.seconds, now: uptime) }
        if p.privacy && model.page == .approvals { model.show(.list) }
        if old.primary != p.primary { screenChanged() }
        else { layout() }
    }

    private var screen: NSScreen? {
        if model.prefs.primary { return NSScreen.screens.first }
        return NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.screens.first
    }
    @objc private func wake() { screenChanged(); poll(force: true) }
    @objc private func screenChanged() {
        guard let screen else { return }
        if let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea {
            model.gap = max(0, r.minX - l.maxX)
        } else { model.gap = 0 }
        model.bar = screen.safeAreaInsets.top > 0 ? screen.safeAreaInsets.top : NSStatusBar.system.thickness
        layout(animate: false)
        panel.orderFrontRegardless()
    }
    private func layout(animate: Bool = true) {
        guard let screen else { return }
        let size = model.size
        let frame = NSRect(x: round(screen.frame.midX - size.width/2), y: screen.frame.maxY - size.height,
                           width: size.width, height: size.height)
        guard frame != lastFrame else { return }
        lastFrame = frame
        panel.hasShadow = model.expanded || model.toast != nil
        if animate && model.prefs.animate && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.18
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().setFrame(frame, display: true)
            }
        } else { panel.setFrame(frame, display: true) }
    }

    private func hover() {
        guard !showingMenu else { return }
        let point = NSEvent.mouseLocation
        var target = lastFrame
        if model.toast != nil {
            let inside = lastFrame.insetBy(dx: -4, dy: -4).contains(point)
            notices.tick(inside: inside, seconds: model.prefs.seconds, now: uptime)
            if model.toast != notices.current { syncNotice(); return }
            // Keep the notification body clickable, including its top edge.
            target = CGRect(x: lastFrame.minX, y: lastFrame.maxY - model.bar, width: lastFrame.width, height: model.bar)
        }
        let inside = PanelHover.contains(point, frame: target, gap: model.toast == nil ? model.gap : 0, expanded: model.expanded)
        switch panelHover.update(inside: inside, expanded: model.expanded,
                                 delay: model.prefs.hover ? model.prefs.hoverDelay : nil,
                                 keepOpen: model.pinned || model.page == .approvals, now: uptime) {
        case .expand: expand(page: model.requests.isEmpty || model.hiddenText ? .list : .approvals)
        case .collapse: collapse(suppressHover: false)
        case nil: break
        }
    }
    private func toggle() {
        if model.expanded { collapse() }
        else {
            panelHover.openedManually(now: uptime)
            expand(page: model.requests.isEmpty || model.hiddenText ? .list : .approvals)
        }
    }
    private func expand(page: Page) {
        clearNotices()
        model.expanded = true
        model.page = page
        layout()
        panel.orderFrontRegardless()
    }
    private func collapse(suppressHover: Bool = true) {
        model.pinned = false
        model.expanded = false
        model.page = .list
        clearNotices()
        panelHover.dismissed(suppressHover: suppressHover)
        layout()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openManager()
        return true
    }

    private func openManager(_ section: SectionID? = nil) {
        collapse()
        model.readServices()
        if let section { model.section = section }
        if manager == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 840, height: 660),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
            window.appearance = model.prefs.theme.mode.appearance
            window.title = "NotchPilot"
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isReleasedWhenClosed = false
            window.isMovableByWindowBackground = true
            window.minSize = NSSize(width: 740, height: 560)
            let host = NSHostingView(rootView: ManagerView(model: model))
            host.sizingOptions = []
            window.contentView = host
            window.center()
            window.setFrameAutosaveName("PilotDashboard")
            manager = window
        }
        NSApp.activate(ignoringOtherApps: true)
        manager?.makeKeyAndOrderFront(nil)
    }

    @objc private func statusClicked() {
        guard NSApp.currentEvent?.type == .rightMouseUp || NSApp.currentEvent?.modifierFlags.contains(.control) == true else {
            openManager()
            return
        }
        showingMenu = true
        defer { showingMenu = false }
        let menu = NSMenu()
        for (label, key) in [("管理 NotchPilot…", "manage"), (model.expanded ? "收起面板" : "展开面板", "toggle"),
                             ("刷新会话", "refresh"), ("检查更新…", "updates"), ("退出 NotchPilot", "quit")] {
            if key == "quit" { menu.addItem(.separator()) }
            let option = menu.addItem(withTitle: label, action: #selector(selectOption(_:)), keyEquivalent: "")
            option.target = self
            option.representedObject = key
        }
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    @objc private func selectOption(_ sender: NSMenuItem) {
        switch sender.representedObject as? String {
        case "quit": NSApp.terminate(nil)
        case "toggle": toggle()
        case "refresh": poll(force: true)
        case "updates":
            openManager(.about)
            model.updates.check()
        default: openManager()
        }
    }
}
