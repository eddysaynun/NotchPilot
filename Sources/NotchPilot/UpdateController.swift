import Combine
import Foundation
import Sparkle

@MainActor
final class UpdateController: NSObject, ObservableObject, SPUUpdaterDelegate {
    @Published private(set) var canCheck = false
    @Published private(set) var automaticUpdates = false

    static let history = URL(string: "https://github.com/eddysaynun/NotchPilot/releases")!
    @Published private(set) var lastCheck: Date?
    @Published private(set) var stagedVersion: String?
    @Published private(set) var startupError: String?
    private let hasApprovals: () -> Bool
    @Published private var pendingInstall: (() -> Void)?
    var waitingForApproval: Bool { pendingInstall != nil }

    private let driver: SPUUserDriver
    private lazy var updater = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: driver, delegate: self)

    init(userDriver: SPUUserDriver? = nil, hasApprovals: @escaping () -> Bool) {
        self.hasApprovals = hasApprovals
        driver = userDriver ?? SPUStandardUserDriver(hostBundle: .main, delegate: nil)
        super.init()
    }

    func startIfPackaged() {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        do { try start() } catch { startupError = error.localizedDescription }
    }

    func start() throws {
        try updater.start()
        updater.publisher(for: \.lastUpdateCheckDate).assign(to: &$lastCheck)
        updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheck)
        updater.publisher(for: \.automaticallyChecksForUpdates)
            .combineLatest(updater.publisher(for: \.automaticallyDownloadsUpdates))
            .map { $0 && $1 }
            .assign(to: &$automaticUpdates)
    }

    func check() {
        guard canCheck else { return }
        updater.checkForUpdates()
    }

    func setAutomaticUpdates(_ enabled: Bool) {
        if enabled { updater.automaticallyChecksForUpdates = true }
        updater.automaticallyDownloadsUpdates = enabled
        if !enabled { updater.automaticallyChecksForUpdates = false }
    }

    func updater(_ updater: SPUUpdater, shouldProceedWithUpdate item: SUAppcastItem, updateCheck: SPUUpdateCheck) throws {
        #if !arch(arm64)
        throw NSError(domain: "NotchPilot.Update", code: 3, userInfo: [
            NSLocalizedDescriptionKey: "当前更新包仅支持 Apple 芯片，请从源码构建。"
        ])
        #else
        guard item.installationType == "application" else {
            throw NSError(domain: "NotchPilot.Update", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "仅支持 NotchPilot 应用更新。"
            ])
        }
        guard !hasApprovals() else {
            throw NSError(domain: "NotchPilot.Update", code: 2, userInfo: [
                NSLocalizedDescriptionKey: "请先处理待审批请求，再更新 NotchPilot。"
            ])
        }
        #endif
    }

    func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
                 immediateInstallationBlock immediateInstallHandler: @escaping () -> Void) -> Bool {
        stagedVersion = item.displayVersionString
        return false // Sparkle installs on normal quit without interrupting the user.
    }

    // A new approval may arrive during a download.
    func updater(_ updater: SPUUpdater, shouldPostponeRelaunchForUpdate item: SUAppcastItem,
                 untilInvokingBlock installHandler: @escaping () -> Void) -> Bool {
        postponeIfNeeded(installHandler)
    }

    func postponeIfNeeded(_ installHandler: @escaping () -> Void) -> Bool {
        guard hasApprovals() else { return false }
        pendingInstall = installHandler
        return true
    }

    func resumeIfSafe() {
        guard let install = pendingInstall, !hasApprovals() else { return }
        pendingInstall = nil
        install()
    }
}
