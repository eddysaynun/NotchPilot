import AppKit
import ServiceManagement
import SwiftUI
import PilotCore

let productName = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "NotchPilot"

enum Page: Equatable { case list, quota, details(String), approvals }
enum Filter: String, CaseIterable { case all = "全部", live = "进行中", past = "已结束" }

final class Model: ObservableObject {
    @Published var section = SectionID.sessions
    @Published var sessions: [Session] = []
    @Published var expanded = false
    @Published var pinned = false
    @Published var page = Page.list
    @Published var filter = Filter.all
    @Published var gap: CGFloat = 185
    @Published var bar: CGFloat = 33
    @Published var toast: Session?
    @Published var requests: [Approval] = []
    @Published var prefs = Preferences.load() {
        didSet {
            guard oldValue != prefs else { return }
            if let data = try? JSONEncoder().encode(prefs) { UserDefaults.standard.set(data, forKey: "preferences.v2") }
            apply(oldValue)
        }
    }
    var hiddenText: Bool { prefs.privacy }
    @Published var startup = SMAppService.Status.notRegistered
    @Published var integrated = Set<Agent>()
    @Published var bridgeReady = false
    @Published var keyConflict = false
    @Published var refreshing = false
    var apply: (Preferences) -> Void = { _ in }
    var refresh: () -> Void = {}
    var previewToast: () -> Void = {}
    var manage: () -> Void = {}
    @Published var ready = false

    var resize: () -> Void = {}
    var menu: () -> Void = {}
    var close: () -> Void = {}
    var respond: (UUID, Data?) -> Void = { _,_ in }
    var active: [Session] { sessions.filter { $0.phase.live } }
    var attention: Int { requests.count + sessions.filter { $0.phase == .waiting }.count }
    var visible: [Session] {
        let list: [Session]
        switch filter {
        case .all: list = sessions
        case .live: list = active
        case .past: list = sessions.filter { !$0.phase.live }
        }
        // Stable order while a tool is writing prevents targets moving under the pointer.
        return list.sorted { a, b in
            func rank(_ s: Session) -> Int { s.phase == .waiting ? 0 : s.phase.live ? 1 : 2 }
            if rank(a) != rank(b) { return rank(a) < rank(b) }
            if a.phase.live { return (a.started ?? .distantPast) > (b.started ?? .distantPast) }
            return a.updated > b.updated
        }
    }
    var usage: [Session] {
        Agent.allCases.compactMap { agent in
            sessions.filter { $0.agent == agent && !$0.limits.isEmpty }.max { $0.limitDate < $1.limitDate }
        }
    }
    func show(_ page: Page) {
        self.page = page
        resize()
    }
    var size: CGSize {
        guard expanded else {
            if toast != nil { return CGSize(width: max(320, gap + 146), height: bar + 47) }
            return CGSize(width: gap + (prefs.compact ? 80 : 146), height: bar)
        }
        let content: CGFloat
        switch page {
        case .list: content = 52 + max(128, CGFloat(min(prefs.rows, visible.count)) * 62) + (prefs.footer ? 63 : 16)
        case .details: content = 322
        case .approvals: content = 365
        case .quota: content = max(175, CGFloat(usage.map { $0.limits.count }.reduce(0,+)) * 65 + CGFloat(usage.count * 30)) + 60
        }
        return CGSize(width: max(468, gap + 254), height: bar + content)
    }
    func copy(_ value: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
    }

    func jump(_ session: Session) {
        close()
        if session.thread == "preview" { return }
        if session.agent == .claude || !session.desktop {
            let apps = ["com.googlecode.iterm2", "dev.warp.Warp-Stable", "com.apple.Terminal", "com.microsoft.VSCode"]
            for id in apps {
                if let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first {
                    app.activate()
                    return
                }
            }
            if !session.cwd.isEmpty { NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: session.cwd) }
            return
        }
        let link = "codex://threads/" + session.thread
        if let app = Self.instance(session.agent) {
            let target = NSAppleEventDescriptor(processIdentifier: app.processIdentifier)
            let event = NSAppleEventDescriptor(eventClass: AEEventClass(kInternetEventClass),
                                              eventID: AEEventID(kAEGetURL), targetDescriptor: target,
                                              returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
            event.setParam(NSAppleEventDescriptor(string: link), forKeyword: AEKeyword(keyDirectObject))
            app.activate()
            DispatchQueue.global().async { _ = try? event.sendEvent(options: .noReply, timeout: 2) }
        } else if session.agent == .second {
            let app = URL(fileURLWithPath: "/Applications/ChatGPT B.app")
            NSWorkspace.shared.openApplication(at: app, configuration: .init()) { _, _ in }
        } else if let url = URL(string: link) { NSWorkspace.shared.open(url) }
    }

    static func instance(_ agent: Agent) -> NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.openai.codex").first { app in
            let task = Process(), pipe = Pipe()
            task.executableURL = URL(fileURLWithPath: "/bin/ps")
            task.arguments = ["-p", String(app.processIdentifier), "-o", "command="]
            task.standardOutput = pipe
            guard (try? task.run()) != nil else { return false }
            let command = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            return !command.isEmpty && command.contains("/.codex-b/desktop-data") == (agent == .second)
        }
    }
}
