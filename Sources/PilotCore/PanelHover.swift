import CoreGraphics
import Foundation

public struct PanelHover {
    private var entered: TimeInterval?
    private var closeAfter: TimeInterval?
    private var suppressed = false

    public init() {}

    public static func contains(_ point: CGPoint, frame: CGRect, gap: CGFloat, expanded: Bool) -> Bool {
        guard !frame.isEmpty else { return false }
        // Include the exact top screen edge. Just below the camera, allow the
        // pointer to reach the notch without entering the obscured pixels.
        let underCamera = gap > 0 && abs(point.x - frame.midX) <= gap / 2
        let inset: CGFloat = expanded ? -4 : 8
        let bottom = frame.minY - (!expanded && underCamera ? 6 : 0)
        return point.x >= frame.minX + inset && point.x <= frame.maxX - inset
            && point.y >= bottom && point.y <= frame.maxY
    }

    public mutating func openedManually(now: TimeInterval) {
        // A menu or keyboard shortcut can open the panel far from the pointer.
        closeAfter = now + 3
    }

    public mutating func dismissed(suppressHover: Bool = true) {
        entered = nil
        closeAfter = nil
        suppressed = suppressHover
    }

    public enum Action { case expand, collapse }

    public mutating func update(inside: Bool, expanded: Bool, delay: TimeInterval?,
                                keepOpen: Bool, now: TimeInterval) -> Action? {
        if inside {
            closeAfter = nil
            guard !expanded, !suppressed, let delay else { entered = nil; return nil }
            let start = entered ?? now
            entered = start
            return now >= start + delay ? .expand : nil
        }
        suppressed = false
        entered = nil
        guard expanded, !keepOpen else { closeAfter = nil; return nil }
        let deadline = closeAfter ?? (now + 0.45)
        closeAfter = deadline
        return now >= deadline ? .collapse : nil
    }
}
