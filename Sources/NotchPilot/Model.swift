import AppKit
import ServiceManagement
import SwiftUI
import PilotCore

let productName = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "NotchPilot"

enum Page: Equatable { case list, quota, details(String), approvals }
enum Filter: String, CaseIterable { case all = "全部", live = "进行中", past = "已结束", starred = "已关注" }

final class Model: ObservableObject {
    @MainActor lazy var updates = UpdateController { [weak self] in self?.requests.isEmpty == false }
    @Published var section = SectionID.sessions {
        didSet { if section == .integrations && oldValue != section { discoverAccounts() } }
    }
    @Published var showingHelp = false
    @Published var showingHistory = false
    @Published var focusSearch = false
    @Published var candidates: [Agent] = []
    @Published var sessions: [Session] = [] {
        didSet {
            guard !history.entries.isEmpty else { return }
            var retained = history
            retained.retainSessions(in: sessions)
            if retained != history { history = retained }
        }
    }
    @Published var history = NoticeHistory()
    @Published var logHealth = [String: LogHealth]()
    @Published var quotaReports = [String: Session]()
    @Published var claudeQuotas = Set<String>()
    @Published var querying = Set<String>()
    @Published var quotaErrors = [String: String]()
    var nextQuery = [String: Date]()
    @Published var expanded = false
    @Published var pinned = false
    @Published var page = Page.list
    @Published var filter = Filter.all
    @Published var gap: CGFloat = 185
    @Published var bar: CGFloat = 33
    @Published var toast: Session?
    @Published var requests: [Approval] = []
    let player = AlertPlayer()
    let preview: Bool
    init(prefs: Preferences = .load(), preview: Bool = false) {
        self.prefs = prefs
        self.preview = preview
        pauseEnd = prefs.quietHours.pauseEnd(at: Date(), manual: prefs.pauseUntil)
    }
    func discoverAccounts() {
        guard !preview && section == .integrations else { return }
        candidates = Agent.discover(excluding: prefs.agents)
    }
    func logsAvailable(_ agent: Agent) -> Bool { preview || Agent.readable(agent.logs()) }
    @Published var prefs: Preferences {
        didSet {
            guard oldValue != prefs, !preview else { return }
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
    var previewToast: (Phase) -> Void = { _ in }
    var dismissToast: () -> Void = {}
    @Published var queuedNotices = 0
    @Published var pauseEnd: Date?
    var pauseLabel: String? {
        guard let pauseEnd else { return nil }
        let style: DateFormatter.Style = Calendar.current.isDateInToday(pauseEnd) ? .none : .short
        return DateFormatter.localizedString(from: pauseEnd, dateStyle: style, timeStyle: .short)
    }
    var manage: () -> Void = {}
    var openApprovals: () -> Void = {}
    @Published var ready = false

    var resize: () -> Void = {}
    var menu: () -> Void = {}
    var close: () -> Void = {}
    var respond: (UUID, Data?) -> Void = { _,_ in }
    var active: [Session] { sessions.filter { $0.phase.live } }
    var attention: Int { requests.count + sessions.filter { $0.phase == .waiting }.count }
    private var filtered: [Session] {
        switch filter {
        case .all: return sessions
        case .live: return active
        case .past: return sessions.filter { !$0.phase.live }
        case .starred: return sessions.filter(prefs.stars.contains)
        }
    }
    var visible: [Session] { filtered.sorted(by: prefs.stars.precedes) }
    var quotas: AccountQuotas {
        AccountQuotas(monitored: prefs.monitored, sessions: sessions + quotaReports.values, preferredID: prefs.quotaAccountID)
    }
    var usage: [Session] { quotas.accounts }
    var headerQuotas: AccountQuotas? { prefs.footer ? quotas : nil }
    func show(_ page: Page) {
        self.page = page
        resize()
    }
    var size: CGSize {
        guard expanded else {
            if toast != nil { return CGSize(width: max(396, gap + 146), height: bar + (hiddenText ? 52 : 72)) }
            return CGSize(width: gap + (prefs.compact ? 80 : 146), height: bar)
        }
        let content: CGFloat
        switch page {
        case .list:
            let rows = CGFloat(min(prefs.rows, filtered.count))
            let height = rows * PanelMetrics.rowHeight(privateMode: hiddenText)
            content = PanelMetrics.filters + (rows == 0 ? 80 : height) + PanelMetrics.bottom
        case .details: content = 322
        case .approvals: content = 365
        case .quota: content = min(460, max(175, CGFloat(usage.map { $0.limits.count }.reduce(0,+)) * 65 + CGFloat(usage.count * 30))) + 60
        }
        return CGSize(width: max(580, gap + 388), height: bar + content)
    }
    func copy(_ field: SessionField, from session: Session) {
        guard let value = field.value(in: session, privacy: hiddenText) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
    }

    func revealProject(_ session: Session) {
        guard !hiddenText, !session.cwd.isEmpty else { return }
        NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: session.cwd)
    }

    func jump(_ session: Session) {
        if toast?.id == session.id { dismissToast() } else { close() }
        if preview || session.thread == "preview" { return }
        if session.agent.client == .cursor {
            if let editor = NSWorkspace.shared.runningApplications.first(where: { $0.localizedName == "Cursor" }) {
                editor.activate()
                return
            }
            if !hiddenText {
                NSWorkspace.shared.activateFileViewerSelecting([session.agent.logs().appendingPathComponent(session.thread)])
            }
            return
        }
        if !session.desktop {
            let apps = ["com.googlecode.iterm2", "dev.warp.Warp-Stable", "com.apple.Terminal", "com.microsoft.VSCode"]
            for id in apps {
                if let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first {
                    app.activate()
                    return
                }
            }
            revealProject(session)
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
        } else if session.agent.isSecond {
            let app = URL(fileURLWithPath: "/Applications/ChatGPT B.app")
            NSWorkspace.shared.openApplication(at: app, configuration: .init()) { _, _ in }
        } else if session.agent.isPrimary, let url = URL(string: link) {
            NSWorkspace.shared.open(url)
        } else if !hiddenText {
            NSWorkspace.shared.activateFileViewerSelecting([session.agent.root()])
        }
    }

    static func instance(_ agent: Agent) -> NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.openai.codex").first { app in
            let task = Process(), pipe = Pipe()
            task.executableURL = URL(fileURLWithPath: "/bin/ps")
            task.arguments = ["-p", String(app.processIdentifier), "-o", "command="]
            task.standardOutput = pipe
            guard (try? task.run()) != nil else { return false }
            let command = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            let directory = agent.root().appendingPathComponent("desktop-data").path
            if command.contains(directory) { return true }
            return agent.isPrimary && !command.isEmpty && !command.contains("/desktop-data")
        }
    }
}
