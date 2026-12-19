import AppKit
import QuartzCore
import KiciCore

/// Owns the pet: metrics (1 Hz), window polling (2 Hz), the brain and the sprite/particle rendering
/// driven by the view's display link (which macOS pauses when the panel isn't on screen).
final class PetController: ObservableObject {
    // published for the menu bar popover (updated at 1-2 Hz, never per frame)
    @Published private(set) var metrics: PetMetrics
    @Published private(set) var diagnostics = Diagnostics()

    struct Diagnostics {
        var anim = "", activeWindow = "none", frameRate = "", lastPoll = ""
    }

    private let rules = PetRules()
    /// Debug-probe runs keep their own save so test feeding never touches the real pet.
    private let store = ProcessInfo.processInfo.environment["KICI_DEBUG_DIR"] != nil
        ? MetricsStore(defaults: UserDefaults(suiteName: "com.scottstanley.kici.debug")!) : MetricsStore()
    private var petting = PettingTracker()
    private let brain: PetBrain
    private let library: SpriteLibrary
    private let panel: OverlayPanel
    private let view: PetView
    private let particles: ParticleEmitter
    private let tracker = WindowTracker()
    private let poop: PoopPanel?
    private let toyPanel: PoopPanel?
    private var awaySince: Date?

    private var world: WorldSnapshot
    private var displayLink: CADisplayLink?
    private var lastTick: CFTimeInterval = 0
    private var shown = CGPoint.zero              // damped on-screen anchor position
    private var sheet: SpriteSheet?
    private var sheetKey = ""
    private var animName = ""
    private var animTime: Double = 0
    private var frame = -1
    private var facingRight = true
    private var lastOut: BrainOutput?
    private var particleClock: [String: Double] = [:]
    private var metricsTimer: Timer?
    private var pollTimer: Timer?
    private var lastMetricsTick = Date()
    private var dirty = false
    private var lastSave = Date()
    private var idleRate = false
    private var lastPosition: CGPoint?
    private var fastTrackUntil: CFTimeInterval = 0
    private var debugCursor: CGPoint?
    private var animFXDone = false
    private var debugHold: CGPoint?
    private let probe = DebugProbe()
    private var pollCount = 0

    private let panelSize: CGSize
    private let baseAnchor: CGPoint
    private var panelAnchor: CGPoint
    private let spritePt: CGFloat

    init(library: SpriteLibrary) {
        self.library = library
        spritePt = library.pointSize
        panelSize = CGSize(width: spritePt * 1.9, height: spritePt * 1.9)
        baseAnchor = CGPoint(x: panelSize.width / 2, y: spritePt * 0.55)
        panelAnchor = baseAnchor

        var m = store.load() ?? PetMetrics()
        rules.rollover(&m, now: Date())
        metrics = m

        let screen = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        world = WorldSnapshot(screen: screen, active: nil)
        let start = CGPoint(x: screen.midX, y: screen.minY)
        brain = PetBrain(position: start, state: m.petState, napUntil: m.napUntil)
        shown = start

        panel = OverlayPanel(size: panelSize)
        view = PetView(size: panelSize, anchor: panelAnchor, spriteSize: spritePt)
        panel.contentView = view
        particles = ParticleEmitter(art: ParticleArt(palette: library.palette), host: view.fxLayer)
        poop = PoopPanel(library: library)
        toyPanel = PoopPanel(library: library, prop: "toy")
        if let d = library.manifest.anims["dangle_normal"]?.dropPt { brain.tuning.scruffDrop = CGFloat(d) }

        view.onMouseDown = { [weak self] in self?.squash() }
        view.onClick = { [weak self] in self?.petTapped() }
        view.onDrag = { [weak self] p in self?.brain.hold(at: p, now: Date()) }
        view.onDragEnd = { [weak self] v in self?.brain.release(velocity: v, now: Date()) }
        toyPanel?.onClear = { [weak self] in self?.brain.acceptGift(now: Date()) }
        poop?.onClear = { [weak self] in self?.scoop() }
    }

