import AppKit
import CoreGraphics
import KiciCore

/// Finds the frontmost external app's frontmost window via CGWindowList. Bounds need no permission
/// (only window titles would need Screen Recording), so there is no Accessibility prompt.
final class WindowTracker {
    private let myPID = ProcessInfo.processInfo.processIdentifier
    private var lastActive: TrackedWindow?
    private(set) var lastPoll = Date.distantPast

    func poll(near point: CGPoint) -> WorldSnapshot {
        lastPoll = Date()
        let primaryHeight = NSScreen.screens.first?.frame.maxY ?? 0
        let info = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                    as? [[String: Any]]) ?? []
        let front = NSWorkspace.shared.frontmostApplication
        let frontPID = front?.processIdentifier

        var windows: [TrackedWindow] = []
        var active: TrackedWindow?
        var banner: CGRect?
        for w in info {
            // Notification banners can't be seen here: on macOS 27 Notification Center draws them inside a
            // permanent full-screen overlay window, so banner bounds need Accessibility or Screen Recording.
            // (banner stays nil; the brain's swat behaviour is driven only by the debug probe for now.)
            guard (w[kCGWindowLayer as String] as? Int) == 0,
                  let pid = w[kCGWindowOwnerPID as String] as? Int32, pid != myPID,
                  (w[kCGWindowAlpha as String] as? Double ?? 1) > 0.01,
                  let num = w[kCGWindowNumber as String] as? Int,
                  let b = w[kCGWindowBounds as String] as? NSDictionary,
                  let cg = CGRect(dictionaryRepresentation: b),
                  cg.width >= 100, cg.height >= 60 else { continue }
            let r = CGRect(x: cg.minX, y: primaryHeight - cg.maxY, width: cg.width, height: cg.height)
            let tw = TrackedWindow(id: num, frame: r, owner: w[kCGWindowOwnerName as String] as? String ?? "")
            windows.append(tw)                              // list is front-to-back
            if active == nil, pid == frontPID { active = tw }
        }
        let frames = Dictionary(windows.map { ($0.id, $0.frame) }, uniquingKeysWith: { a, _ in a })
        // While our own popover is frontmost, keep the previous target.
        if frontPID == myPID { active = lastActive.flatMap { frames[$0.id] != nil ? $0 : nil } }
        if let a = active, let f = frames[a.id] { active?.frame = f }
        lastActive = active

        let anchor = active.map { CGPoint(x: $0.frame.midX, y: $0.frame.midY) } ?? point
        let screen = NSScreen.screens.first { $0.frame.contains(anchor) }
            ?? NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main
        var snap = WorldSnapshot(screen: screen?.visibleFrame ?? .zero, active: active, windows: windows,
                                 cursor: NSEvent.mouseLocation)
        snap.banner = banner
        return snap
    }

    /// Current frame of one window (cheap; used every frame while her perch is being dragged).
    func frame(of id: Int) -> CGRect? {
        guard let info = CGWindowListCopyWindowInfo([.optionIncludingWindow], CGWindowID(id)) as? [[String: Any]],
              let b = info.first?[kCGWindowBounds as String] as? NSDictionary,
              let cg = CGRect(dictionaryRepresentation: b) else { return nil }
        let primaryHeight = NSScreen.screens.first?.frame.maxY ?? 0
        return CGRect(x: cg.minX, y: primaryHeight - cg.maxY, width: cg.width, height: cg.height)
    }
}
