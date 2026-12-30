import Foundation

public enum AlertEvent: String, CaseIterable {
    case done, waiting, failed, stopped, approval

    public init?(_ phase: Phase) {
        switch phase {
        case .done: self = .done
        case .waiting: self = .waiting
        case .failed: self = .failed
        case .stopped: self = .stopped
        case .running, .idle: return nil
        }
    }
}

public enum PilotTone: String, CaseIterable {
    case pixelDone = "PixelDone", glowDone = "GlowDone"
    case pixelWaiting = "PixelWaiting", glowWaiting = "GlowWaiting"
    case pixelFailed = "PixelFailed", glowFailed = "GlowFailed"
    case pixelStopped = "PixelStopped", glowStopped = "GlowStopped"
    case pixelApproval = "PixelApproval", glowApproval = "GlowApproval"
    case wood = "Wood", drop = "Drop", rise = "Rise", porcelain = "Porcelain", pulse = "Pulse", bell = "Bell"

    public var id: String { "pilot:" + rawValue }
}

public struct EventSounds: Codable, Equatable {
    public static let inherited = ""
    public static let silent = "silent"
    // String keys keep unknown overrides from invalidating the entire preferences file.
    private var overrides = [String: String]()

    public init() {}

    public subscript(_ event: AlertEvent) -> String {
        get { overrides[event.rawValue] ?? Self.inherited }
        set { overrides[event.rawValue] = newValue == Self.inherited ? nil : newValue }
    }

    private init(done: PilotTone, waiting: PilotTone, failed: PilotTone, stopped: PilotTone, approval: PilotTone) {
        self[.done] = done.id
        self[.waiting] = waiting.id
        self[.failed] = failed.id
        self[.stopped] = stopped.id
        self[.approval] = approval.id
    }

    public static let pixel = Self(done: .pixelDone, waiting: .pixelWaiting, failed: .pixelFailed,
                                   stopped: .pixelStopped, approval: .pixelApproval)
    public static let glow = Self(done: .glowDone, waiting: .glowWaiting, failed: .glowFailed,
                                  stopped: .glowStopped, approval: .glowApproval)
    public static let distinct = Self(done: .rise, waiting: .porcelain, failed: .pulse, stopped: .wood, approval: .bell)

    public func tone(for event: AlertEvent, default fallback: String) -> String? {
        switch self[event] {
        case Self.inherited: return fallback
        case Self.silent: return nil
        case let tone: return tone
        }
    }

    // Coalesce a scan into one sound without losing any of the individual notices.
    public func tone(for changes: [Session], default fallback: String) -> String? {
        let events = Set(changes.compactMap { AlertEvent($0.phase) })
        for event in [AlertEvent.waiting, .failed, .stopped, .done] where events.contains(event) {
            if let name = tone(for: event, default: fallback) { return name }
        }
        return nil
    }
}
