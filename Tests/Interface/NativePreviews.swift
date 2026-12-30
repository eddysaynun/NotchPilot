import AppKit
@testable import NotchPilot

// Compiled only into InterfaceChecks. Composite a synthetic window in isolation.
// Never activate the app or ask the window server for another app's contents.
private final class PreviewApplication: NSApplication {
    override var isActive: Bool { true }
}

private final class PreviewWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
    override func constrainFrameRect(_ frame: NSRect, to screen: NSScreen?) -> NSRect { frame }
}

@MainActor
func renderPreviews(in folder: URL) throws {
    guard CGPreflightScreenCaptureAccess() else {
        print("Native previews need Screen Recording access for the terminal. The app's --preview uses offscreen rendering.")
        exit(1)
    }
    let app = PreviewApplication.shared
    app.setActivationPolicy(.prohibited)
    guard let screen = NSScreen.screens.min(by: { $0.frame.minY < $1.frame.minY }) else { exit(1) }
    try preview(folder) { controller, size, dark, manager, output in
        // WindowServer requires an intersection with a display, even for a single-window image.
        let origin = NSPoint(x: screen.frame.minX - size.width + 2, y: screen.frame.minY - size.height + 2)
        let frame = NSRect(origin: origin, size: size)
        let mask: NSWindow.StyleMask = manager ?
            [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView] : .borderless
        let window = PreviewWindow(contentRect: frame, styleMask: mask, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.orderOut(nil); window.close() }
        window.ignoresMouseEvents = true
        window.collectionBehavior = [.transient, .ignoresCycle]
        window.animationBehavior = .none
        if manager { window.toolbarStyle = .unified }
        else { window.isOpaque = false; window.backgroundColor = .clear }
        window.appearance = NSAppearance(named: (dark ?? true) ? .darkAqua : .aqua)
        window.contentViewController = controller
        window.setFrame(frame, display: true)
        window.orderBack(nil)
        if manager {
            window.makeKey()
            window.makeMain()
            window.becomeKey()
            window.becomeMain()
        }
        window.setFrameOrigin(origin)
        RunLoop.main.run(until: Date().addingTimeInterval(0.26))
        window.displayIfNeeded()
        guard window.windowNumber > 0, window.frame.size == size else {
            print("Unexpected preview layout", output.lastPathComponent, window.frame, size)
            exit(1)
        }
        let capture = Process()
        capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        capture.arguments = ["-x", "-o", "-l", String(window.windowNumber), output.path]
        try capture.run()
        capture.waitUntilExit()
        guard capture.terminationStatus == 0 else { exit(1) }
        print("Rendered", output.lastPathComponent)
    }
}