    func start() {
        world = tracker.poll(near: shown)
        render(dt: 0)
        panel.orderFrontRegardless()
        if metrics.pendingPoop { dropPoop() }

        let link = view.displayLink(target: self, selector: #selector(step(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link

        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.poll() }
        pollTimer?.tolerance = 0.05
        metricsTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in self?.metricsTick() }
        metricsTimer?.tolerance = 0.2
        NotificationCenter.default.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { [weak self] _ in
            self?.metricsTick()
        }
    }

    func shutdown() {
        syncStateIntoMetrics()
        store.save(metrics)
    }

    // MARK: - menu actions

    func canFeed(_ meal: Meal) -> Bool { rules.canFeed(metrics, meal) }

    func feed(_ meal: Meal) {
        var m = metrics
        let r = rules.feed(&m, meal, now: Date())
        guard case .fed(let events) = r else { return }
        metrics = m
        brain.wake(now: Date())
        brain.play("eat", for: 3.0, now: Date())
        for i in 0..<3 {
            particles.emit(.sparkle, at: headPoint(dy: -10).applying(.init(translationX: CGFloat(i * 14 - 14), y: 0)),
                           rise: 26, duration: 0.9)
        }
        handle(events)
        save()
    }

    func scoop() {
        guard metrics.pendingPoop else { return }
        rules.clearPoop(&metrics)
        poop?.hide()
        save()
    }

    // MARK: - input

    private func petTapped() {
        let now = Date()
        var m = metrics
        let reaction = petting.pet(at: now, metrics: &m)
        if reaction == .loved && brain.rubBonusActive(now: now) {       // petting right after a cheek rub
            m.affection = min(1, m.affection + PettingTracker.loveGain)
            particles.emit(.heart, at: headPoint(dx: -14), rise: 50, drift: -12, duration: 1.2)
        }
        metrics = m
        brain.wake(now: now)
        switch reaction {
        case .loved:
            brain.play("happy", for: 1.0, now: now)
            particles.emit(.heart, at: headPoint(), rise: 40, drift: -8, duration: 1.1)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                self.particles.emit(.heart, at: self.headPoint(dx: 14), rise: 46, drift: 10, duration: 1.1)
            }
        case .irritated:
            brain.play("hiss", for: 1.4, now: now)
            shake()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                self.particles.emit(.vein, at: self.headPoint(dx: 16, dy: 18), rise: 6, duration: 1.4,
                                    startScale: 0.3, endScale: 1.1, hold: true)
                for i in 0..<3 {
                    self.particles.emit(.smoke, at: self.headPoint(dx: CGFloat(i * 18 - 18), dy: 4), rise: 34,
                                        drift: CGFloat(i * 10 - 10), duration: 1.0)
                }
            }
        case .neutral, .stillIrritated:
            break
        }
        dirty = true
    }

    // MARK: - timers

    private func poll() {
        world = tracker.poll(near: shown)
        checkAway()
        if probe != nil { debugProbe() }
        var d = diagnostics
        if let a = world.active {
            let f = a.frame
            d.activeWindow = "\(a.owner) \(Int(f.minX)),\(Int(f.minY)) \(Int(f.width))×\(Int(f.height))"
        } else { d.activeWindow = "none" }
        d.lastPoll = DateFormatter.localizedString(from: tracker.lastPoll, dateStyle: .none, timeStyle: .medium)
        d.anim = "\(animName) (\(lastOut?.variant ?? "")) · \(lastOut?.state.rawValue ?? "")"
        d.frameRate = idleRate ? "24 Hz (idle)" : "60 Hz"
        diagnostics = d
    }

    private func metricsTick() {
        let now = Date()
        var m = metrics
        let events = rules.advance(&m, by: now.timeIntervalSince(lastMetricsTick), now: now)
        lastMetricsTick = now
        metrics = m
        handle(events)
        if dirty || now.timeIntervalSince(lastSave) > 10 { save() }
    }

    private func handle(_ events: [MetricsEvent]) {
        for e in events {
            switch e {
            case .poopAppeared: dropPoop()
            case .becameSick, .becameOverweight:
                for i in 0..<2 { particles.emit(.sweat, at: headPoint(dx: CGFloat(18 + i * 8)), rise: -20, duration: 0.9) }
            case .recovered: particles.emit(.sparkle, at: headPoint(), rise: 30)
            default: break
            }
        }
    }

    private func save() {
        syncStateIntoMetrics()
        store.save(metrics)
        dirty = false
        lastSave = Date()
    }

    private func syncStateIntoMetrics() {
        guard metrics.petState != brain.state || metrics.napUntil != brain.napUntil else { return }
        metrics.petState = brain.state
        metrics.napUntil = brain.napUntil
    }

    private func dropPoop() {
        guard let poop, !poop.isShown else { return }
        let dir: CGFloat = facingRight ? -1 : 1
        let x = min(max(shown.x + dir * 70, world.screen.minX + 30), world.screen.maxX - 30)
        poop.show(at: CGPoint(x: x, y: world.screen.minY))
    }

    // MARK: - debug probe (KICI_DEBUG_DIR only)

    private func debugProbe() {
        guard let probe else { return }
        pollCount += 1
        for c in probe.takeCommands() {
            let parts = c.split(separator: " ")
            switch parts.first {
            case "feed": feed(parts.count > 1 && parts[1] == "half" ? .half : .full)
            case "pet": petTapped()
            case "scoop": scoop()
            case "snap": probe.snapshot(view.layer!)
            case "poopnow": metrics.poopDueAt = Date()
            case "bored": brain.forceBored(now: Date())
            case "gift": brain.forceGift(now: Date())
            case "affection": if parts.count > 1, let a = Double(parts[1]) { metrics.affection = a }
            case "welcome": brain.welcomeBack(hungry: parts.count > 1 && parts[1] == "hungry", now: Date())
            case "hold":
                if parts.count == 3, let x = Double(parts[1]), let y = Double(parts[2]) { debugHold = CGPoint(x: x, y: y) }
            case "release":
                let vx = parts.count > 1 ? Double(parts[1]) ?? 0 : 0, vy = parts.count > 2 ? Double(parts[2]) ?? 0 : 0
                debugHold = nil
                brain.release(velocity: CGVector(dx: vx, dy: vy), now: Date())
            case "cursor":
                if parts.count == 3, let x = Double(parts[1]), let y = Double(parts[2]) { debugCursor = CGPoint(x: x, y: y) }
                else { debugCursor = nil }
            default: break
            }
        }
        let o = lastOut
        var f: [String: Any] = [
            "t": Date().timeIntervalSince1970, "state": o?.state.rawValue ?? "", "anim": animName,
            "variant": o?.variant ?? "", "pos": [o?.position.x ?? 0, o?.position.y ?? 0], "shown": [shown.x, shown.y],
            "screen": [world.screen.minX, world.screen.minY, world.screen.width, world.screen.height],
            "hunger": metrics.hunger, "affection": metrics.affection, "weight": metrics.weightStatus.rawValue,
            "meals": metrics.dailyMealsFed, "poop": metrics.pendingPoop, "poopShown": poop?.isShown ?? false,
            "ignoresMouse": panel.ignoresMouseEvents, "rate": idleRate ? 24 : 60,
            "riding": o?.riding ?? false, "hunting": o?.hunting ?? false, "perch": o?.perchWindowID ?? 0,
        ]
        if let a = world.active {
            f["active"] = [a.owner, a.frame.minX, a.frame.minY, a.frame.width, a.frame.height]
        }
        probe.log(f)
        if pollCount % 4 == 0 { probe.snapshot(view.layer!) }
    }

    // MARK: - per frame

    @objc private func step(_ link: CADisplayLink) {
        let t = link.timestamp
        let dt = lastTick == 0 ? 1.0 / 60 : min(t - lastTick, 0.1)
        lastTick = t
        render(dt: dt)
    }

    private func render(dt: Double) {
        let now = Date()
        world.cursor = debugCursor ?? NSEvent.mouseLocation
        // While the mouse button is down (or a drag just ended) follow her perch window every frame,
        // so a dragged window carries her without the 2 Hz poll's lag.
        let t = CACurrentMediaTime()
        world.perchTracked = false
        if let id = lastOut?.perchWindowID {
            if NSEvent.pressedMouseButtons & 1 != 0 { fastTrackUntil = t + 0.6 }
            if t < fastTrackUntil, let f = tracker.frame(of: id) { world.update(id: id, frame: f); world.perchTracked = true }
        }
        if let h = debugHold { brain.hold(at: h, now: now) }
        let out = brain.update(dt: dt, now: now, world: world, metrics: metrics)
        if out.state != lastOut?.state { dirty = true }
        handle(out.events)
        if let tp = out.toy { toyPanel?.move(to: tp) } else if toyPanel?.isShown == true { toyPanel?.hide() }
        lastOut = out

        // Continuous motion (running, arcs, climbing, riding a dragged window) is applied directly;
        // the 0.1-damped lerp only smooths discontinuities (anchor swaps, landings, re-targets).
        if let p = lastPosition {
            let dx = out.position.x - p.x, dy = out.position.y - p.y
            if out.riding || hypot(dx, dy) < 25 { shown.x += dx; shown.y += dy }
        }
        lastPosition = out.position
        let a = 1 - pow(0.9, dt * 60)
        shown.x += (out.position.x - shown.x) * a
        shown.y += (out.position.y - shown.y) * a
        if abs(out.position.x - shown.x) > 600 || abs(out.position.y - shown.y) > 600 { shown = out.position }

        // sprite strip + frame at a fixed 24 fps
        let key = "\(out.anim)_\(out.variant)"
        if key != sheetKey {
            if out.anim != animName { animTime = 0; animFXDone = false }
            animName = out.anim
            sheetKey = key
            sheet = library.sheet(out.anim, variant: out.variant)
            frame = -1
            // dangling hangs far below its anchor (the scruff): give it room in the panel
            panelAnchor = out.anim == "dangle" ? CGPoint(x: baseAnchor.x, y: panelSize.height - spritePt * 0.35) : baseAnchor
            CATransaction.begin(); CATransaction.setDisableActions(true)
            view.anchorLayer.position = panelAnchor
            CATransaction.commit()
        }
        animTime += dt
        guard let sheet else { return }
        let f = sheet.loop ? Int(animTime * library.manifest.fps) % sheet.frames
                           : min(Int(animTime * library.manifest.fps), sheet.frames - 1)
        if f != frame || facingRight != out.facingRight {
            frame = f
            facingRight = out.facingRight
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            view.spriteLayer.contents = sheet.image
            view.spriteLayer.contentsRect = sheet.contentsRect(f)
            view.spriteLayer.anchorPoint = sheet.anchor
            view.spriteLayer.transform = CATransform3DMakeScale(facingRight ? 1 : -1, 1, 1)
            CATransaction.commit()
        }

        panel.setFrameOrigin(CGPoint(x: (shown.x - panelAnchor.x).rounded(), y: (shown.y - panelAnchor.y).rounded()))
        updateHitTest(sheet)
        ambientParticles(out, dt: dt)

        // drop to 24 Hz when nothing is travelling (sprite rate is 24 fps anyway)
        let settled = !out.moving && !out.hunting && t >= fastTrackUntil
            && abs(out.position.x - shown.x) < 0.5 && abs(out.position.y - shown.y) < 0.5
        if settled != idleRate, let link = displayLink {
            idleRate = settled
            link.preferredFrameRateRange = settled ? CAFrameRateRange(minimum: 20, maximum: 30, preferred: 24)
                                                   : CAFrameRateRange(minimum: 30, maximum: 120, preferred: 60)
        }
    }

    /// Clicks go to the pet only over opaque pixels; everywhere else the panel ignores the mouse so
    /// the desktop/app underneath receives it.
    private func updateHitTest(_ sheet: SpriteSheet) {
        let m = NSEvent.mouseLocation
        let px = m.x - shown.x, py = m.y - shown.y          // relative to the anchor, in points
        var u = Double(px / spritePt) * (facingRight ? 1 : -1) + sheet.anchor.x
        let v = Double(py / spritePt) + sheet.anchor.y
        if !(0..<1).contains(u) { u = -1 }
        let hit = view.isDragging || (u >= 0 && sheet.alpha(frame: max(frame, 0), u: u, v: v) > 40)
        if panel.ignoresMouseEvents == hit { panel.ignoresMouseEvents = !hit }
    }

    private func every(_ key: String, _ seconds: Double, _ dt: Double) -> Bool {
        let t = (particleClock[key] ?? 0) + dt
        if t >= seconds { particleClock[key] = 0; return true }
        particleClock[key] = t
        return false
    }

    private func ambientParticles(_ out: BrainOutput, dt: Double) {
        // one-off beats inside an animation
        if !animFXDone {
            switch out.anim {
            case "sneeze" where animTime >= 0.55:
                particles.emit(.smoke, at: headPoint(dx: 26, dy: -26), rise: 6, drift: 18, duration: 0.6,
                               startScale: 0.3, endScale: 0.7)
                animFXDone = true
            case "slowblink" where animTime >= 1.0:
                particles.emit(.heart, at: headPoint(dy: 6), rise: 26, duration: 1.2, startScale: 0.4, endScale: 0.8)
                animFXDone = true
            default: break
            }
        }
        switch out.anim {
        case "nap":
            if every("z", 1.6, dt) { particles.emit(.zzz, at: headPoint(dx: 20, dy: -30), rise: 36, drift: 14, duration: 2.0) }
        case "sad":
            if every("sad", 2.6, dt) {
                particles.emit(.scribble, at: headPoint(dy: 16), rise: 8, duration: 2.4, startScale: 0.8, hold: true)
            }
        case "sick", "vomit":
            if every("sick", 1.3, dt) { particles.emit(.sweat, at: headPoint(dx: 22, dy: -6), rise: -18, duration: 0.9) }
        case "run" where out.variant == "overweight":
            if every("pant", 0.6, dt) { particles.emit(.sweat, at: headPoint(dx: -6, dy: -4), rise: 14, drift: -10, duration: 0.7) }
        default: break
        }
    }

    /// Approximate point above the head, in panel coordinates.
    private func headPoint(dx: CGFloat = 0, dy: CGFloat = 0) -> CGPoint {
        let dir: CGFloat = facingRight ? 1 : -1
        var p = CGPoint(x: panelAnchor.x + dir * spritePt * 0.12, y: panelAnchor.y + spritePt * 0.66)
        switch animName {
        case "rest", "nap", "sick", "wiggle", "crouch", "stalk", "sploot", "roll", "stretch": p.y -= spritePt * 0.22
        case "climb": p = CGPoint(x: panelAnchor.x - dir * spritePt * 0.2, y: panelAnchor.y + spritePt * 0.45)
        case "dangle": p = CGPoint(x: panelAnchor.x + dir * spritePt * 0.12, y: panelAnchor.y + spritePt * 0.12)
        case "mope": p.y -= spritePt * 0.15
        case "scramble": p = CGPoint(x: panelAnchor.x - dir * spritePt * 0.3, y: panelAnchor.y + spritePt * 0.2)
        default: break
        }
        return CGPoint(x: p.x + dir * dx, y: p.y + dy)
    }

    // MARK: - brain events

    private func handle(_ events: [BrainEvent]) {
        for e in events {
            switch e {
            case .dropped(let h):
                if h > brain.tuning.highDrop {
                    metrics.affection = max(0, metrics.affection - 0.05)
                    particles.emit(.smoke, at: headPoint(dx: 10), rise: 24, duration: 0.9)
                } else if h < brain.tuning.gentleDrop {
                    metrics.affection = min(1, metrics.affection + 0.03)
                    particles.emit(.heart, at: headPoint(), rise: 34, duration: 1.0, startScale: 0.4, endScale: 0.8)
                }
                dirty = true
            case .flung(let speed):
                for i in 0..<3 { particles.emit(.sweat, at: headPoint(dx: CGFloat(i * 12 - 12), dy: 6), rise: 16,
                                                drift: CGFloat(i * 10 - 10), duration: 0.8) }
                if speed > 2500 { metrics.affection = max(0, metrics.affection - 0.05); dirty = true }
            case .rubbed:
                particles.emit(.heart, at: headPoint(dx: 12), rise: 30, duration: 1.0, startScale: 0.4, endScale: 0.8)
            case .greeted(let hungry):
                if hungry { particles.emit(.vein, at: headPoint(dx: 14, dy: 16), rise: 4, duration: 1.4, startScale: 0.3, hold: true) }
                else { for i in 0..<2 { particles.emit(.heart, at: headPoint(dx: CGFloat(i * 16 - 8)), rise: 40, duration: 1.2) } }
            case .giftOffered:
                particles.emit(.sparkle, at: headPoint(dy: -4), rise: 20, duration: 0.9)
            case .giftAccepted:
                metrics.affection = min(1, metrics.affection + 0.1)
                for i in 0..<3 { particles.emit(.heart, at: headPoint(dx: CGFloat(i * 14 - 14)), rise: 44, duration: 1.2) }
                dirty = true
            case .giftBatted:
                break
            }
        }
    }

    /// Welcome-back: the system has had no input for 10+ minutes, then input resumes.
    private func checkAway() {
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState,
                                                          eventType: CGEventType(rawValue: ~0)!)
        if idle >= 600 {
            if awaySince == nil { awaySince = Date().addingTimeInterval(-idle) }
        } else if let since = awaySince, idle < 3 {
            awaySince = nil
            let away = Date().timeIntervalSince(since)
            brain.welcomeBack(hungry: metrics.hunger < 0.3 && away > 2 * 3600, now: Date())
        }
    }

    // MARK: - feedback motion

    /// 120 ms squash-and-stretch: 1.1x / 0.9y back to 1.0 with ease-out, pivoting on the paws.
    func squash() {
        let anim = CABasicAnimation(keyPath: "transform")
        anim.fromValue = NSValue(caTransform3D: CATransform3DMakeScale(1.1, 0.9, 1))
        anim.toValue = NSValue(caTransform3D: CATransform3DIdentity)
        anim.duration = 0.12
        anim.timingFunction = CAMediaTimingFunction(name: .easeOut)
        view.anchorLayer.add(anim, forKey: "squash")
    }

    /// Three rapid 4 px horizontal shakes across 180 ms.
    private func shake() {
        let anim = CAKeyframeAnimation(keyPath: "position.x")
        anim.values = [0, 4, -4, 4, -4, 4, -4, 0]
        anim.isAdditive = true
        anim.duration = 0.18
        view.anchorLayer.add(anim, forKey: "shake")
    }
}
