import AppKit
import SwiftUI
@preconcurrency import PilotCore
import Carbon.HIToolbox
import ServiceManagement

// The accessory app has no Edit menu. Route its shortcuts only to the
// focused text view, including the non-activating approval panel.
func handleEditingShortcut(_ event: NSEvent) -> Bool {
    guard event.type == .keyDown, event.modifierFlags.contains(.command),
          let editor = event.window?.firstResponder as? NSTextView, !editor.hasMarkedText() else { return false }
    let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
    switch (event.charactersIgnoringModifiers?.lowercased(), flags) {
    case ("a", .command): editor.selectAll(nil)
    case ("c", .command): editor.copy(nil)
    case ("x", .command) where editor.isEditable: editor.cut(nil)
    case ("v", .command) where editor.isEditable: editor.paste(nil)
    case ("z", .command) where editor.isEditable: editor.undoManager?.undo()
    case ("z", [.command, .shift]) where editor.isEditable: editor.undoManager?.redo()
    default: return false
    }
    return true
}

final class Panel: NSPanel {
    override var canBecomeKey: Bool { true }
    var crownClick: ((NSPoint) -> Bool)?
    private var consumed = false
    private(set) var targetFrame = NSRect.zero
    private var animating = false

    convenience init(model: Model) {
        self.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                  backing: .buffered, defer: false)
        // Keep AppKit from relocating the notch into the visible work area on display changes.
        isMovable = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 2)
        isReleasedWhenClosed = false
        animationBehavior = .none
        let host = NSHostingView(rootView: PanelView(model: model))
        host.sizingOptions = []
        contentView = host
        NotificationCenter.default.addObserver(self, selector: #selector(panelMoved),
                                               name: NSWindow.didMoveNotification, object: self)
    }

    @objc private func panelMoved() {
        // Window restoration can move the panel after all display notifications have arrived.
        guard !animating, !targetFrame.isEmpty, frame.origin != targetFrame.origin else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.animating, self.frame.origin != self.targetFrame.origin else { return }
            self.setFrameOrigin(self.targetFrame.origin)
        }
    }

    func place(size: NSSize, in screen: NSRect, animate: Bool) {
        let target = NSRect(x: round(screen.midX - size.width / 2), y: screen.maxY - size.height,
                            width: size.width, height: size.height)
        let changed = target != targetFrame
        // A wake can leave the window displaced even when the target is unchanged.
        if !changed && (frame == target || (animate && animating)) { return }
        targetFrame = target
        animating = animate && changed
        // A direct setFrame does not cancel an in-flight animation on the previous screen.
        NSAnimationContext.runAnimationGroup { context in
            context.duration = animating ? 0.18 : 0
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            animator().setFrame(target, display: true)
        } completionHandler: { [weak self] in
            guard let self, self.targetFrame == target else { return }
            self.animating = false
        }
    }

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
    private var previousFullScan: Date?
    private var resumedAt: Date?
    private var manager: NSWindow?
    private var refreshQueued = false
    private var panel: Panel!
    private var item: NSStatusItem!
    private var hotKey: EventHotKeyRef?
    private var hoverTimer: Timer?
    private var panelHover = PanelHover()
    private var showingMenu = false
    private var pending: [UUID: (Data?) -> Void] = [:]
    private var notices = Notices()
    private var uptime: TimeInterval { ProcessInfo.processInfo.systemUptime }

    func applicationDidFinishLaunching(_ notification: Notification) {
        panel = Panel(model: model)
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
        model.openApprovals = { [weak self] in
            guard let self, !self.model.requests.isEmpty else { return }
            self.expand(page: .approvals)
        }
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
            updateStatusIcon()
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
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(screenChanged),
                                                         name: NSWorkspace.screensDidWakeNotification, object: nil)
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if handleEditingShortcut(event) { return nil }
            if let self, let manager = self.manager, event.window === manager,
               manager.attachedSheet == nil, self.handleManagerShortcut(event) { return nil }
            if let self, event.keyCode == 53, event.window === self.panel, self.model.expanded {
                self.collapse()
                return nil
            }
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
            let prefs = self.model.prefs
            if prefs.sound {
                self.model.player.play(prefs.tones.tone(for: .approval, default: prefs.chime),
                                       volume: prefs.volume, source: .approval)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 55) { self.answer(request.id, nil) }
        }
        poll(force: true)
        if CommandLine.arguments.contains("--settings") { openManager(.theme) }
        Timer.scheduledTimer(withTimeInterval: 1.6, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }.tolerance = 0.3
    }

    private func updateHoverTimer() {
        // An open panel still needs auto-collapse, and a notice needs its countdown.
        guard model.prefs.hover || model.expanded || model.toast != nil else {
            hoverTimer?.invalidate()
            hoverTimer = nil
            panelHover = PanelHover()
            return
        }
        guard hoverTimer == nil else { return }
        hoverTimer = Timer.scheduledTimer(withTimeInterval: 0.09, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.hover() }
        }
        hoverTimer?.tolerance = 0.025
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

    private func updatePause(at now: Date) {
        let prefs = model.prefs
        let end = prefs.quietHours.pauseEnd(at: now, manual: prefs.pauseUntil)
        guard end != model.pauseEnd else { return }
        if let previous = model.pauseEnd, end == nil { resumedAt = min(previous, now) }
        model.pauseEnd = end
        if end != nil {
            if model.player.source == .task { model.player.stop() }
            clearNotices()
            layout()
        }
        updateStatusIcon()
    }

    private func poll(force: Bool = false) {
        let now = Date()
        if let end = model.prefs.pauseUntil, end <= now { model.prefs.pauseUntil = nil }
        updatePause(at: now)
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
        queue.async { [monitor] in
            let sessions = monitor.poll(force: force, agents: agents)
            let health = monitor.health
            let fullScan = monitor.lastFullScan
            DispatchQueue.main.async { self.publish(sessions, health: health, fullScan: fullScan) }
        }
    }

    private func publish(_ sessions: [Session], health: [String: LogHealth], fullScan: Date) {
        polling = false
        if refreshQueued {
            refreshQueued = false
            poll(force: true)
            return
        }
        if model.refreshing { model.refreshing = false }
        if model.logHealth != health { model.logHealth = health }
        // Resumed older files may only reappear on a full scan. A newer
        // incremental poll must not suppress a completion in one of them.
        let since = previousFullScan
        previousFullScan = fullScan
        guard model.sessions != sessions || !model.ready else { return }
        let previous = model.sessions
        model.sessions = sessions
        defer {
            if !model.ready { model.ready = true }
            layout()
        }
        guard model.ready, model.prefs.notify else { return }
        let prefs = model.prefs
        let changed = Notices.changes(from: previous, to: sessions, since: since, now: Date(),
                                      pausedUntil: model.pauseEnd ?? resumedAt, quietHours: prefs.quietHours,
                                      allows: prefs.shouldNotify)
        if !changed.isEmpty {
            model.history.record(changed)
            if prefs.sound {
                model.player.play(prefs.tones.tone(for: changed, default: prefs.chime), volume: prefs.volume)
            }
            if !model.expanded { notices.append(changed, seconds: prefs.seconds, now: uptime) }
        }
        reconcileNotices()
    }

    private func reconcileNotices() {
        guard let current = notices.current else { return }
        let prefs = model.prefs
        let sample = current.thread == "preview" && current.agent == .codex
        notices.reconcile(with: sample ? model.sessions + [current] : model.sessions,
                          seconds: prefs.seconds, now: uptime) { session in
            (sample && session.id == current.id) || prefs.shouldNotify(session)
        }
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
        guard notices.current != nil || model.toast != nil else { return }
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
        let prefs = model.prefs
        if prefs.sound, let event = AlertEvent(phase) {
            model.player.play(prefs.tones.tone(for: event, default: prefs.chime), volume: prefs.volume)
        }
        notices.append([session], seconds: model.prefs.seconds, now: uptime)
        syncNotice()
    }

    private func apply(_ old: Preferences) {
        let p = model.prefs
        if !p.sound && old.sound { model.player.stop() }
        if p.volume != old.volume { model.player.adjustVolume(p.volume) }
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
            previousFullScan = nil
            model.logHealth = [:]
            let retained = Set(p.monitored)
            model.quotaReports = model.quotaReports.filter { retained.contains($0.value.agent) }
            model.sessions.removeAll { !retained.contains($0.agent) }
            if case .details(let id) = model.page, !model.sessions.contains(where: { $0.id == id }) {
                model.page = .list
            }
            clearNotices()
            poll(force: true)
        }
        if old.pauseUntil != p.pauseUntil || old.quietHours != p.quietHours { updatePause(at: Date()) }
        if old.notify != p.notify {
            if p.notify { resumedAt = Date() }
            else if model.player.source == .task { model.player.stop() }
            updateStatusIcon()
        }
        if !p.notify || model.pauseEnd != nil { clearNotices() }
        else { reconcileNotices() }
        if p.seconds != old.seconds { notices.restart(seconds: p.seconds, now: uptime) }
        if p.privacy && !old.privacy && model.page == .approvals { model.show(.list) }
        if old.primary != p.primary { screenChanged() }
        else { layout() }
    }

    private var screen: NSScreen? {
        if model.prefs.primary { return NSScreen.screens.first }
        return NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.screens.first
    }
    @objc private func wake() { screenChanged(); poll(force: true) }
    @objc private func screenChanged() {
        // Re-read the display list and safe area after a burst of configuration changes.
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(alignPanel), object: nil)
        perform(#selector(alignPanel), with: nil, afterDelay: 0.5)
        alignPanel()
    }
    @objc private func alignPanel() {
        layout(animate: false)
        panel.orderFrontRegardless()
    }
    private func layout(animate: Bool = true) {
        updateHoverTimer()
        guard let screen else { return }
        let gap: CGFloat
        if let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea {
            gap = max(0, r.minX - l.maxX)
        } else { gap = 0 }
        let bar = screen.safeAreaInsets.top > 0 ? screen.safeAreaInsets.top : NSStatusBar.system.thickness
        if model.gap != gap { model.gap = gap }
        if model.bar != bar { model.bar = bar }
        panel.hasShadow = model.expanded || model.toast != nil
        panel.place(size: model.size, in: screen.frame,
                    animate: animate && model.prefs.animate && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    private func hover() {
        guard !showingMenu else { return }
        let point = NSEvent.mouseLocation
        var target = panel.targetFrame
        if model.toast != nil {
            let inside = target.insetBy(dx: -4, dy: -4).contains(point)
            notices.tick(inside: inside, seconds: model.prefs.seconds, now: uptime)
            if model.toast != notices.current { syncNotice(); return }
            // Keep the notification body clickable, including its top edge.
            target = CGRect(x: target.minX, y: target.maxY - model.bar, width: target.width, height: model.bar)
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

    // Accessory apps have no main menu to provide the standard window commands.
    private func handleManagerShortcut(_ event: NSEvent) -> Bool {
        let keys = event.modifierFlags.intersection([.command, .control, .option, .shift])
        let key = event.charactersIgnoringModifiers?.lowercased()
        if keys == [.command, .shift], key == "?" || key == "/" {
            model.showingHelp = true
            return true
        }
        guard keys == .command else { return false }
        switch key {
        case "1": model.section = .sessions
        case "2": model.section = .usage
        case "3": model.section = .integrations
        case ",": model.section = .general
        case "f":
            model.section = .sessions
            model.focusSearch = true
        case "r": if !model.refreshing { model.refresh() }
        case "w": manager?.performClose(nil)
        case "q": NSApp.terminate(nil)
        default: return false
        }
        return true
    }

    private func openManager(_ section: SectionID? = nil) {
        collapse()
        model.readServices()
        if let section { model.section = section }
        if manager == nil {
            let window = NSWindow(contentRect: .zero,
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
            configureManagerWindow(window, model: model)
            window.center()
            window.setFrameAutosaveName("PilotDashboard")
            manager = window
        }
        NSApp.activate(ignoringOtherApps: true)
        manager?.makeKeyAndOrderFront(nil)
    }

    private func updateStatusIcon() {
        let pause = model.prefs.notify ? model.pauseLabel : nil
        let symbol = pause == nil ? "location.north.circle" : "bell.slash.circle"
        item.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "NotchPilot")
        item.button?.toolTip = "NotchPilot · " + (pause.map { "任务通知暂停至 " + $0 } ?? "打开工作台")
    }

    @objc private func statusClicked() {
        guard NSApp.currentEvent?.type == .rightMouseUp || NSApp.currentEvent?.modifierFlags.contains(.control) == true else {
            openManager()
            return
        }
        showingMenu = true
        defer { showingMenu = false }
        let menu = NSMenu()
        @discardableResult
        func add(_ title: String, _ key: String, to target: NSMenu = menu) -> NSMenuItem {
            let option = target.addItem(withTitle: title, action: #selector(selectOption(_:)), keyEquivalent: "")
            option.target = self
            option.representedObject = key
            return option
        }
        add("工作台", "sessions")
        add("偏好设置…", "general")
        add(model.expanded ? "收起面板" : "展开面板", "toggle")
        add("最近通知", "history")
        add("刷新会话", "refresh")
        menu.addItem(.separator())
        add("隐藏会话内容", "privacy").state = model.hiddenText ? .on : .off
        if model.prefs.notify {
            if let end = model.pauseLabel {
                add("恢复任务通知（已暂停至 " + end + "）", "resume")
            } else {
                let submenu = NSMenu()
                for option in NoticePause.allCases { add(option.rawValue, option.rawValue, to: submenu) }
                menu.addItem(withTitle: "暂停任务通知", action: nil, keyEquivalent: "").submenu = submenu
            }
        }
        menu.addItem(.separator())
        add("使用说明", "help")
        add("检查更新…", "updates")
        add("退出 NotchPilot", "quit")
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    @objc private func selectOption(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        if let pause = NoticePause(rawValue: key) {
            model.prefs.pauseUntil = pause.end(from: Date())
            return
        }
        switch key {
        case "sessions": openManager(.sessions)
        case "general": openManager(.general)
        case "help", "history":
            openManager()
            guard manager?.attachedSheet == nil else { return }
            model.showingHistory = key == "history"
            model.showingHelp = key == "help"
        case "quit": NSApp.terminate(nil)
        case "toggle": toggle()
        case "refresh": model.refresh()
        case "privacy": model.prefs.privacy.toggle()
        case "resume": model.prefs.resumeNotifications()
        case "updates":
            openManager(.about)
            model.updates.check()
        default: openManager()
        }
    }
}
