import AppKit
import IOKit.ps
import CoreAudio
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

    // rev 19
    var onAppSwitchFlurry: (() -> Void)?
    var onWake: (() -> Void)?
    var onDockClick: ((CGPoint) -> Void)?
    private(set) var micInUse = false
    private(set) var audioPlaying = false
    private(set) var volume: Float = 0
    private var switches: [TimeInterval] = []
    private var audioClock: TimeInterval = 99
    var fakeMic: Bool?
    var fakeMusic: (playing: Bool, loud: Bool)?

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
        // switching apps over and over
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            let t = ProcessInfo.processInfo.systemUptime
            self.switches.append(t); self.switches.removeAll { t - $0 > 4 }
            if self.switches.count >= 6 { self.switches = []; self.onAppSwitchFlurry?() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification,
                                                          object: nil, queue: .main) { [weak self] _ in self?.onWake?() }
        // a click on the Dock (below the visible frame)
        add(.leftMouseDown) { [weak self] _ in
            let p = NSEvent.mouseLocation
            if let s = NSScreen.main, p.y < s.visibleFrame.minY - 2 { self?.onDockClick?(p) }
        }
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
        audioClock += dt
        if audioClock >= 2 {
            audioClock = 0
            micInUse = fakeMic ?? Self.deviceRunning(input: true)
            audioPlaying = fakeMusic?.playing ?? Self.deviceRunning(input: false)
            volume = fakeMusic.map { $0.loud ? 1 : 0.5 } ?? Self.outputVolume()
        }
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

    // MARK: - audio (CoreAudio: whether a device is in use, and the output volume; no permission needed)

    private static func defaultDevice(input: Bool) -> AudioObjectID? {
        var addr = AudioObjectPropertyAddress(mSelector: input ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var id = AudioObjectID(0); var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id) == noErr, id != 0 else { return nil }
        return id
    }
    /// Is anyone using the default input (a call) / output (sound playing)?
    static func deviceRunning(input: Bool) -> Bool {
        guard let id = defaultDevice(input: input) else { return false }
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
                                              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var running = UInt32(0); var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &running) == noErr else { return false }
        return running != 0
    }
    static func outputVolume() -> Float {
        guard let id = defaultDevice(input: false) else { return 0 }
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyVolumeScalar,
                                              mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        var v = Float32(0); var size = UInt32(MemoryLayout<Float32>.size)
        if AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &v) == noErr { return v }
        addr.mElement = 1                                            // some devices only have per-channel volume
        return AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &v) == noErr ? v : 0
    }

    /// The MacBook's notch, if this screen has one (screen points).
    static var notch: CGRect? {
        guard let s = NSScreen.main, s.safeAreaInsets.top > 0,
              let l = s.auxiliaryTopLeftArea, let r = s.auxiliaryTopRightArea else { return nil }
        return CGRect(x: l.maxX, y: s.frame.maxY - s.safeAreaInsets.top, width: r.minX - l.maxX, height: s.safeAreaInsets.top)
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
