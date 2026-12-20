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
    /// Menu toggles for the things that happen on their own (saved alongside the pet).
    private let settings = ProcessInfo.processInfo.environment["KICI_DEBUG_DIR"] != nil
        ? UserDefaults(suiteName: "com.scottstanley.kici.debug")! : UserDefaults.standard
    @Published var miceOn = true { didSet { settings.set(miceOn, forKey: "miceOn") } }
    @Published var birdsOn = true { didSet { settings.set(birdsOn, forKey: "birdsOn") } }
    @Published var giftsOn = true { didSet { settings.set(giftsOn, forKey: "giftsOn"); brain.giftsEnabled = giftsOn } }
    @Published var hideSeekOn = true { didSet { settings.set(hideSeekOn, forKey: "hideSeekOn") } }
    @Published var breakBuddyOn = true { didSet { settings.set(breakBuddyOn, forKey: "breakBuddyOn") } }
    @Published var vacuumOn = true { didSet { settings.set(vacuumOn, forKey: "vacuumOn") } }
    @Published var zoomiesOn = true { didSet { settings.set(zoomiesOn, forKey: "zoomiesOn"); brain.zoomiesEnabled = zoomiesOn } }
    @Published var knockOn = true { didSet { settings.set(knockOn, forKey: "knockOn"); brain.knickEnabled = knockOn } }
    @Published var visitorOn = true { didSet { settings.set(visitorOn, forKey: "visitorOn") } }
    /// The feather wand is in hand / the cardboard box is out.
    @Published private(set) var featherOn = false
    @Published private(set) var boxOn = false
    /// How well she knows the visitor cat (0...1), and her favourites so far.
    @Published private(set) var friendship: Double = 0
    @Published private(set) var favouriteToy: String?
    @Published private(set) var favouriteSpot: String?
    private let visitorCat = VisitorDirector()
    private var lastVisitor: VisitorInfo?
    private var featherToy: FeatherToy?
    private var sunbeam: SunbeamPanel?
    private var bubble: BubblePanel?
    private var boxPanel: PoopPanel?
    private var boxX: CGFloat?
    private var boxRim: CGFloat = 40
    private var knickPanels: [String: PoopPanel] = [:]
    /// Pomodoro: the timer, the big head that pops up for breaks, and the countdown left behind.
    @Published private(set) var pomo = Pomodoro()
    private var bigKici: BigKiciPanel?
    private var timerPanel: TimerPanel?
    private var headPending = false          // waiting for her to get off the screen before popping up
    private var ballPanel: PoopPanel?
    private var postPanel: PoopPanel?
    /// The scratching post is furniture: it stays where you put it, across launches.
    @Published private(set) var postOn = false
    private var postX: CGFloat?
    private var toyScores: [String: Double] = [:]
    private var spotScores: [String: Double] = [:]
    private var hourOverride: Double?
    private let launchedAt = Date()
    private let brain: PetBrain
    private let library: SpriteLibrary
    private let panel: OverlayPanel
    private let view: PetView
    private let particles: ParticleEmitter
    private let tracker = WindowTracker()
    private let poop: PoopPanel?
    private let toyPanel: PoopPanel?
    private let art: ParticleArt
    private let mice = MouseDirector()
    private let birds = BirdDirector()
    private let vacuum = VacuumDirector()
    private var lastVacuum: VacuumInfo?
    private var critterPanels: [String: CritterPanel] = [:]
    /// The laser pointer is in hand (menu toggle); the dot itself is switched by clicking.
    @Published private(set) var laserOn = false
    @Published private(set) var laserDot = false
    private var clickCatcher: ClickCatcher?
    private var toyButton: ToyButton?
    @Published private(set) var brushOn = false
    private var laserToy: CursorToy?
    private var brushToy: CursorToy?
    private var brushLastX: CGFloat = 0
    private var brushDir = 0
    private var brushStrokes = 0
    private var brushSessionStart: Date?
    private var brushLastStroke = Date.distantPast
    private var brushGain = 0.0
    private var cursorOverHer = false
    private var lastInteraction = Date()
    private var typingSince: Date?
    private var lastTypingAt: Date?
    private var breakShown = false
    private var hotKey: HotKey?
    private var debugBanner: CGRect?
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
    /// Seconds she spent engaged since the last metrics tick.
    private var engagedTime: Double = 0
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
        art = ParticleArt(palette: library.palette)
        particles = ParticleEmitter(art: art, host: view.fxLayer)
        laserToy = CursorToy.laserImage().map { CursorToy(image: $0, size: CGSize(width: 24, height: 24), hotSpot: CGPoint(x: 12, y: 12)) }
        brushToy = CursorToy.brushImage(ink: library.palette.line).map {
            CursorToy(image: $0, size: CGSize(width: 34, height: 34), hotSpot: CGPoint(x: 17, y: 2)) }
        poop = PoopPanel(library: library)
        toyPanel = PoopPanel(library: library, prop: "toy")
        if let d = library.manifest.anims["dangle_normal"]?.dropPt { brain.tuning.scruffDrop = CGFloat(d) }

        clickCatcher = ClickCatcher(onClick: { [weak self] in self?.clickLaser() },
                                    onRightClick: { [weak self] in self?.toggleLaser() })
        toyButton = ToyButton(onPutAway: { [weak self] in self?.putToyAway() })
        func flag(_ k: String) -> Bool { settings.object(forKey: k) as? Bool ?? true }
        miceOn = flag("miceOn"); birdsOn = flag("birdsOn"); giftsOn = flag("giftsOn")
        hideSeekOn = flag("hideSeekOn"); breakBuddyOn = flag("breakBuddyOn"); vacuumOn = flag("vacuumOn")
        zoomiesOn = flag("zoomiesOn"); knockOn = flag("knockOn"); visitorOn = flag("visitorOn")
        brain.giftsEnabled = giftsOn          // (didSet does not run inside init)
        brain.zoomiesEnabled = zoomiesOn; brain.knickEnabled = knockOn
        friendship = settings.double(forKey: "visitorFriendship")
        toyScores = settings.dictionary(forKey: "favToys") as? [String: Double] ?? [:]
        spotScores = settings.dictionary(forKey: "favSpots") as? [String: Double] ?? [:]
        updateFavourites()
        if settings.object(forKey: "pomoWork") != nil {
            pomo.workMinutes = settings.double(forKey: "pomoWork")
            pomo.restMinutes = settings.double(forKey: "pomoRest")
            pomo.lengthsChanged()
        }
        if settings.bool(forKey: "postOn") {
            postOn = true
            postX = settings.object(forKey: "postX") != nil ? CGFloat(settings.double(forKey: "postX")) : nil
        }
        view.onMouseDown = { [weak self] in self?.squash() }
        view.onClick = { [weak self] in self?.petTapped() }
        view.onDrag = { [weak self] p in self?.lastInteraction = Date(); self?.brain.hold(at: p, now: Date()) }
        view.onDragEnd = { [weak self] v in self?.brain.release(velocity: v, now: Date()) }
        toyPanel?.onClear = { [weak self] in self?.brain.acceptGift(now: Date()) }
        toyPanel?.onDrag = { [weak self] p in self?.lastInteraction = Date(); self?.brain.holdToy(at: p, now: Date()) }
        toyPanel?.onThrow = { [weak self] v in self?.brain.throwToy(velocity: v, now: Date()) }
        featherToy = FeatherToy(ink: library.palette.line)
        sunbeam = SunbeamPanel()
        bubble = BubblePanel(ink: library.palette.line)
        boxPanel = PoopPanel(library: library, prop: "box")
        boxPanel?.staysOnClick = true
        boxRim = CGFloat(library.manifest.props["box"]?.rimPt ?? 40)
        bigKici = BigKiciPanel(library: library, ink: library.palette.line)
        bigKici?.onClickHer = { [weak self] in self?.pomoEvents(self?.pomo.clickHer() ?? []) }
        bigKici?.onClickTimer = { [weak self] in self?.pomoEvents(self?.pomo.clickTimer() ?? []) }
        timerPanel = TimerPanel(ink: library.palette.line)
        timerPanel?.onClick = { [weak self] in self?.pomoEvents(self?.pomo.clickTimer() ?? []) }
        ballPanel = PoopPanel(library: library, prop: "ball")
        ballPanel?.onDrag = { [weak self] p in self?.lastInteraction = Date(); self?.brain.holdBall(at: p) }
        ballPanel?.onThrow = { [weak self] v in self?.brain.throwBall(velocity: v, now: Date()) }
        ballPanel?.staysOnClick = true
        postPanel = PoopPanel(library: library, prop: "post")
        postPanel?.staysOnClick = true
        postPanel?.onClear = { [weak self] in self?.lastInteraction = Date(); self?.brain.scratchPost(now: Date()) }
        postPanel?.onDrag = { [weak self] p in self?.movePost(to: p.x) }
        postPanel?.onThrow = { _ in }
        for kind in ["pen", "mug"] {
            let p = PoopPanel(library: library, prop: kind)
            p?.onClear = { [weak self] in self?.brain.saveKnick(now: Date()) }
            knickPanels[kind] = p
        }
        poop?.onClear = { [weak self] in self?.scoop() }
    }

    func start() {
        world = tracker.poll(near: shown)
        if postOn { movePost(to: postX ?? world.screen.minX + world.screen.width * 0.2) }
        render(dt: 0)
        panel.orderFrontRegardless()
        if metrics.pendingPoop { dropPoop() }

        let link = view.displayLink(target: self, selector: #selector(step(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link

        hotKey = HotKey { [weak self] in self?.callHer() }             // ⌃⌥K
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
        brain.fedNow()
        brain.play("eat", for: 3.0, now: Date())
        for i in 0..<3 {
            particles.emit(.sparkle, at: headPoint(dy: -10).applying(.init(translationX: CGFloat(i * 14 - 14), y: 0)),
                           rise: 26, duration: 0.9)
        }
        handle(events)
        save()
    }

    var treatsLeft: Int { rules.treatsLeft(metrics) }

    /// A treat: she sits up and begs, then eats. Up to 3 a day; after that each counts as half a meal.
    func giveTreat() {
        lastInteraction = Date()
        var m = metrics
        let r = rules.treat(&m, now: Date())
        if r == .refusedSick { return }
        metrics = m
        brain.wake(now: Date())
        brain.playSequence([("beg", 1.3), ("eat", 1.2)], now: Date())
        particles.emit(.sparkle, at: headPoint(dy: 6), rise: 24, duration: 0.9)
        if case .countedAsMeal(let ev) = r { handle(ev) }
        save()
    }

    /// "kici!" (menu or ⌃⌥K): she comes to where the cursor is. Low engagement: she may just look.
    func callHer() {
        lastInteraction = Date()
        let ignore = metrics.engagement < 0.3 && Double.random(in: 0...1) < 0.5
        brain.call(to: NSEvent.mouseLocation, ignore: ignore, eager: metrics.engagement >= 0.7, now: Date())
    }

    func toggleLaser() {
        lastInteraction = Date()
        laserOn.toggle()
        laserDot = false
        laserToy?.hide()
        if laserOn { brushOn = false; brushToy?.hide(); featherOff(); clickCatcher?.show() } else { clickCatcher?.hide() }
        refreshToyButton()
    }

    /// The feather wand: a feather on a string under the cursor. (Normal clicking still works.)
    func toggleFeather() {
        lastInteraction = Date()
        if featherOn { featherOff(); refreshToyButton(); return }
        if laserOn { toggleLaser() }
        if brushOn { toggleBrush() }
        featherOn = true
        featherToy?.show()
        refreshToyButton()
    }

    private func featherOff() {
        featherOn = false
        featherToy?.hide()
        featherToy?.heldAt = nil
    }

    /// The cardboard box: out on the floor (somewhere in the middle half), or put away.
    func toggleBox() {
        lastInteraction = Date()
        boxOn.toggle()
        if boxOn {
            let s = world.screen
            let x = s.minX + s.width * CGFloat(Double.random(in: 0.25...0.75))
            boxX = x
            boxPanel?.show(at: CGPoint(x: x, y: s.minY))
            panel.orderFrontRegardless()
        } else {
            boxX = nil
            boxPanel?.hide()
        }
    }

    /// A ball at her feet: she bats it about. It's gone if it leaves the screen.
    func giveBall() { lastInteraction = Date(); brain.giveBall(now: Date()) }

    /// The scratching post: out on the floor (where it was last), or put away. Drag it to move it.
    func togglePost() {
        lastInteraction = Date()
        postOn.toggle()
        settings.set(postOn, forKey: "postOn")
        if postOn {
            let s = world.screen
            let x = postX.map { min(max($0, s.minX + 40), s.maxX - 40) } ?? s.minX + s.width * 0.2
            movePost(to: x)
        } else {
            postPanel?.hide()
        }
    }

    private func movePost(to x: CGFloat) {
        guard postOn else { return }
        let s = world.screen
        let cx = min(max(x, s.minX + 40), s.maxX - 40)
        postX = cx
        settings.set(Double(cx), forKey: "postX")
        let wasShown = postPanel?.isShown ?? false
        postPanel?.move(to: CGPoint(x: cx, y: s.minY))
        if !wasShown { panel.orderFrontRegardless() }      // she stands in front of it
    }

    /// A toy mouse at her feet, to throw for her (drag it and let go).
    func giveToy() { lastInteraction = Date(); brain.giveToy(now: Date()) }

    // MARK: - "now" buttons for the things that happen on their own

    func mouseNow() { mice.spawnSoon() }
    func birdNow() { birds.spawnSoon() }
    func vacuumNow() { vacuum.spawnSoon() }
    func giftNow() { brain.forceGift(now: Date()) }
    func hideNow() { brain.startHiding(now: Date()) }
    func breakNow() { brain.breakReminder(now: Date()) }
    func zoomiesNow() { brain.startZoomies(now: Date()) }
    func knockNow() { brain.knockSomethingOffSoon(now: Date()) }
    func visitorNow() { visitorCat.spawnSoon() }

    /// The on-screen button: put whatever toy is in hand away.
    func putToyAway() {
        if laserOn { toggleLaser() }
        if brushOn { toggleBrush() }
        if featherOn { featherOff(); refreshToyButton() }
    }

    private func refreshToyButton() {
        if laserOn { toyButton?.show(symbol: "smallcircle.filled.circle") }
        else if featherOn { toyButton?.show(symbol: "wand.and.stars") }
        else if brushOn { toyButton?.show(symbol: "paintbrush.pointed") }
        else { toyButton?.hide() }
    }

    /// A click while the pointer is in hand: dot on / off.
    func clickLaser() {
        guard laserOn else { return }
        lastInteraction = Date()
        laserDot.toggle()
        if laserDot { if let c = world.cursor { laserToy?.move(to: c) }; laserToy?.show() } else { laserToy?.hide() }
    }

    func toggleBrush() {
        lastInteraction = Date()
        brushOn.toggle()
        if brushOn { laserOn = false; laserDot = false; laserToy?.hide(); clickCatcher?.hide(); featherOff(); brushToy?.show(); brushSessionStart = nil } else { brushToy?.hide() }
        refreshToyButton()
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
        lastInteraction = now
        if brain.isHiding {                                         // found her!
            brain.foundHiding(now: now)
            particles.emit(.exclaim, at: headPoint(dy: 10), rise: 16, duration: 0.9, startScale: 0.4, endScale: 1.1)
            return
        }
        if brain.isStaring {                                        // break taken
            brain.breakTaken(now: now)
            metrics.engagement = min(1, metrics.engagement + 0.1)
            for i in 0..<3 { particles.emit(.heart, at: headPoint(dx: CGFloat(i * 14 - 14)), rise: 44, duration: 1.2) }
            typingSince = nil; breakShown = false; dirty = true
            return
        }
        if animName == "roll" {                                     // belly trap: not a pet
            brain.bellyTrap(now: now)
            return
        }
        var m = metrics
        let reaction = petting.pet(at: now, metrics: &m)
        if reaction == .loved && brain.rubBonusActive(now: now) {       // petting right after a cheek rub
            m.engagement = min(1, m.engagement + PettingTracker.loveGain)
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
        checkTypingAndBoredom()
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
        if engagedTime > 0 { rules.engaged(&m, for: engagedTime); engagedTime = 0 }
        lastMetricsTick = now
        metrics = m
        handle(events)
        checkBreakfast(now: now)
        pomoTick(dt: now.timeIntervalSince(lastPomoTick))
        lastPomoTick = now
        // favourite spot: time spent on each app's windows
        if let id = lastOut?.perchWindowID, let w = world.windows.first(where: { $0.id == id }), !w.owner.isEmpty {
            spotScores[w.owner, default: 0] += 1
        }
        if Int(now.timeIntervalSince1970) % 30 == 0 { updateFavourites(); saveFavourites() }
        if dirty || now.timeIntervalSince(lastSave) > 10 { save() }
    }

    // MARK: - pomodoro

    private var lastPomoTick = Date()

    func pomoStart() { pomo.start() }
    func pomoStop() { pomo.stop() }
    func pomoReset() { pomoEvents(pomo.reset()) }
    func setPomoMinutes(work: Double? = nil, rest: Double? = nil) {
        if let w = work { pomo.workMinutes = w }
        if let r = rest { pomo.restMinutes = r }
        pomo.lengthsChanged()
        settings.set(pomo.workMinutes, forKey: "pomoWork")
        settings.set(pomo.restMinutes, forKey: "pomoRest")
    }
    // testing (menu)
    func pomoEndWork() { pomoEvents(pomo.endWork()) }
    func pomoClickHer() { pomoEvents(pomo.clickHer()) }
    func pomoClickTimer() { pomoEvents(pomo.clickTimer()) }
    func pomoEndBreak() { pomoEvents(pomo.phase == .rest ? pomo.endBreak() : []) }

    private func pomoTick(dt: TimeInterval) {
        guard pomo.running else { return }
        pomoEvents(pomo.tick(dt))
        bigKici?.updateTimer(remaining: pomo.remaining, total: pomo.periodLength)
        if pomo.stage == .timer { timerPanel?.update(remaining: pomo.remaining, total: pomo.periodLength) }
    }

    private func pomoEvents(_ events: [Pomodoro.Event]) {
        for e in events {
            switch e {
            case .workDone:
                // off she runs to fetch you; the big head comes up once she's off the screen
                brain.leaveScreen(now: Date())
                headPending = true
            case .held:
                bigKici?.holdTimer(remaining: pomo.remaining, total: pomo.periodLength)
            case .dropped:
                if let r = bigKici?.timerScreenRect {
                    timerPanel?.show(in: r, remaining: pomo.remaining, total: pomo.periodLength)
                }
                bigKici?.drop()
                brain.comeBack(now: Date())
            case .breakDone:
                headPending = false
                bigKici?.drop()
                timerPanel?.hide()
                brain.comeBack(now: Date())
            }
        }
    }

    private var currentHour: Double {
        if let h = hourOverride { return h }
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
        return Double(c.hour ?? 12) + Double(c.minute ?? 0) / 60
    }

    /// Breakfast: the first time you're at the Mac in the morning (5-11) and she hasn't had a full meal,
    /// she comes over and begs. Once a day.
    private func checkBreakfast(now: Date) {
        let h = currentHour
        let today = rules.dayKey(now)
        guard h >= 5, h < 11, !metrics.fullMealToday, metrics.weightStatus != .sick,
              settings.string(forKey: "breakfastDay") != today, now.timeIntervalSince(launchedAt) > 20 else { return }
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        guard idle < 3 else { return }
        settings.set(today, forKey: "breakfastDay")
        brain.breakfast(at: NSEvent.mouseLocation, now: now)
    }

    static let toyNames = ["laser": "Laser", "feather": "Feather", "brush": "Brush", "toy": "Toy mouse",
                           "box": "Box", "vacuum": "Vacuum rides", "mice": "Mice", "birds": "Birds",
                           "ball": "Ball", "post": "Scratching post"]

    private func updateFavourites() {
        favouriteToy = toyScores.filter { $0.value >= 60 }.max { $0.value < $1.value }?.key
        favouriteSpot = spotScores.filter { $0.value >= 120 }.max { $0.value < $1.value }?.key
    }

    private func saveFavourites() {
        settings.set(toyScores, forKey: "favToys")
        settings.set(spotScores, forKey: "favSpots")
    }

    var friendshipLabel: String { friendship >= 0.7 ? "Friend" : friendship >= 0.3 ? "Acquaintance" : "Stranger" }

    /// A thought bubble over her head: a dream (napping) or a wish (her favourite toy).
    private func think(_ thing: String) {
        let pic: (CGImage, CGRect)? = {
            func strip(_ name: String, variant: String = "") -> (CGImage, CGRect)? {
                library.sheet(name, variant: variant).map { ($0.image, $0.contentsRect(0)) }
            }
            let whole = CGRect(x: 0, y: 0, width: 1, height: 1)
            switch thing {
            case "mouse", "mice": return strip("mouse_look")
            case "bird", "birds": return strip("bird_perch")
            case "vacuum": return strip("vacuum_drive")
            case "visitor": return strip("sit", variant: "visitor")
            case "laser": return CursorToy.laserImage().map { ($0, whole) }
            case "feather": return FeatherToy.featherImage(ink: library.palette.line).map { ($0, whole) }
            case "brush": return CursorToy.brushImage(ink: library.palette.line).map { ($0, whole) }
            case "toy", "box", "ball", "post": return library.prop(thing).map { ($0.0, whole) }
            default: return nil
            }
        }()
        guard let (img, rect) = pic else { return }
        let hp = headPoint(dy: 6)
        bubble?.show(img, rect: rect, above: CGPoint(x: panel.frame.minX + hp.x, y: panel.frame.minY + hp.y),
                     flipped: false)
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
        saveFavourites()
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
            case "snap":
                probe.snapshot(view.layer!)
                for (k, p) in critterPanels { if let l = p.layer { probe.snapshot(l, name: "snap_\(k).png") } }
            case "poopnow": metrics.poopDueAt = Date()
            case "bored": brain.forceBored(now: Date())
            case "gift": brain.forceGift(now: Date())
            case "engagement": if parts.count > 1, let a = Double(parts[1]) { metrics.engagement = a }
            case "mouse": mice.spawnSoon()
            case "bird": birds.spawnSoon()
            case "laser":       // laser arm | click | on | off | away
                let arg = parts.count > 1 ? String(parts[1]) : "click"
                if arg == "away" { if laserOn { toggleLaser() }; break }
                if !laserOn { toggleLaser() }
                if arg == "click" || (arg == "on") != laserDot && arg != "arm" { clickLaser() }
            case "brush": if (parts.count > 1 && parts[1] == "on") != brushOn { toggleBrush() }
            case "putaway": putToyAway()
            case "feather": if (parts.count > 1 && parts[1] == "on") != featherOn { toggleFeather() }
            case "box": if (parts.count > 1 && parts[1] == "on") != boxOn { toggleBox() }
            case "toy": giveToy()
            case "ball": giveBall()
            case "throwball":       // throwball VX VY: pick the ball up at the cursor and throw it
                if parts.count == 3, let vx = Double(parts[1]), let vy = Double(parts[2]), let c = world.cursor {
                    brain.holdBall(at: c); brain.throwBall(velocity: CGVector(dx: vx, dy: vy), now: Date())
                }
            case "post": if (parts.count > 1 && parts[1] == "on") != postOn { togglePost() }
            case "scratch": brain.scratchPost(now: Date())
            case "snaptimer":       // the analog countdown as it looks now, to DIR/timer.png
                if let img = AnalogTimer.image(size: 225, remaining: pomo.phase == .rest ? pomo.remaining : 600,
                                               total: pomo.phase == .rest ? pomo.periodLength : 900, ink: library.palette.line) {
                    let rep = NSBitmapImageRep(cgImage: img)
                    try? rep.representation(using: .png, properties: [:])?.write(to: probe.dir.appendingPathComponent("timer.png"))
                }
            case "pomo":            // pomo start|stop|reset|work|her|timer|break
                switch parts.count > 1 ? String(parts[1]) : "" {
                case "start": pomoStart(); case "stop": pomoStop(); case "reset": pomoReset()
                case "work": pomoEndWork(); case "her": pomoClickHer(); case "timer": pomoClickTimer()
                case "break": pomoEndBreak(); default: break
                }
            case "throw":           // throw VX VY: pick the toy up at the cursor and throw it
                if parts.count == 3, let vx = Double(parts[1]), let vy = Double(parts[2]), let c = world.cursor {
                    brain.holdToy(at: c, now: Date()); brain.throwToy(velocity: CGVector(dx: vx, dy: vy), now: Date())
                }
            case "zoom": zoomiesNow()
            case "knick": knockNow()
            case "save": brain.saveKnick(now: Date())
            case "visitor": visitorNow()
            case "friendship": if parts.count > 1, let f = Double(parts[1]) { friendship = f }
            case "hour": hourOverride = parts.count > 1 ? Double(parts[1]) : nil
            case "breakfast": settings.removeObject(forKey: "breakfastDay"); brain.breakfast(at: world.cursor ?? .zero, now: Date())
            case "think": if parts.count > 1 { think(String(parts[1])) }
            case "vacuum": vacuumNow()
            case "set" where parts.count == 3:      // set mice|birds|gifts|hide|break on|off
                let v = parts[2] == "on"
                switch parts[1] { case "mice": miceOn = v; case "birds": birdsOn = v; case "gifts": giftsOn = v
                                  case "hide": hideSeekOn = v; case "break": breakBuddyOn = v
                                  case "vacuum": vacuumOn = v; case "zoomies": zoomiesOn = v; case "knock": knockOn = v
                                  case "visitor": visitorOn = v; default: break }
            case "snapbutton": toyButton?.snapshot(to: probe.dir.appendingPathComponent("toybutton.png"))
            case "treat": giveTreat()
            case "call": callHer()
            case "hide": brain.startHiding(now: Date(), edgeOnly: parts.count > 1 && parts[1] == "edge")
            case "break": brain.breakReminder(now: Date())
            case "tap": petTapped()
            case "banner":
                if parts.count == 5, let x = Double(parts[1]), let y = Double(parts[2]), let w = Double(parts[3]),
                   let h = Double(parts[4]) { debugBanner = CGRect(x: x, y: y, width: w, height: h) } else { debugBanner = nil }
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
            "hunger": metrics.hunger, "engagement": metrics.engagement, "weight": metrics.weightStatus.rawValue,
            "meals": metrics.dailyMealsFed, "poop": metrics.pendingPoop, "poopShown": poop?.isShown ?? false,
            "ignoresMouse": panel.ignoresMouseEvents, "rate": idleRate ? 24 : 60,
            "riding": o?.riding ?? false, "hunting": o?.hunting ?? false, "perch": o?.perchWindowID ?? 0,
            "critters": critterPanels.map { "\($0.key):\($0.value.lastAnim)" }.sorted(),
            "laser": laserOn, "laserDot": laserDot, "toyButton": toyButton?.isShown ?? false, "toggles": [miceOn, birdsOn, giftsOn, hideSeekOn, breakBuddyOn, vacuumOn], "vacuum": lastVacuum.map { [$0.x, $0.facingRight ? 1 : -1] } ?? [], "visitor": lastVisitor.map { [$0.x, $0.settled ? 1 : 0] } ?? [], "visitorAnim": visitorPanel?.lastAnim ?? "", "friendship": friendship, "feather": featherOn, "box": boxX ?? -1, "knick": lastOut?.knick.map { [$0.kind, $0.position.x, $0.position.y] as [Any] } ?? [], "hour": currentHour, "sunbeam": world.sunbeam.map { [$0.lowerBound, $0.upperBound] } ?? [], "favToy": favouriteToy ?? "", "toy": lastOut?.toy.map { [$0.x, $0.y] } ?? [], "ball": lastOut?.ball.map { [$0.position.x, $0.position.y] } ?? [], "post": postOn ? (postX ?? -1) : -1, "pomo": [pomo.phase.rawValue, pomo.stage?.rawValue ?? "", pomo.running ? "running" : "stopped", pomo.clock], "bigUp": bigKici?.isUp ?? false, "timerShown": timerPanel?.isShown ?? false, "away": brain.isAway, "cursor": [world.cursor?.x ?? 0, world.cursor?.y ?? 0], "favSpot": favouriteSpot ?? "", "brush": brushOn, "masked": o?.occluder != nil || o?.clipBelow != nil,
        ]
        if let a = world.active {
            f["active"] = [a.owner, a.frame.minX, a.frame.minY, a.frame.width, a.frame.height]
        }
        f["windows"] = world.windows.map { [$0.id, $0.frame.minX, $0.frame.minY, $0.frame.width, $0.frame.height] }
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
        // critters first (they react to where she was), then her
        let kpos = lastOut?.position ?? shown
        let airborne = ["leap", "fall"].contains(lastOut?.anim ?? "")
        let mr = mice.update(dt: dt, now: now, world: world, kici: kpos, kiciAirborne: airborne, enabled: miceOn)
        let br = birds.update(dt: dt, now: now, world: world, kici: kpos, kiciAirborne: airborne, enabled: birdsOn)
        world.mice = mr.seen
        world.birds = br.seen
        let vr = vacuum.update(dt: dt, now: now, screen: world.screen, enabled: vacuumOn)
        world.vacuum = vr.info
        lastVacuum = vr.info
        renderCritters(mr.draw, br.draw, vr.draw, dt: dt)
        for e in mr.events { if case .startled(let id, _) = e { critterPanels["m\(id)"].map {
            $0.particles.emit(.exclaim, at: $0.headPoint, rise: 14, duration: 0.8, startScale: 0.4, endScale: 1.1) } } }
        for e in br.events {
            switch e {
            case .mocked(let id, _): critterPanels["b\(id)"].map { p in
                for i in 0..<3 { DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.35) {
                    p.particles.emit(.note, at: p.headPoint, rise: 26, drift: CGFloat(i % 2 == 0 ? 10 : -8), duration: 1.0,
                                     startScale: 0.5, endScale: 0.9) } } }
            case .flushed(let id, _): critterPanels["b\(id)"].map {
                $0.particles.emit(.smoke, at: $0.headPoint, rise: 10, duration: 0.6, startScale: 0.5, endScale: 0.9) }
            }
        }
        world.laser = laserDot ? world.cursor : nil
        // rev 7 inputs: time of day, sunbeam, feather, box, visitor, favourites
        let hour = currentHour
        world.hour = hour
        world.sunbeam = sunbeam?.beam(hour: hour, screen: world.screen)
        if Int(now.timeIntervalSince1970 * 2) % 2 == 0 { sunbeam?.show(world.sunbeam, floor: world.screen.minY) }
        if featherOn, let c = world.cursor { featherToy?.update(cursor: c, dt: dt); world.feather = featherToy?.tip }
        else { world.feather = nil }
        world.box = boxX
        world.post = postOn ? postX : nil
        world.boxRim = boxRim
        let kOut = lastOut
        let onFloor = kOut.map { $0.perchWindowID == nil && abs($0.position.y - world.screen.minY) < 4 } ?? false
        let vis = visitorCat.update(dt: dt, now: now, screen: world.screen, kici: kOut?.position ?? shown,
                                    kiciOnFloor: onFloor, kiciAnim: kOut?.anim ?? "", friendship: friendship,
                                    enabled: visitorOn)
        world.visitor = vis.info
        lastVisitor = vis.info
        renderVisitor(vis.draw, dt: dt)
        for e in vis.events {
            if case .left(_, let met, let hissed) = e, met {
                friendship = min(1, friendship + (hissed ? 0.06 : 0.12))
                settings.set(friendship, forKey: "visitorFriendship")
            }
        }
        world.friendship = friendship
        world.favouriteToy = favouriteToy
        world.favouriteWindowID = favouriteSpot.flatMap { fav in world.windows.first { $0.owner == fav }?.id }
        if laserDot, let c = world.cursor { laserToy?.move(to: c) }
        if brushOn, let c = world.cursor { brushToy?.move(to: c); brushStep(cursor: c, now: now) }
        if let b = debugBanner { world.banner = b }
        let out = brain.update(dt: dt, now: now, world: world, metrics: metrics)
        if out.engaged || laserOn || brushOn || featherOn { engagedTime += dt }
        // favourite toys: time spent playing with each
        if laserDot { toyScores["laser", default: 0] += dt }
        if featherOn { toyScores["feather", default: 0] += dt }
        if brushOn && cursorOverHer { toyScores["brush", default: 0] += dt }
        if boxX != nil, out.clipBelow != nil, out.perchWindowID == nil { toyScores["box", default: 0] += dt }
        if let v = lastVacuum, abs(out.position.y - v.seatY) < 1, abs(out.position.x - v.x) < 12 {
            toyScores["vacuum", default: 0] += dt
        }
        // pomodoro: pop up once she's off the screen; animate the big head
        if headPending && brain.isAway { headPending = false; bigKici?.rise(meowing: pomo.stage == .calling) }
        bigKici?.update(dt: dt, mouse: NSEvent.mouseLocation)
        // the ball
        if let b = out.ball { showBehindHer(ballPanel, at: b.position); ballPanel?.setRotation(b.angle) }
        else if ballPanel?.isShown == true { ballPanel?.hide() }
        // the prop she's knocking off
        for (kind, p) in knickPanels {
            if let k = out.knick, k.kind == kind { showBehindHer(p, at: k.position) } else if p.isShown { p.hide() }
        }
        if out.state != lastOut?.state { dirty = true }
        handle(out.events)
        if let tp = out.toy { showBehindHer(toyPanel, at: tp) } else if toyPanel?.isShown == true { toyPanel?.hide() }
        lastOut = out

        // Continuous motion (running, arcs, climbing, riding a dragged window) is applied directly;
        // the 0.1-damped lerp only smooths discontinuities (anchor swaps, landings, re-targets).
        if let p = lastPosition {
            let dx = out.position.x - p.x, dy = out.position.y - p.y
            if out.riding || hypot(dx, dy) < 60 { shown.x += dx; shown.y += dy }   // sprints: ~17 pt a frame at 60 Hz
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
        animTime += dt * out.animRate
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

        let origin = CGPoint(x: (shown.x - panelAnchor.x).rounded(), y: (shown.y - panelAnchor.y).rounded())
        panel.setFrameOrigin(origin)
        updateMask(out, origin: origin)
        updateHitTest(sheet, out: out)
        ambientParticles(out, dt: dt)

        // drop to 24 Hz when nothing is travelling (sprite rate is 24 fps anyway)
        let settled = !out.moving && !out.hunting && t >= fastTrackUntil && critterPanels.isEmpty && !laserOn && !brushOn
            && !featherOn && out.knick == nil && !(out.ball?.moving ?? false) && !(bigKici?.isUp ?? false)
            && abs(out.position.x - shown.x) < 0.5 && abs(out.position.y - shown.y) < 0.5
        if settled != idleRate, let link = displayLink {
            idleRate = settled
            link.preferredFrameRateRange = settled ? CAFrameRateRange(minimum: 20, maximum: 30, preferred: 24)
                                                   : CAFrameRateRange(minimum: 30, maximum: 120, preferred: 60)
        }
    }

    /// Clicks go to the pet only over opaque pixels; everywhere else the panel ignores the mouse so
    /// the desktop/app underneath receives it.
    private func updateHitTest(_ sheet: SpriteSheet, out: BrainOutput) {
        let m = NSEvent.mouseLocation
        let masked = (out.occluder?.contains(m) ?? false) || (out.clipBelow.map { m.y < $0 } ?? false)
        let px = m.x - shown.x, py = m.y - shown.y          // relative to the anchor, in points
        var u = Double(px / spritePt) * (facingRight ? 1 : -1) + sheet.anchor.x
        let v = Double(py / spritePt) + sheet.anchor.y
        if !(0..<1).contains(u) { u = -1 }
        let over = !masked && u >= 0 && sheet.alpha(frame: max(frame, 0), u: u, v: v) > 40
        cursorOverHer = over
        let hit = view.isDragging || over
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
        case "crouch", "cling", "bunnykick": p.y -= spritePt * 0.22
        case "beg": p.y += spritePt * 0.1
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
                    metrics.engagement = max(0, metrics.engagement - 0.05)
                    particles.emit(.smoke, at: headPoint(dx: 10), rise: 24, duration: 0.9)
                } else if h < brain.tuning.gentleDrop {
                    metrics.engagement = min(1, metrics.engagement + 0.03)
                    particles.emit(.heart, at: headPoint(), rise: 34, duration: 1.0, startScale: 0.4, endScale: 0.8)
                }
                dirty = true
            case .flung(let speed):
                for i in 0..<3 { particles.emit(.sweat, at: headPoint(dx: CGFloat(i * 12 - 12), dy: 6), rise: 16,
                                                drift: CGFloat(i * 10 - 10), duration: 0.8) }
                if speed > 2500 { metrics.engagement = max(0, metrics.engagement - 0.05); dirty = true }
            case .rubbed:
                particles.emit(.heart, at: headPoint(dx: 12), rise: 30, duration: 1.0, startScale: 0.4, endScale: 0.8)
            case .greeted(let hungry):
                if hungry { particles.emit(.vein, at: headPoint(dx: 14, dy: 16), rise: 4, duration: 1.4, startScale: 0.3, hold: true) }
                else { for i in 0..<2 { particles.emit(.heart, at: headPoint(dx: CGFloat(i * 16 - 8)), rise: 40, duration: 1.2) } }
            case .giftOffered:
                particles.emit(.sparkle, at: headPoint(dy: -4), rise: 20, duration: 0.9)
            case .giftAccepted:
                metrics.engagement = min(1, metrics.engagement + 0.1)
                for i in 0..<3 { particles.emit(.heart, at: headPoint(dx: CGFloat(i * 14 - 14)), rise: 44, duration: 1.2) }
                dirty = true
            case .giftBatted, .breakReminder, .zoomiesOver:
                break
            case .dream(let thing), .wish(let thing):
                think(thing)
            case .knockedOff:
                metrics.engagement = min(1, metrics.engagement + 0.02); dirty = true
            case .knickSaved:
                metrics.engagement = min(1, metrics.engagement + 0.03); dirty = true
                particles.emit(.vein, at: headPoint(dx: 16, dy: 16), rise: 4, duration: 1.0, startScale: 0.3, endScale: 0.8, hold: true)
            case .featherCaught:
                metrics.engagement = min(1, metrics.engagement + 0.02); dirty = true
                toyScores["feather", default: 0] += 5
                if let f = featherToy { f.heldAt = f.tip
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak f] in f?.heldAt = nil } }
                particles.emit(.sparkle, at: headPoint(dy: 4), rise: 20, duration: 0.8)
            case .ballBatted:
                toyScores["ball", default: 0] += 3
            case .ballLost:
                particles.emit(.sweat, at: headPoint(dx: 18, dy: 6), rise: -10, duration: 0.8)
            case .scratched:
                metrics.engagement = min(1, metrics.engagement + 0.02); dirty = true
                toyScores["post", default: 0] += 10
                particles.emit(.sparkle, at: headPoint(dy: -4), rise: 18, duration: 0.8)
            case .fetched:
                metrics.engagement = min(1, metrics.engagement + 0.03); dirty = true
                toyScores["toy", default: 0] += 20
                for i in 0..<2 { particles.emit(.heart, at: headPoint(dx: CGFloat(i * 16 - 8)), rise: 36, duration: 1.1) }
            case .mouseMissed:
                toyScores["mice", default: 0] += 15
                particles.emit(.sweat, at: headPoint(dx: 20, dy: -4), rise: -14, duration: 0.8)
            case .birdMissed:
                toyScores["birds", default: 0] += 15
                particles.emit(.vein, at: headPoint(dx: 16, dy: 16), rise: 4, duration: 1.0, startScale: 0.3, endScale: 0.8, hold: true)
            case .laserSpotted:
                particles.emit(.exclaim, at: headPoint(dy: 10), rise: 16, duration: 0.7, startScale: 0.4, endScale: 1.1)
            case .laserLost:
                particles.emit(.sweat, at: headPoint(dx: 18, dy: 6), rise: -10, duration: 0.8)
            case .laserForgotten:
                break
            case .found:
                break
            case .quakeOver:
                particles.emit(.vein, at: headPoint(dx: 16, dy: 18), rise: 6, duration: 1.4, startScale: 0.3, endScale: 1.1, hold: true)
                for i in 0..<2 { particles.emit(.smoke, at: headPoint(dx: CGFloat(i * 20 - 10)), rise: 30, duration: 0.9) }
            case .called(let ignored):
                if ignored { particles.emit(.sweat, at: headPoint(dx: 18), rise: -10, duration: 0.8) }
            }
        }
    }

    // MARK: - critters, masks, brushing, timers

    private func renderCritters(_ m: [MouseOutput], _ b: [BirdOutput], _ v: VacuumOutput?, dt: Double) {
        var live = Set<String>()
        func panel(_ key: String) -> CritterPanel {
            if let p = critterPanels[key] { return p }
            let p = CritterPanel(library: library, art: art)
            critterPanels[key] = p
            p.show()
            self.panel.orderFrontRegardless()       // kici stays in front of anything new (she rides the vacuum)
            return p
        }
        for o in m {
            let k = "m\(o.id)"; live.insert(k)
            panel(k).update(kind: "mouse", anim: o.anim, position: o.position, facingRight: o.facingRight,
                            clipBelow: o.clipBelow, dt: dt)
        }
        for o in b {
            let k = "b\(o.id)"; live.insert(k)
            panel(k).update(kind: "bird", anim: o.anim, position: o.position, facingRight: o.facingRight,
                            clipBelow: nil, dt: dt)
        }
        if let o = v {
            live.insert("v")
            panel("v").update(kind: "vacuum", anim: "drive", position: o.position, facingRight: o.facingRight,
                              clipBelow: nil, dt: dt)
        }
        for (k, p) in critterPanels where !live.contains(k) { p.close(); critterPanels[k] = nil }
    }

    /// Props she plays with (ball, toy, pen/mug) sit behind her: she stays the front-most thing.
    private func showBehindHer(_ p: PoopPanel?, at point: CGPoint) {
        guard let p else { return }
        let appearing = !p.isShown
        p.move(to: point)
        if appearing { panel.orderFrontRegardless() }
    }

    /// The visitor cat: kici's own strips in the "visitor" colours, full size.
    private var visitorPanel: CritterPanel?
    private func renderVisitor(_ o: VisitorOutput?, dt: Double) {
        guard let o else {
            if let p = visitorPanel { p.close(); visitorPanel = nil }
            return
        }
        if visitorPanel == nil {
            visitorPanel = CritterPanel(library: library, art: art, spritePt: spritePt)
            visitorPanel?.show()
            panel.orderFrontRegardless()
        }
        visitorPanel?.update(kind: "", anim: o.anim, position: o.position, facingRight: o.facingRight, clipBelow: nil,
                             dt: dt, variant: "visitor", rate: o.animRate)
    }

    /// Hide her pixels behind a window (occluder) or below a small window's lower edge (clipBelow).
    private func updateMask(_ out: BrainOutput, origin: CGPoint) {
        guard out.occluder != nil || out.clipBelow != nil else {
            if view.clipLayer.mask != nil { view.clipLayer.mask = nil }
            return
        }
        var visible = CGRect(origin: .zero, size: panelSize)
        if let c = out.clipBelow {
            let y = c - origin.y
            visible = CGRect(x: 0, y: y, width: panelSize.width, height: max(0, panelSize.height - y))
        }
        let path = CGMutablePath()
        path.addRect(visible)
        if let o = out.occluder {
            let r = o.offsetBy(dx: -origin.x, dy: -origin.y).intersection(visible)
            if !r.isNull { path.addRect(r) }
        }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        view.clipMask.path = path
        view.clipLayer.mask = view.clipMask
        CATransaction.commit()
    }

    /// Brushing: back-and-forth strokes over her. She leans in and purrs; brushed too long, she nips.
    private func brushStep(cursor c: CGPoint, now: Date) {
        defer { brushLastX = c.x }
        guard cursorOverHer else { return }
        let dx = c.x - brushLastX
        guard abs(dx) > 2 else { return }
        let dir = dx > 0 ? 1 : -1
        if brushDir != 0 && dir != brushDir {
            if brushSessionStart == nil || now.timeIntervalSince(brushLastStroke) > 3 {
                brushSessionStart = now; brushGain = 0; brushStrokes = 0
            }
            brushLastStroke = now
            brushStrokes += 1
            brain.lean(now: now)
            particles.emit(.purr, at: headPoint(dx: -22, dy: -30), rise: 10, drift: -8, duration: 0.7)
            if brushStrokes % 2 == 0 && brushGain < 0.15 {
                metrics.engagement = min(1, metrics.engagement + 0.02); brushGain += 0.02; dirty = true
            }
            if let s = brushSessionStart, now.timeIntervalSince(s) > 8 {
                brain.nip(now: now)
                shake()
                particles.emit(.vein, at: headPoint(dx: 16, dy: 18), rise: 6, duration: 1.0, startScale: 0.3, hold: true)
                toggleBrush()
            }
        }
        brushDir = dir
    }

    /// Break buddy (50 min of typing) and hide-and-seek (20 min without any attention).
    private func checkTypingAndBoredom() {
        let now = Date()
        let kIdle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
        if kIdle < 5 {
            if typingSince == nil { typingSince = now.addingTimeInterval(-kIdle) }
            lastTypingAt = now
        } else if let l = lastTypingAt, now.timeIntervalSince(l) > 300 {
            typingSince = nil; breakShown = false
        }
        if breakBuddyOn, let s = typingSince, !breakShown, now.timeIntervalSince(s) >= 50 * 60 {
            breakShown = true
            brain.breakReminder(now: now)
        }
        if hideSeekOn, now.timeIntervalSince(lastInteraction) > 20 * 60, !brain.isHiding {
            lastInteraction = now
            brain.startHiding(now: now)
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
