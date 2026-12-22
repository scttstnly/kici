import AppKit
import IOKit.ps
import KiciCore

/// What kici can tell about what you're doing at the Mac, without any extra permissions: scrolling and
/// dragging (global mouse monitors: these need no Accessibility, unlike keys), apps opening, the battery,
/// and where the Dock is. PetController reads it every frame.
final class InputWatcher {
    private(set) var scrollPoint: CGPoint?
    private(set) var scrollSpeed: CGFloat = 0
    private(set) var drag: CGPoint?
    private(set) var battery: Double?
    private(set) var onPower = true

    var onDragEnd: ((CGPoint) -> Void)?
    var onLaunch: (() -> Void)?
    var onPluggedIn: (() -> Void)?

    /// Debug probe overrides.
    var fakeScroll: (point: CGPoint, speed: CGFloat, until: Date)?
    var fakeBattery: (level: Double, onPower: Bool)?

    private var monitors: [Any] = []
    private var lastScrollAt: TimeInterval = 0
    private var lastScrollTimestamp: TimeInterval = 0
    private var downAt: CGPoint?
    private var batteryClock: TimeInterval = 99

    init() {
        let add: (NSEvent.EventTypeMask, @escaping (NSEvent) -> Void) -> Void = { [weak self] mask, f in
            if let m = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: f) { self?.monitors.append(m) }
        }
        add(.scrollWheel) { [weak self] e in self?.scrolled(e) }
        add(.leftMouseDown) { [weak self] _ in self?.downAt = NSEvent.mouseLocation; self?.drag = nil }
        add(.leftMouseDragged) { [weak self] _ in
            guard let self, let d = self.downAt else { return }
            let p = NSEvent.mouseLocation
            if self.drag != nil || hypot(p.x - d.x, p.y - d.y) > 12 { self.drag = p }
        }
        add(.leftMouseUp) { [weak self] _ in
            guard let self else { return }
            if self.drag != nil { self.onDragEnd?(NSEvent.mouseLocation) }
            self.drag = nil; self.downAt = nil
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didLaunchApplicationNotification,
                                                          object: nil, queue: .main) { [weak self] _ in self?.onLaunch?() }
    }

    deinit { for m in monitors { NSEvent.removeMonitor(m) } }

    private func scrolled(_ e: NSEvent) {
        let d = e.hasPreciseScrollingDeltas ? e.scrollingDeltaY : e.scrollingDeltaY * 12
        guard d != 0 else { return }
        let dt = max(1.0 / 120, min(0.25, e.timestamp - lastScrollTimestamp))
        lastScrollTimestamp = e.timestamp
        let instant = abs(d) / CGFloat(dt)
        scrollSpeed = scrollSpeed * 0.6 + instant * 0.4
        scrollPoint = NSEvent.mouseLocation
        lastScrollAt = ProcessInfo.processInfo.systemUptime
    }

    /// Once a frame: let the scroll go quiet, and look at the battery now and then.
    func tick(dt: Double) {
        if ProcessInfo.processInfo.systemUptime - lastScrollAt > 0.35 { scrollPoint = nil; scrollSpeed = 0 }
        if let f = fakeScroll {
            if Date() < f.until { scrollPoint = f.point; scrollSpeed = f.speed } else { fakeScroll = nil }
        }
        batteryClock += dt
        if batteryClock >= 15 || fakeBattery != nil {
            batteryClock = 0
            let was = onPower
            readBattery()
            if !was && onPower { onPluggedIn?() }
        }
    }

    private func readBattery() {
        if let f = fakeBattery { battery = f.level; onPower = f.onPower; return }
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { battery = nil; onPower = true; return }
        for ps in list {
            guard let d = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any],
                  (d[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType,
                  let cur = d[kIOPSCurrentCapacityKey] as? Int, let mx = d[kIOPSMaxCapacityKey] as? Int, mx > 0 else { continue }
            battery = Double(cur) / Double(mx)
            onPower = (d[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            return
        }
        battery = nil; onPower = true                      // no battery (a desktop Mac)
    }

    /// Where the Dock is, from its own settings.
    static var dockSide: DockSide {
        let d = UserDefaults(suiteName: "com.apple.dock")
        switch d?.string(forKey: "orientation") {
        case "left": return .left
        case "right": return .right
        default: return .bottom
        }
    }
}
