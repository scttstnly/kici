import AppKit
import SwiftUI
import Carbon
import QuartzCore
import KiciCore

/// Owns the pet: metrics (1 Hz), window polling (2 Hz), the brain and the sprite/particle rendering
/// driven by the view's display link (which macOS pauses when the panel isn't on screen).
final class PetController: ObservableObject {
    // published for the Brain view (updated at 1-2 Hz, never per frame)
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
    /// The shop's economy (fish, what she owns), saved.
    @Published private(set) var economy = Economy() { didSet { if economy != oldValue { economyDirty = true } } }
    private var economyDirty = false
    private var lastAge = 0
    private var puddlePanel: PoopPanel?
    // manners (rev 11)
    private var petStreak = 0
    private var petStreakAt = Date.distantPast
    private var petsIgnoredUntil = Date.distantPast
    private var toyFreshness: [String: Double] = [:]       // 1 = new and exciting, down to 0.2
    private var idleMischiefDone = false
    private var windowsGone: [Date] = []
    private var lastWindowIDs: Set<Int> = []
    private var tvSeen: Set<String> = []
    private var lastSeenAt = Date()
    private var sunLampUntil: Date?
    /// The paper bag (from the shop) is out on the floor.
    @Published private(set) var bagOn = false
    private var bagPanel: PoopPanel?
    private var catnipPanel: PoopPanel?
    private var bagX: CGFloat = 0
    private var skyPanel: SkyWindowPanel?
    private var skyX: CGFloat = 0
    private var murmurClock = 0.0
    private var oscCount = 0
    private var lastNight: Bool?
    private var shareAnswer: Bool?
    private var puddleX: CGFloat?
    private var eatingAtBowl = false
    private var skyWindowUntil: Date?
    private var hideKey: HotKey?
    private var findKey: HotKey?
    private var treatPanel: PoopPanel?
    private var hiddenTreat: CGPoint?
    private var ring: PingRing?
    private var appearanceClock = 0.0
    /// The appearance settings (mirrors Appearance.shared, for the menu).
    @Published private(set) var look = LookSettings()
    struct LookSettings: Equatable { var opacity = 1.0, outline = 1.0, inverted = false, fadeNear = false, hidden = false }
    /// Which cat you're playing as: kici, or a guest she's on the very best terms with (born as a kitten,
    /// with that cat's nature fixed).
    @Published private(set) var activeCat = "kici"
    private var activeGuest: GuestCat? { GuestCat.named(activeCat) }
    /// Test mode: nothing is saved, and switching it off puts everything back as it was.
    @Published private(set) var testMode = false
    private var testSnapshot: (mind: Mind, economy: Economy, metrics: PetMetrics, cat: String)?
    /// In test mode, cats switched to are kept here instead of being saved.
    private var testCats: [String: (PetMetrics, Mind)] = [:]
    // the shop
    private var kiosk: ShopKiosk?
    private let shopWindow = ShopWindowController()
    @Published private(set) var shopOpen = false
    private(set) var fishImage: NSImage?
    /// The guest who is here now (or was last), for the menu.
    @Published private(set) var guestName: String?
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
    // rev 14: what you're doing at the Mac, the mirror, tricks, bedtime, photos
    private let input = InputWatcher()
    // rev 16: the basket menu
    private var basket: BasketRig!
    private var basketActivity = Date()
    // rev 19: keepsakes (stickers, diary, history, birthday, wish, streaks)
    @Published private(set) var keepsakes = Keepsakes()
    // rev 23: the household
    @Published private(set) var household = Household()
    private var householdDirty = false
    private var residents: ResidentsDirector!
    private var nextRotationAt = Date().addingTimeInterval(1800)
    /// Who still has a portion waiting in the bowl.
    private var portions: Set<String> = []
    private var keepsDirty = false
    private var wasInBasket = false
    private var clickAway: Any?
    @Published var basketIdleMinutes: Double = 2 { didSet { settings.set(basketIdleMinutes, forKey: "basketIdleMinutes") } }
    private var mirrorPanel: PoopPanel?
    @Published private(set) var mirrorOn = false
    private var mirrorX: CGFloat?
    @Published var bedtimeHour: Double = 23 { didSet { settings.set(bedtimeHour, forKey: "bedtimeHour") } }
    @Published var candidPhotos = true { didSet { settings.set(candidPhotos, forKey: "candidPhotos") } }
    @Published private(set) var lessonTrick: String?
    @Published private(set) var lastPhoto: URL?
    private var lastCandidDay = ""
    private var fakeBedtime: Bool?
    /// The scratching post is furniture: it stays where you put it, across launches.
    @Published private(set) var postOn = false
    private var postX: CGFloat?
    private var toyScores: [String: Double] = [:]
    private var spotScores: [String: Double] = [:]
    private var hourOverride: Double?
    /// Her mind (traits, learned things, friendships, age) and the game world's clock; both are saved.
    @Published private(set) var mind = Mind() { didSet { if mind != oldValue { brain.mind = mind; mindDirty = true } } }
    @Published private(set) var clock = WorldClock()
    private var mindDirty = false
    /// Her bowl and litter tray: props you place (drag them). A meal waits in the bowl until she eats it.
    @Published private(set) var pendingMeal: Meal?
    private var bowlPanel: PoopPanel?
    private var bowlFullPanel: PoopPanel?
    private var trayPanel: PoopPanel?
    private var trayUsedPanel: PoopPanel?
    private var bowlX: CGFloat = 0
    private var trayX: CGFloat = 0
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
    // rev 19
    private let fly = FlyDirector()
    private var flyPanels: [PoopPanel] = []
    private var flyFlap = 0.0
    private var prints: PrintsPanel?
    private var printClock = 0.0
    private var letterClock = 0.0
    private var snoreClock = 0.0
    private var chinClock = 0.0
    private var lastMouse = CGPoint.zero
    private var mouseMovedAt = Date.distantPast
    private var micSince: Date?
    private var photobombDone = false
    private var nextKeyWalkAt = Date().addingTimeInterval(1800)
    private var nextLapAt = Date().addingTimeInterval(300)
    private var nextNotchAt = Date().addingTimeInterval(Double.random(in: 2700...5400))
    @Published private(set) var lastTrim = Date()
    // rev 19: her home
    private(set) var homeProps: HomeProps!
    private var floatField: FloatField!
    private var ballKinds: [String: PoopPanel] = [:]
    private var tufts: [PoopPanel] = []
    private var soilPanel: PoopPanel?
    private var hammockPanel: PoopPanel?
    private var feederPanel: PoopPanel?
    private var bubbleCatcher: ClickCatcher?
    @Published private(set) var bubblesOn = false
    @Published private(set) var homeVersion = 0
    private var windup: (p: CGPoint, vx: CGFloat, until: Date)?
    private var nextIceAt = Date().addingTimeInterval(1200)
    private var wasNapping = false
    // rev 20: toys take clicks only when you want them to; toys on any surface
    @Published var toyMode = false { didSet { settings.set(toyMode, forKey: "toyMode") } }
    private var toyKey: HotKey?
    private var placedOn: [String: (sid: Int, offset: CGFloat)] = [:]
    // kittens in tow
    private var kittens: [(panel: CritterPanel, guest: GuestCat, delay: Double)] = []
    private var trail: [(t: Double, p: CGPoint, right: Bool, moving: Bool)] = []
    private var kittensUntil: Date?
    private var nextKittensAt = Date().addingTimeInterval(Double.random(in: 1800...3600))
    private var trailClock = 0.0
    // what she's wearing
    @Published var wearHead: String? { didSet { settings.set(wearHead, forKey: "wearHead") } }
    @Published var wearNeck: String? { didSet { settings.set(wearNeck, forKey: "wearNeck") } }
    private var jingleClock = 0.0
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
    private var debugDrag: CGPoint?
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
            mirrorX = settings.object(forKey: "mirrorX") != nil ? CGFloat(settings.double(forKey: "mirrorX")) : nil
            mirrorOn = settings.bool(forKey: "mirrorOn")
            if settings.object(forKey: "bedtimeHour") != nil { bedtimeHour = settings.double(forKey: "bedtimeHour") }
            if settings.object(forKey: "candidPhotos") != nil { candidPhotos = settings.bool(forKey: "candidPhotos") }
            lastCandidDay = settings.string(forKey: "lastCandidDay") ?? ""
        }
        view.onMouseDown = { [weak self] in self?.squash() }
        view.onClick = { [weak self] in self?.petTapped() }
        view.onDrag = { [weak self] p in
            guard let self else { return }
            self.lastInteraction = Date()
            self.brain.hold(at: p, now: Date())
            self.basket.swingOut()                                   // the basket swings out while she's held
            self.basket.hover(self.basket.dropRect.contains(NSEvent.mouseLocation))
        }
        view.onDragEnd = { [weak self] v in
            guard let self else { return }
            self.basket.hover(false)
            if self.basket.isOut, self.basket.dropRect.contains(NSEvent.mouseLocation) {
                self.putInBasket()
            } else {
                self.brain.release(velocity: v, now: Date())
                if !self.brain.isInBasket { self.basket.swingAway(after: 0.6) }
            }
        }
        toyPanel?.onClear = { [weak self] in self?.brain.acceptGift(now: Date()) }
        toyPanel?.onDrag = { [weak self] p in self?.lastInteraction = Date(); self?.brain.holdToy(at: p, now: Date()) }
        toyPanel?.onThrow = { [weak self] v in self?.brain.throwToy(velocity: v, now: Date()) }
        featherToy = FeatherToy(ink: library.palette.line)
        sunbeam = SunbeamPanel()
        bubble = BubblePanel(ink: library.palette.line)
        boxPanel = PoopPanel(library: library, prop: "box")
        boxPanel?.staysOnClick = true
        makePlaceable(boxPanel, "box", set: { [weak self] x in self?.boxX = x }, putAway: { [weak self] in self?.toggleBox() })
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
        makePlaceable(postPanel, "post", set: { [weak self] x in self?.movePost(to: x) }, putAway: { [weak self] in self?.togglePost() })
        SpriteLibrary.shared = library
        basket = BasketRig(library: library)
        if settings.object(forKey: "basketIdleMinutes") != nil { basketIdleMinutes = settings.double(forKey: "basketIdleMinutes") }
        mirrorPanel = PoopPanel(library: library, prop: "mirror")
        mirrorPanel?.staysOnClick = true
        mirrorPanel?.onClear = { [weak self] in self?.lastInteraction = Date() }
        makePlaceable(mirrorPanel, "mirror", set: { [weak self] x in self?.moveMirror(to: x) }, putAway: { [weak self] in self?.toggleMirror() })
        if let (img, _) = library.prop("mirror") {
            let s = CGFloat(Double(img.width) / library.manifest.scale)
            mirrorPanel?.enableReflection(glass: CGRect(x: s * Self.mirrorGlass.minX, y: s * Self.mirrorGlass.minY,
                                                        width: s * Self.mirrorGlass.width, height: s * Self.mirrorGlass.height))
        }
        input.onDragEnd = { [weak self] p in self?.brain.dragEnded(at: p, now: Date()) }
        input.onLaunch = { [weak self] in self?.brain.appLaunched(dock: InputWatcher.dockSide, now: Date()) }
        input.onPluggedIn = { [weak self] in self?.brain.pluggedIn(now: Date()) }
        input.onAppSwitchFlurry = { [weak self] in self?.brain.dizzy(now: Date()) }
        input.onWake = { [weak self] in self?.brain.wakeGreeting(now: Date()) }
        input.onDockClick = { [weak self] p in
            guard let self, let o = self.lastOut, o.state == .napping, o.perchWindowID == nil, abs(p.x - o.position.x) < 50 else { return }
            self.brain.dockStartle(now: Date())
        }
        flyPanels = ["fly1", "fly2"].compactMap { PoopPanel(library: library, prop: $0) }
        residents = ResidentsDirector(library: library, art: art, spritePt: spritePt)
        residents.onPet = { [weak self] n in self?.petResident(n) }
        homeProps = HomeProps(library: library, settings: settings)
        homeProps.onClick = { [weak self] id in self?.homeClicked(id) }
        homeProps.groundFor = { [weak self] id, x in self?.ground(id, x: x) ?? CGPoint(x: x, y: 0) }
        homeProps.onDropped = { [weak self] id, v in
            guard let self else { return }
            let m = NSEvent.mouseLocation
            if self.tossedOff(v, at: m) {
                self.placedOn[id] = nil
                if let p = self.homeProps.shownPanel(id) { p.flyOff(v) { [weak self] in self?.homeProps.put(id, at: nil); self?.homeVersion += 1 } }
                else { self.homeProps.put(id, at: nil) }
                return
            }
            let x = self.dropProp(id, at: m, floorOnly: ["cattree", "stool"].contains(id))
            self.homeProps.shownPanel(id)?.fall(to: self.ground(id, x: x))
            self.homeProps.move(id, to: x)
        }
        toyMode = settings.bool(forKey: "toyMode")
        floatField = FloatField(library: library)
        for k in ["paper", "yarn", "ice"] {
            guard let p = PoopPanel(library: library, prop: k) else { continue }
            p.onDrag = { [weak self] pt in self?.lastInteraction = Date(); self?.brain.holdBall(at: pt) }
            p.onThrow = { [weak self] v in self?.brain.throwBall(velocity: v, now: Date()) }
            p.staysOnClick = true
            if k == "yarn" { p.onClear = { [weak self] in self?.floatField.rewind() } }
            ballKinds[k] = p
        }
        treatPanel = PoopPanel(library: library, prop: "fish")
        ring = PingRing(ink: library.palette.line)
        soilPanel = PoopPanel(library: library, prop: "plantsoil")
        soilPanel?.onClear = { [weak self] in self?.earn(.cleanedUp) }
        hammockPanel = PoopPanel(library: library, prop: "hammock")
        feederPanel = PoopPanel(library: library, prop: "feeder2")
        bubbleCatcher = ClickCatcher(onClick: { [weak self] in self?.floatField.blow(at: NSEvent.mouseLocation) },
                                     onRightClick: { [weak self] in self?.toggleBubbles() })
        prints = PrintsPanel(ink: library.palette.line)
        if let t = settings.object(forKey: "lastTrim") as? Date { lastTrim = t } else { settings.set(Date(), forKey: "lastTrim") }
        wearHead = settings.string(forKey: "wearHead"); wearNeck = settings.string(forKey: "wearNeck")
        for kind in ["pen", "mug"] {
            let p = PoopPanel(library: library, prop: kind)
            p?.onClear = { [weak self] in self?.brain.saveKnick(now: Date()) }
            knickPanels[kind] = p
        }
        poop?.onClear = { [weak self] in self?.scoop() }
        // bowl and tray (the art may not be packed yet: then feeding and litter work the old way)
        for (name, full) in [("bowl", false), ("bowlfull", true)] {
            let p = PoopPanel(library: library, prop: name)
            p?.staysOnClick = true
            p?.onDrag = { [weak self] pt in self?.moveBowl(to: pt.x) }
            p?.onThrow = { _ in }
            if full { bowlFullPanel = p } else { bowlPanel = p }
        }
        for (name, used) in [("litter", false), ("litterused", true)] {
            let p = PoopPanel(library: library, prop: name)
            p?.staysOnClick = true
            p?.onDrag = { [weak self] pt in self?.moveTray(to: pt.x) }
            p?.onThrow = { _ in }
            if used { trayUsedPanel = p; p?.onClear = { [weak self] in self?.scoop() } } else { trayPanel = p }
        }
        if let d = settings.data(forKey: "mind"), let m = try? JSONDecoder().decode(Mind.self, from: d) { mind = m }
        if let d = settings.data(forKey: "worldClock"), let c = try? JSONDecoder().decode(WorldClock.self, from: d) { clock = c }
        brain.mind = mind
        mindDirty = false
        look = LookSettings(opacity: settings.object(forKey: "lookOpacity") as? Double ?? 1,
                            outline: settings.object(forKey: "lookOutline") as? Double ?? 1,
                            inverted: settings.bool(forKey: "lookInverted"), fadeNear: settings.bool(forKey: "lookFadeNear"),
                            hidden: false)
        pushLook(reloadArt: false)
        if let d = settings.data(forKey: "economy"), let e = try? JSONDecoder().decode(Economy.self, from: d) { economy = e }
        economy.giveStarterIfNeeded()
        economyDirty = true
        if let d = settings.data(forKey: "keepsakes"), let k = try? JSONDecoder().decode(Keepsakes.self, from: d) { keepsakes = k }
        if let d = settings.data(forKey: "household"), let h = try? JSONDecoder().decode(Household.self, from: d) { household = h }
        if keepsakes.bornOn == nil {
            // she arrived when her data folder was first made (the keepsakes came later)
            let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/kici")
            let made = (try? FileManager.default.attributesOfItem(atPath: dir.path)[.creationDate]) as? Date
            keepsakes.bornOn = min(made ?? Date(), Date()); keepsDirty = true
        }
        lastAge = mind.age
        activeCat = settings.string(forKey: "activeCat") ?? "kici"
        bagPanel = PoopPanel(library: library, prop: "bag")
        bagPanel?.staysOnClick = true
        makePlaceable(bagPanel, "bag", set: { [weak self] x in self?.bagX = x }, putAway: { [weak self] in self?.toggleBag() })
        catnipPanel = PoopPanel(library: library, prop: "catnip")
        catnipPanel?.staysOnClick = true
        skyPanel = SkyWindowPanel(ink: library.palette.line)
        kiosk = ShopKiosk(library: library)
        kiosk?.onKeeperClick = { [weak self] in self?.keeperClicked() }
        if let (img, _) = library.prop("fishbig") ?? library.prop("fish") {
            fishImage = NSImage(cgImage: img, size: NSSize(width: 32, height: 32))
        }
        tvSeen = Set(settings.stringArray(forKey: "tvSeen") ?? [])
        toyFreshness = settings.dictionary(forKey: "toyFreshness") as? [String: Double] ?? [:]
        if let seen = settings.object(forKey: "lastSeenAt") as? Date { lastSeenAt = seen }
        puddlePanel = PoopPanel(library: library, prop: "puddle")
        puddlePanel?.onClear = { [weak self] in self?.earn(.cleanedUp) }
    }

    func start() {
        world = tracker.poll(near: shown)
        world.windows.insert(contentsOf: homeProps?.furniture() ?? [], at: 0)
        if postOn && owns("post") { movePost(to: postX ?? world.screen.minX + world.screen.width * 0.2) } else { postOn = false }
        if mirrorOn && owns("mirror") { moveMirror(to: mirrorX ?? world.screen.minX + world.screen.width * 0.7) } else { mirrorOn = false }
        let s0 = world.screen
        bowlX = settings.object(forKey: "bowlX") != nil ? CGFloat(settings.double(forKey: "bowlX")) : s0.minX + s0.width * 0.14
        trayX = settings.object(forKey: "trayX") != nil ? CGFloat(settings.double(forKey: "trayX")) : s0.minX + s0.width * 0.9
        refreshCareProps()
        clock.tick(now: Date())
        skyX = s0.minX + 60
        // away a long time (the app wasn't running, or the Mac slept): she lets you know
        holdGrudgeIfAway(Date().timeIntervalSince(lastSeenAt))
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil,
                                               queue: .main) { [weak self] _ in self?.brain.inspectPlace(now: Date()) }
        render(dt: 0)
        panel.orderFrontRegardless()
        if metrics.pendingPoop { dropPoop() }

        let link = view.displayLink(target: self, selector: #selector(step(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link

        hotKey = HotKey { [weak self] in self?.callHer() }             // ⌃⌥K
        hideKey = HotKey(keyCode: UInt32(kVK_ANSI_H), number: 2) { [weak self] in self?.toggleHidden() }   // ⌃⌥H
        findKey = HotKey(keyCode: UInt32(kVK_ANSI_W), number: 3) { [weak self] in self?.whereIsShe() }     // ⌃⌥W
        toyKey = HotKey(keyCode: UInt32(kVK_ANSI_T), number: 4) { [weak self] in self?.toyMode.toggle() }  // ⌃⌥T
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

    func canFeed(_ meal: Meal) -> Bool { pendingMeal == nil && rules.canFeed(metrics, meal) }

    private var hasBowl: Bool { bowlPanel != nil && bowlFullPanel != nil }
    private var hasTray: Bool { trayPanel != nil && trayUsedPanel != nil }

    /// Put a meal in her bowl; she comes to eat it (or, with no bowl art, eats on the spot as before).
    func feed(_ meal: Meal) {
        guard canFeed(meal) else { return }
        lastInteraction = Date()
        if hasBowl {
            pendingMeal = meal
            portions = Set([Household.kici] + residents.cats.keys)          // a portion for each of them out here
            for n in household.residents where residents.cats[n] == nil {   // ... and the rest are fed where they are
                if var m = household.metrics[n] { _ = rules.feed(&m, meal, now: Date()); household.metrics[n] = m }
            }
            brain.wake(now: Date())
            for c in residents.cats.values { c.brain.wake(now: Date()) }
            refreshCareProps()
            return
        }
        eat(meal, atBowl: false)
    }

    /// She actually eats: the rules apply now.
    private func eat(_ meal: Meal, atBowl: Bool) {
        var m = metrics
        let r = rules.feed(&m, meal, now: Date())
        guard case .fed(let events) = r else { return }
        metrics = m
        brain.wake(now: Date())
        brain.fedNow()
        if !atBowl { brain.play("eat", for: 3.0, now: Date()) }
        for i in 0..<3 {
            particles.emit(.sparkle, at: headPoint(dy: -10).applying(.init(translationX: CGFloat(i * 14 - 14), y: 0)),
                           rise: 26, duration: 0.9)
        }
        handle(events)
        save()
    }

    var treatsLeft: Int { rules.treatsLeft(metrics) }

    /// A treat: she sits up and begs, then eats. Up to 3 a day; after that each counts as half a meal.
    /// A flavoured treat from the shop. The one she fancies today is worth a lot more.
    func giveTreat(flavour: String) {
        guard economy.use("treat_" + flavour) else { return }
        let fancied = flavour == economy.craving
        giveTreat()
        if fancied {
            metrics.engagement = min(1, metrics.engagement + 0.12)
            for i in 0..<3 { particles.emit(.heart, at: headPoint(dx: CGFloat(i * 14 - 14)), rise: 44, duration: 1.2) }
        }
    }

    /// A pinch of catnip at her feet.
    func giveCatnip() {
        defer { keep("catnip", sticker: "catnip") }
        guard economy.use("catnip") else { return }
        lastInteraction = Date()
        // it wears off with use (and comes back with a rest); stronger in the snow, weaker in the heat
        let fresh = toyFreshness["catnip"] ?? 1
        toyFreshness["catnip"] = max(0.2, fresh - 0.3)
        let weather = clock.weather == .snow ? 1.4 : clock.weather == .heat ? 0.6 : 1.0
        let at = CGPoint(x: clampFloorX(shown.x + (facingRight ? 40 : -40)), y: world.screen.minY)
        showBehindHer(catnipPanel, at: at)
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in self?.catnipPanel?.hide() }
        brain.catnip(strength: min(1, fresh * weather), now: Date())
    }

    /// The sun lamp: ten minutes of sunbeam whatever the weather.
    func useSunLamp() {
        guard economy.use("sunlamp") else { return }
        sunLampUntil = Date().addingTimeInterval(600)
    }

    /// The paper bag, out on the floor or put away.
    func toggleBag() {
        guard economy.owns("bag") else { return }
        lastInteraction = Date()
        bagOn.toggle()
        if bagOn {
            let s = world.screen
            bagX = s.minX + s.width * CGFloat(Double.random(in: 0.3...0.7))
            showBehindHer(bagPanel, at: CGPoint(x: bagX, y: s.minY))
        } else { bagPanel?.hide() }
    }

    /// Sulk length for an absence: nothing under eight hours, then a few minutes, more for a proud cat.
    private func holdGrudgeIfAway(_ away: TimeInterval) {
        guard away >= 8 * 3600 else { return }
        let minutes = min(10, 2 + away / (8 * 3600)) * (0.4 + 1.2 * mind.trait("pride"))
        brain.grudge(minutes: minutes, now: Date())
    }

    func giveTreat() {
        lastInteraction = Date()
        keep("treat")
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
        // asleep: the first call gets one eye; call again and she gets up (and isn't pleased)
        guard brain.callWhileNapping(now: Date()) else { return }
        let ignore = metrics.engagement < 0.3 && Double.random(in: 0...1) < 0.5
        let delay = (1 - mind.trait("obedience")) * 4 * (1 - 0.5 * metrics.engagement)
        brain.call(to: NSEvent.mouseLocation, ignore: ignore, eager: metrics.engagement >= 0.7, delay: delay, now: Date())
    }

    /// The toys you buy in the shop (the ball and the box are free).
    func owns(_ id: String) -> Bool { economy.owns(id) }

    func toggleLaser() {
        if !laserOn && !owns("laser") { return }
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
        guard owns("feather") else { return }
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
        if !postOn && !owns("post") { return }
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
        if postPanel?.isShown != true { postPanel?.move(to: CGPoint(x: cx, y: s.minY)) }    // (once out, placeToysFrame moves it)
        if !wasShown { panel.orderFrontRegardless() }      // she stands in front of it
    }

    // MARK: - rev 14: the mirror, tricks, bedtime, photos

    // MARK: - rev 16: the basket menu

    private func putInBasket() {
        lastInteraction = Date()
        brain.putInBasket(at: basket.seat, now: Date())
        basket.bump()
        basket.order(around: panel)
        basketActivity = Date()
        openBrain()                                                  // the menu: her Brain view
        // clicking anywhere else (in another app) closes it
        if clickAway == nil {
            clickAway = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                guard let self, self.brain.isInBasket else { return }
                if !self.basket.dropRect.contains(NSEvent.mouseLocation) { self.closeBasketMenu() }
            }
        }
    }

    /// Close the basket menu: she hops out, the Brain view closes, the basket swings away.
    func closeBasketMenu() {
        brain.hopOutOfBasket(now: Date())
        basketClosed()
    }

    private func basketClosed() {
        // (she hopped out because you'd just put food out: leave the menu open for you)
        if brainWindow.isShown && !brain.leftBasketForFood { brainWindow.close() }
        if let m = clickAway { NSEvent.removeMonitor(m); clickAway = nil }
        if !(lastOut?.held ?? false) { basket.swingAway(after: 0.8) }
    }

    /// Once a frame: the swing, her seat in it, and the ways it closes.
    private func basketTick(dt: Double) {
        basket.update(dt: dt)
        let inBasket = brain.isInBasket
        basket.seatLift = mind.stage == .kitten ? 10 : 0
        if inBasket {
            brain.basketMoved(to: basket.seat)
            basket.order(around: panel)
            let m = NSEvent.mouseLocation, b = basket.basketFrame
            if hypot(m.x - b.midX, m.y - b.midY) < 160 || brainWindow.frame.contains(m) { basketActivity = Date() }
            // left alone long enough, she gets bored and hops out
            if basketIdleMinutes > 0, Date().timeIntervalSince(basketActivity) > basketIdleMinutes * 60 { closeBasketMenu() }
        } else if wasInBasket {
            basketClosed()                                           // lifted out (or out on her own)
        }
        wasInBasket = inBasket
    }

    // MARK: - rev 19: the quirks, frame by frame

    var clawsLong: Bool { Date().timeIntervalSince(lastTrim) > 4 * 86400 }
    func trimClaws() { lastTrim = Date(); settings.set(lastTrim, forKey: "lastTrim"); keep("claws"); brain.play("happy", for: 1.0, now: Date()) }
    func giveBath() {
        guard economy.use("shampoo") else { return }
        economyDirty = true
        brain.bath(now: Date())
    }

    private func quirksFrame(_ out: BrainOutput, dt: Double, now: Date) {
        let m = NSEvent.mouseLocation
        if hypot(m.x - lastMouse.x, m.y - lastMouse.y) > 1 { mouseMovedAt = now; lastMouse = m }
        // a chin scratch: the pointer just under her chin, moving a little
        let head = headPoint()
        let chin = CGPoint(x: head.x + (out.facingRight ? 8 : -8), y: head.y - 24)
        if now.timeIntervalSince(mouseMovedAt) < 0.6, hypot(m.x - chin.x, m.y - chin.y) < 22, !view.isDragging {
            brain.chinScratch(now: now)
            chinClock += dt
            if chinClock > 0.8 { chinClock = 0; particles.emit(.purr, at: headPoint(dx: -18, dy: -20), rise: 10, duration: 0.7); metrics.engagement = min(1, metrics.engagement + 0.003) }
        }
        // the keyboard walk: letters where she treads
        if brain.isKeyboardWalking && out.moving {
            letterClock += dt
            if letterClock > 0.32 {
                letterClock = 0
                let keys = "asdfjkl;ghqwertyuiopzxcvbnm"
                particles.emitText(String(keys.randomElement()!), at: CGPoint(x: anchorPoint.x + CGFloat.random(in: -10...10), y: anchorPoint.y + 4),
                                   bubble: false, rise: 18, duration: 1.2, size: 12)
            }
        }
        // snoring: a little nose bubble in a long nap
        if out.state == .napping, mind.isOn("snore"), let since = napStartedAt, now.timeIntervalSince(since) > 45 {
            snoreClock += dt
            if snoreClock > 4.5 { snoreClock = 0; particles.emitText("○", at: headPoint(dx: out.facingRight ? 14 : -14, dy: -6), bubble: false, rise: 8, duration: 2.0, size: 10) }
        }
        if out.state == .napping { if napStartedAt == nil { napStartedAt = now } } else { napStartedAt = nil }
        // paw prints across the floor (wet weather, wet paws)
        if mind.isOn("pawprints"), out.moving, out.perchWindowID == nil, abs(out.position.y - world.screen.minY) < 3,
           clock.weather == .rain || clock.weather == .snow || clock.weather == .storm || brain.isWet {
            printClock += dt
            if printClock > 0.22 { printClock = 0; prints?.step(at: CGPoint(x: out.position.x, y: world.screen.minY), screen: world.screen, snow: clock.weather == .snow) }
        }
        prints?.tick()
    }
    private var napStartedAt: Date?
    /// Her paws (the anchor), on screen.
    private var anchorPoint: CGPoint { lastOut?.position ?? shown }

    /// Once a second: the call, typing, the notch.
    private func quirksSecond(now: Date) {
        if input.micInUse {
            if micSince == nil { micSince = now }
            if now.timeIntervalSince(micSince!) > 20, !photobombDone, let a = world.active { photobombDone = true; brain.photobomb(window: a.id, now: now) }
        } else { micSince = nil; photobombDone = false }
        if let s = typingSince {
            let typing = now.timeIntervalSince(s)
            if typing > 15 * 60, now >= nextKeyWalkAt { nextKeyWalkAt = now.addingTimeInterval(45 * 60); brain.keyboardWalk(now: now) }
            if typing > 120, now >= nextLapAt, mind.trait("affection") >= 0.55, let a = world.active {
                nextLapAt = now.addingTimeInterval(40 * 60); brain.lapTime(window: a.id, now: now)
            }
        }
        if now >= nextNotchAt, let n = InputWatcher.notch, lastOut?.state != .napping, !brain.isInBasket {
            nextNotchAt = now.addingTimeInterval(Double.random(in: 2700...5400))
            brain.visitNotch(n, now: now)
        }
    }

    // MARK: - rev 19: the treat hunt, "where's kici?"

    /// Hide a treat somewhere (a window top or the floor, away from her) for her to sniff out.
    func hideTreat() {
        lastInteraction = Date()
        let s = world.screen
        let o = lastOut?.position ?? shown
        let tops = world.windows.filter { !SurfaceMap.isFurniture($0.id) && $0.frame.maxY < s.maxY - 100 && $0.frame.maxY > s.minY + 40 }
        var p = CGPoint(x: o.x < s.midX ? CGFloat.random(in: s.midX...(s.maxX - 60)) : CGFloat.random(in: (s.minX + 60)...s.midX), y: s.minY)
        if let w = tops.randomElement(), Bool.random() { p = CGPoint(x: CGFloat.random(in: (w.frame.minX + 30)...(w.frame.maxX - 30)), y: w.frame.maxY) }
        hiddenTreat = p
        treatPanel?.show(at: p)
    }
    /// ⌃⌥W: a ring where she is.
    func whereIsShe() { ring?.ping(at: headPoint()) }

    // MARK: - rev 19: what she's wearing

    func wear(_ id: String) {
        if ["hat", "bow"].contains(id) { wearHead = wearHead == id ? nil : id } else { wearNeck = wearNeck == id ? nil : id }
        dressedKey = ""
    }
    private var dressedKey = ""
    /// Put her things on her, for this frame: at her head and neck, tilted with her head.
    private func dress(sheet: SpriteSheet, frame f: Int, facingRight right: Bool) {
        let head = isBirthdayParty ? "partyhat" : wearHead
        let items: [(CALayer, String?, [CGPoint]?, Bool)] = [(view.headWear, head, sheet.head, true), (view.neckWear, wearNeck, sheet.neck, false)]
        let size = spritePt
        let k: CGFloat = mind.stage == .kitten ? 0.75 : 1
        for (layer, id, pts, isHead) in items {
            guard let id, let pts, f < pts.count, let (img, meta) = library.prop(id) else { layer.isHidden = true; continue }
            let px = pts[f], fp = CGFloat(sheet.framePx)
            var x = px.x / fp * size - sheet.anchor.x * size
            let y = px.y / fp * size - sheet.anchor.y * size
            if !right { x = -x }
            let w = CGFloat(Double(img.width) / library.manifest.scale) * k
            if layer.contents as AnyObject? !== img { layer.contents = img }
            layer.bounds = CGRect(x: 0, y: 0, width: w, height: w)
            layer.anchorPoint = CGPoint(x: meta.anchor[0], y: meta.anchor[1])
            layer.position = CGPoint(x: x, y: y)
            let deg = isHead ? (sheet.angle.flatMap { f < $0.count ? $0[f] : nil } ?? 0) : 0
            var t = CATransform3DMakeRotation(CGFloat(deg) * .pi / 180 * (right ? 1 : -1), 0, 0, 1)
            if !right { t = CATransform3DScale(t, -1, 1, 1) }
            layer.transform = t
            layer.isHidden = false
        }
    }

    // MARK: - rev 20: toys on any surface, tossed away

    /// Where a toy's ground point is now: up on the window it was put on (which may have moved), or the floor.
    private func ground(_ key: String, x: CGFloat) -> CGPoint {
        if let pl = placedOn[key], let r = world.frames[SurfaceMap.window(of: pl.sid)] {
            return CGPoint(x: r.minX + pl.offset, y: SurfaceMap.isLedge(pl.sid) ? r.minY : r.maxY)
        }
        placedOn[key] = nil
        return CGPoint(x: x, y: world.screen.minY)
    }
    /// Let go at `p`: it lands on whatever's under it (a window top, a ledge, the floor). Returns its x.
    private func dropProp(_ key: String, at p: CGPoint, floorOnly: Bool = false) -> CGFloat {
        let map = SurfaceMap(world: world, tuning: NavTuning())
        if !floorOnly, let s = map.landing(x: p.x, from: p.y + 12, to: world.screen.minY), s.windowID != 0,
           !SurfaceMap.isFurniture(s.windowID), let r = map.rects[s.windowID] {
            let x = min(max(p.x, s.x0 + 22), s.x1 - 22)
            placedOn[key] = (s.windowID, x - r.minX)
            return x
        }
        placedOn[key] = nil
        return clampFloorX(p.x)
    }
    /// Thrown off the screen: let go right at its edge (or beyond it) moving outward. Anything else lands.
    private func tossedOff(_ v: CGVector, at p: CGPoint) -> Bool {
        brain.throwsAway(at: p, velocity: v, screen: world.screen)
    }
    /// Drag it anywhere (it follows your pointer); let go and it lands; toss it off the screen and it's put away.
    private func makePlaceable(_ p: PoopPanel?, _ key: String, set: @escaping (CGFloat) -> Void, putAway: @escaping () -> Void) {
        p?.onDrag = { [weak p] pt in p?.move(to: pt) }
        p?.onThrow = { [weak self, weak p] v in
            guard let self else { return }
            let m = NSEvent.mouseLocation
            if self.tossedOff(v, at: m) {
                self.placedOn[key] = nil
                if let p { p.flyOff(v) { putAway() } } else { putAway() }
                return
            }
            let x = self.dropProp(key, at: m)
            set(x)
            p?.fall(to: self.ground(key, x: x))                               // down it drops, onto whatever's below
        }
    }
    /// Once a frame: toys up on windows go where their windows go; tell her where they all are.
    private func placeToysFrame() {
        let want = toyMode || NSEvent.modifierFlags.contains(.option) || PoopPanel.dragging
        if want != PoopPanel.interactive { PoopPanel.interactive = want }
        world.surfaceOf = placedOn.mapValues(\.sid)
        guard !PoopPanel.dragging else { return }
        func put(_ p: PoopPanel?, _ g: CGPoint) { if p?.isFalling == false { p?.move(to: g) } }
        if postOn, let x = postX { let g = ground("post", x: x); put(postPanel, g); world.post = g.x }
        if mirrorOn, let x = mirrorX { let g = ground("mirror", x: x); put(mirrorPanel, g); world.mirror = g.x }
        if let x = boxX { let g = ground("box", x: x); put(boxPanel, g); world.box = g.x }
        if bagOn { let g = ground("bag", x: bagX); put(bagPanel, g); world.bag = g.x }
        var props = world.props
        for (k, x) in homeProps.placed { props[k] = ground(k, x: x).x }
        world.props = props
        homeProps.refresh()
    }

    // MARK: - rev 19: her home

    /// Owned home things that live on the floor (and the hammock).
    var homeItems: [String] { HomeProps.floorItems.filter { owns($0) } + (owns("hammock") ? ["hammock"] : []) }
    func isOut(_ id: String) -> Bool { homeProps.isOut(id) }
    func toggleHome(_ id: String) {
        lastInteraction = Date()
        homeProps.toggle(id, screen: world.screen, near: (lastOut?.position.x ?? shown.x) + 120)
        if id == "plant", settings.object(forKey: "plantSince") == nil { settings.set(Date(), forKey: "plantSince") }
        homeVersion += 1
    }
    func visitHome(_ id: String) { brain.visitNow(id, now: Date()) }
    func giveBall(kind: String) { lastInteraction = Date(); brain.giveBall(now: Date(), kind: kind) }
    func toggleBubbles() {
        if !bubblesOn && economy.uses("bubbles") <= 0 && !economy.everythingUnlocked { return }
        bubblesOn.toggle()
        if bubblesOn { _ = economy.use("bubbles"); economyDirty = true; bubbleCatcher?.show() } else { bubbleCatcher?.hide() }
    }
    private func homeClicked(_ id: String) {
        lastInteraction = Date()
        switch id {
        case "trash" where homeProps.trashDown:
            homeProps.trashDown = false; earn(.cleanedUp)
        case "windup":
            guard windup == nil, economy.use("windup") || economy.everythingUnlocked, let x = homeProps.placed["windup"] else { return }
            economyDirty = true
            windup = (CGPoint(x: x, y: world.screen.minY), Bool.random() ? 150 : -150, Date().addingTimeInterval(7))
        default:
            brain.visitNow(id, now: Date())
        }
    }

    private func homeFrame(dt: Double, now: Date) {
        let s = world.screen
        homeProps.plantStage = settings.object(forKey: "plantSince").map { d in
            let days = now.timeIntervalSince(d as? Date ?? now) / 86400
            return days < 2 ? 1 : days < 5 ? 2 : 3 } ?? 1
        homeProps.tick(dt: dt)
        floatField.tick(dt: dt, floor: s.minY)
        var props = homeProps.placed
        if isBirthdayParty { props["cake"] = (lastOut?.position.x ?? s.midX) + 90 }
        world.props = props
        world.blanketBump = homeProps.blanketBump(mouse: NSEvent.mouseLocation)
        world.bubbles = floatField.points
        // the wind-up mouse, scuttling
        if var w = windup {
            w.p.x += w.vx * CGFloat(dt)
            if w.p.x < s.minX + 30 || w.p.x > s.maxX - 30 || Double.random(in: 0...1) < 0.01 { w.vx = -w.vx }
            if now >= w.until { windup = nil; homeProps.put("windup", at: w.p.x) } else { windup = w; homeProps.put("windup", at: w.p.x) }
        }
        world.windup = windup?.p
        // the hammock, slung under a window (her favourite, or the biggest one off the floor)
        if homeProps.isOut("hammock"), let w = world.windows.filter({ !SurfaceMap.isFurniture($0.id) && $0.frame.minY > s.minY + 90 && $0.frame.minY < s.maxY - 120 })
            .max(by: { ($0.id == world.favouriteWindowID ? 1e9 : $0.frame.width) < ($1.id == world.favouriteWindowID ? 1e9 : $1.frame.width) }) {
            let top = CGPoint(x: w.frame.midX, y: w.frame.minY)
            world.hammock = (w.id, CGPoint(x: top.x, y: top.y - 26))
            hammockPanel?.move(to: top); if hammockPanel?.isShown == false { hammockPanel?.show(at: top) }
        } else { world.hammock = nil; if hammockPanel?.isShown == true { hammockPanel?.hide() } }
        // the bird feeder, outside her window
        if owns("birdfeeder"), let sky = skyPanel, sky.isUp {
            let hook = CGPoint(x: sky.x + 70, y: s.minY + 190)
            feederPanel?.move(to: hook); if feederPanel?.isShown == false { feederPanel?.show(at: hook) }
            birds.tuning.spawnEvery = 120...300
        } else if feederPanel?.isShown == true { feederPanel?.hide(); birds.tuning.spawnEvery = 240...600 }
        // an ice cube, now and then, when it's hot
        if clock.weather == .heat, now >= nextIceAt, lastOut?.ball == nil, mind.isOn("ice") {
            nextIceAt = now.addingTimeInterval(1500); brain.giveBall(now: now, kind: "ice")
        }
        // fur tufts where she slept
        let napping = lastOut?.state == .napping
        if wasNapping && !napping, mind.isOn("shedding"), tufts.count < 6, Double.random(in: 0...1) < 0.3, let o = lastOut,
           let t = PoopPanel(library: library, prop: "tuft") {
            t.onClear = { [weak self, weak t] in self?.tufts.removeAll { $0 === t } }
            t.show(at: CGPoint(x: o.position.x + CGFloat.random(in: -14...14), y: o.position.y))
            tufts.append(t)
        }
        wasNapping = napping
        kittensFrame(dt: dt, now: now)
        if wearNeck == "collar", let o = lastOut, o.moving, o.anim == "run" || o.anim == "qtailrun" {
            jingleClock += dt
            if jingleClock > 0.55 { jingleClock = 0; particles.emit(.note, at: headPoint(dx: o.facingRight ? 8 : -8, dy: -26), rise: 10, duration: 0.6, startScale: 0.4, endScale: 0.6) }
        }
    }

    /// Kittens in tow: the cats you can play as (or her best friends), as kittens, trotting after her.
    func kittensNow() {
        let names = playableCats.filter { $0 != "kici" && $0 != activeCat }
            + mind.friendships.filter { $0.value >= 0.9 && GuestCat.named($0.key) != nil }.map(\.key)
        let picks = Array(Set(names)).shuffled().prefix(2).compactMap { GuestCat.named($0) }
        guard !picks.isEmpty else { return }
        for k in kittens { k.panel.close() }
        kittens = picks.enumerated().map { i, g in
            let p = CritterPanel(library: library, art: art, spritePt: spritePt * 0.8)
            p.show()
            return (p, g, 0.7 + Double(i) * 0.6)
        }
        panel.orderFrontRegardless()
        kittensUntil = Date().addingTimeInterval(Double.random(in: 60...100))
    }
    private func kittensFrame(dt: Double, now: Date) {
        guard let o = lastOut else { return }
        let t = now.timeIntervalSince1970
        trail.append((t, o.position, o.facingRight, o.moving))
        trail.removeAll { t - $0.t > 3 }
        if kittensUntil == nil, now >= nextKittensAt, mind.isOn("kittens") {
            nextKittensAt = now.addingTimeInterval(Double.random(in: 1800...3600))
            kittensNow()
        }
        if let u = kittensUntil, now >= u { for k in kittens { k.panel.close() }; kittens = []; kittensUntil = nil; return }
        let friendClose = lastVisitor.map { abs($0.x - o.position.x) < 120 } ?? false
        for (i, k) in kittens.enumerated() {
            let s = trail.last { t - $0.t >= k.delay } ?? trail.first!
            let behind: CGFloat = (s.right ? -1 : 1) * CGFloat(22 + i * 18)
            let anim = s.moving ? "run" : (friendClose ? "groom" : (i == 0 ? "sit" : "rest"))
            k.panel.update(kind: "", anim: anim, position: CGPoint(x: s.p.x + behind, y: s.p.y), facingRight: s.right,
                           clipBelow: nil, dt: dt, variant: "visitor", rate: 1.2, guest: k.guest, age: .kitten)
        }
    }

    /// "23:30" for 23.5 (past 24 wraps to the small hours).
    static func clockLabel(_ h: Double) -> String {
        let t = h.truncatingRemainder(dividingBy: 24)
        return String(format: "%02d:%02d", Int(t), Int((t - floor(t)) * 60 + 0.5))
    }

    /// The glass in the mirror prop, as fractions of the prop's square (from its bottom-left).
    static let mirrorGlass = CGRect(x: 152.0 / 384, y: 64.0 / 384, width: 80.0 / 384, height: 137.6 / 384)

    /// Her reflection fills most of the glass (the sprite frame has room round her).
    private var mirrorReflectionSize: CGFloat {
        guard let (img, _) = library.prop("mirror") else { return 60 }
        return CGFloat(Double(img.width) / library.manifest.scale) * Self.mirrorGlass.height * 1.15
    }

    func toggleMirror() {
        if !mirrorOn && !owns("mirror") { return }
        lastInteraction = Date()
        mirrorOn.toggle()
        settings.set(mirrorOn, forKey: "mirrorOn")
        if mirrorOn { moveMirror(to: mirrorX ?? world.screen.minX + world.screen.width * 0.7) } else { mirrorPanel?.hide() }
    }

    private func moveMirror(to x: CGFloat) {
        guard mirrorOn else { return }
        let s = world.screen
        let cx = min(max(x, s.minX + 50), s.maxX - 50)
        mirrorX = cx
        settings.set(Double(cx), forKey: "mirrorX")
        let wasShown = mirrorPanel?.isShown ?? false
        if mirrorPanel?.isShown != true { mirrorPanel?.move(to: CGPoint(x: cx, y: s.minY)) }
        if !wasShown { panel.orderFrontRegardless() }
    }

    /// Her reflection, while she's near the mirror.
    private func updateReflection(_ out: BrainOutput) {
        guard mirrorOn, let mx = mirrorX, let p = mirrorPanel, p.isShown else { return }
        let near = out.perchWindowID == nil && abs(out.position.y - world.screen.minY) < 30 && abs(out.position.x - mx) < 170
        guard near, let sheet else { p.setReflection(contents: nil, rect: .zero, anchor: .zero, size: 0, dx: 0, facingRight: true); return }
        p.setReflection(contents: sheet.image, rect: sheet.contentsRect(max(frame, 0)), anchor: sheet.anchor,
                        size: mirrorReflectionSize, dx: (mx - out.position.x) * 0.12, facingRight: out.facingRight)
    }

    /// Clicker training: a two-minute lesson. Click her when she does it.
    func teach(_ trick: String) {
        lastInteraction = Date()
        brain.startTraining(trick, now: Date())
        lessonTrick = trick
    }
    func endLesson() { brain.stopTraining(); lessonTrick = nil }
    func ask(_ trick: String) { lastInteraction = Date(); brain.askTrick(trick, now: Date()) }
    func trickProgress(_ t: String) -> Double { brain.trickProgress(t) }
    func knowsTrick(_ t: String) -> Bool { mind.knows("trick_" + t) }

    /// The photo booth. `candid`: one she takes herself (a moment worth keeping), at most one a day.
    func takePhoto(candid: Bool = false) {
        guard let sheet, let out = lastOut, let full = sheet.image.cropping(to: {
            let r = sheet.contentsRect(max(frame, 0))
            return CGRect(x: r.minX * CGFloat(sheet.image.width), y: r.minY * CGFloat(sheet.image.height),
                          width: r.width * CGFloat(sheet.image.width), height: r.height * CGFloat(sheet.image.height))
        }()) else { return }
        if candid {
            let day = ISO8601DateFormatter.string(from: Date(), timeZone: .current, formatOptions: [.withFullDate])
            guard candidPhotos, day != lastCandidDay else { return }
            lastCandidDay = day; settings.set(day, forKey: "lastCandidDay")
        }
        let url = PhotoBooth.take(frame: full, facingRight: out.facingRight, name: activeCat,
                                  age: "age \(mind.age) · \(mind.stage.rawValue)", notes: photoNotes(),
                                  doing: PhotoBooth.caption(anim: out.anim, state: out.state), night: clock.night,
                                  palette: (library.palette.line, library.palette.line), toClipboard: !candid)
        lastPhoto = url
        keep("photo", sticker: "photo")
        if !candid { particles.emit(.sparkle, at: headPoint(dy: 6), rise: 20, duration: 0.8) }
    }
    // MARK: - portraits (the Brain window)

    private var portraitCache: [String: NSImage] = [:]
    private static func frameImage(_ s: SpriteSheet, _ i: Int) -> NSImage? {
        let r = s.contentsRect(i)
        let px = CGRect(x: r.minX * CGFloat(s.image.width), y: r.minY * CGFloat(s.image.height),
                        width: r.width * CGFloat(s.image.width), height: r.height * CGFloat(s.image.height))
        guard let c = s.image.cropping(to: px) else { return nil }
        return NSImage(cgImage: c, size: CGSize(width: c.width / 2, height: c.height / 2))
    }
    /// Her, sitting, as she looks now.
    func portrait() -> NSImage? {
        let variant = lastOut?.variant ?? "normal"
        let key = "\(activeCat)#\(variant)#\(mind.stage)"
        if let p = portraitCache[key] { return p }
        let s: SpriteSheet? = activeCat == "kici" ? library.sheet("sit", variant: variant)
            : GuestCat.named(activeCat).flatMap { library.guestSheet("sit", guest: $0, age: mind.stage) }
        let img = s.flatMap { Self.frameImage($0, 0) }
        portraitCache[key] = img
        return img
    }
    /// A guest cat, sitting.
    func guestPortrait(_ name: String) -> NSImage? {
        if let p = portraitCache["guest#" + name] { return p }
        let img = GuestCat.named(name).flatMap { library.guestSheet("sit", guest: $0, age: .adult) }.flatMap { Self.frameImage($0, 0) }
        portraitCache["guest#" + name] = img
        return img
    }

    /// For the photo card: a couple of the most telling things about her, right now.
    private func photoNotes() -> [String] {
        var n: [String] = []
        if let t = Tricks.all.last(where: { mind.knows("trick_" + $0.id) }) { n.append("knows \(t.name.lowercased())") }
        if let best = mind.friendships.filter({ $0.value >= 0.7 && GuestCat.named($0.key) != nil }).max(by: { $0.value < $1.value }) { n.append("best friends with \(best.key)") }
        if let t = favouriteToy { n.append("loves the \((PetController.toyNames[t] ?? t).lowercased())") }
        if mind.knows("vacuumRider") { n.append("rides the vacuum") }
        if let s = favouriteSpot { n.append("naps on \(s)") }
        if mind.knows("mirror") { n.append("unimpressed by mirrors") }
        if mind.knows("fetcher") { n.append("plays fetch") }
        if n.isEmpty { n.append(mind.stage == .kitten ? "still finding her paws" : "her own cat") }
        return Array(n.prefix(2))
    }

    /// The Treats tab in the shop: just looking makes her lick her lips.
    func treatsShown() { brain.lickLips(now: Date()) }

    /// The newest photos in the album (Pictures/kici).
    func albumPhotos(limit: Int = 12) -> [URL] {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(at: PhotoBooth.folder, includingPropertiesForKeys: [.contentModificationDateKey]) else { return [] }
        return urls.filter { $0.pathExtension.lowercased() == "png" }
            .sorted { (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                    > (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast }
            .prefix(limit).map { $0 }
    }
    private var thumbCache: [URL: NSImage] = [:]
    func albumThumb(_ url: URL) -> NSImage? {
        if let t = thumbCache[url] { return t }
        guard let img = NSImage(contentsOf: url) else { return nil }
        let t = NSImage(size: CGSize(width: 120, height: 160))
        t.lockFocus(); img.draw(in: CGRect(x: 0, y: 0, width: 120, height: 160)); t.unlockFocus()
        thumbCache[url] = t
        return t
    }

    func openAlbum() {
        try? FileManager.default.createDirectory(at: PhotoBooth.folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(PhotoBooth.folder)
    }

    private var pastBedtime: Bool {
        if let f = fakeBedtime { return f }
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
        let h = Double(c.hour ?? 0) + Double(c.minute ?? 0) / 60
        let bed = bedtimeHour.truncatingRemainder(dividingBy: 24)          // (26 = 2 am)
        return bedtimeHour >= 24 ? (h >= bed && h < 5) : (h >= bed || h < 5)
    }

    /// A toy mouse at her feet, to throw for her (drag it and let go).
    func giveToy() { guard owns("toymouse") else { return }; lastInteraction = Date(); brain.giveToy(now: Date()) }

    // MARK: - "now" buttons for the things that happen on their own

    func mouseNow() { mice.spawnSoon() }
    func birdNow() { birds.spawnSoon() }
    func vacuumNow() { vacuum.spawnSoon() }
    func giftNow() { brain.forceGift(now: Date()) }
    func hideNow() { brain.startHiding(now: Date()) }
    func breakNow() { brain.breakReminder(now: Date()) }
    func zoomiesNow() { brain.startZoomies(now: Date()) }
    func knockNow() { brain.knockSomethingOffSoon(now: Date()) }
    func visitorNow() { summon() }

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
        if !brushOn && !owns("brush") { return }
        lastInteraction = Date()
        brushOn.toggle()
        if brushOn { laserOn = false; laserDot = false; laserToy?.hide(); clickCatcher?.hide(); featherOff(); brushToy?.show(); brushSessionStart = nil } else { brushToy?.hide() }
        refreshToyButton()
    }

    func scoop() {
        guard metrics.pendingPoop || metrics.litterCount > 0 || metrics.protestPile else { return }
        earn(.scooped)
        rules.clearPoop(&metrics)
        poop?.hide()
        brain.litterCleaned(now: Date())
        refreshCareProps()
        save()
    }

    // MARK: - bowl and litter tray

    private func clampFloorX(_ x: CGFloat) -> CGFloat { min(max(x, world.screen.minX + 40), world.screen.maxX - 40) }

    private func moveBowl(to x: CGFloat) {
        bowlX = clampFloorX(x)
        settings.set(Double(bowlX), forKey: "bowlX")
        refreshCareProps()
    }

    private func moveTray(to x: CGFloat) {
        trayX = clampFloorX(x)
        settings.set(Double(trayX), forKey: "trayX")
        refreshCareProps()
    }

    /// Show the right bowl (empty / full) and tray (clean / used) where they've been put, behind her.
    private func refreshCareProps() {
        let floor = world.screen.minY
        if hasBowl {
            let full = pendingMeal != nil
            let (on, off) = full ? (bowlFullPanel, bowlPanel) : (bowlPanel, bowlFullPanel)
            off?.hide()
            // while she's eating at it, her eating pose has the bowl in it (sized for her): hide the prop
            if eatingAtBowl { on?.hide() } else { showBehindHer(on, at: CGPoint(x: bowlX, y: floor)) }
        }
        if hasTray {
            let used = metrics.litterCount > 0
            let (on, off) = used ? (trayUsedPanel, trayPanel) : (trayPanel, trayUsedPanel)
            off?.hide()
            showBehindHer(on, at: CGPoint(x: trayX, y: floor))
        }
    }

    /// Why she's cross with you (and won't purr), if she is.
    var crossReason: String? {
        if brain.isSulking { return "She's sulking" }
        if metrics.protestPile { return "She's left you a message by the litter tray" }
        if hasTray && PetRules.litterTooDirty(count: metrics.litterCount, finicky: mind.trait("finicky")) { return "Her litter tray needs scooping" }
        if metrics.hunger < 0.15 { return "She's very hungry" }
        if pendingMeal != nil && bowlRefused { return "She doesn't like where her bowl is" }
        return nil
    }
    private var bowlRefused = false

    // MARK: - the brain window's controls

    func setTrait(_ id: String, _ v: Double) { mind.setTrait(id, v) }
    func setLearned(_ id: String, _ on: Bool) { if on { mind.learn(id) } else { mind.learned[id] = nil } }
    func setFriendship(_ name: String, _ v: Double) {
        mind.friendships[name] = v <= 0 ? nil : min(1, v)
        if v >= 0.999 { economy.unlockPlayable(name); keepsakes.award("friend", now: Date()) }
    }

    // MARK: - fish (the shop's money)

    private func earn(_ e: Economy.Earn) { economy.earn(e) }
    func setFish(_ n: Int) { economy.setFish(n) }
    func setEverythingUnlocked(_ on: Bool) { economy.everythingUnlocked = on }
    @discardableResult func buy(_ id: String) -> Bool { economy.buy(id) }

    private func saveEconomy() {
        if testMode { economyDirty = false; keepsDirty = false; return }
        if let d = try? JSONEncoder().encode(economy) { settings.set(d, forKey: "economy") }
        if let d = try? JSONEncoder().encode(keepsakes) { settings.set(d, forKey: "keepsakes") }
        if let d = try? JSONEncoder().encode(household) { settings.set(d, forKey: "household") }
        economyDirty = false; keepsDirty = false
    }

    // MARK: - keepsakes

    /// Something happened worth keeping: a line in today's diary, a sticker if it's a first, and today's
    /// wish if that's what she wanted.
    func keep(_ what: String, sticker: String? = nil, wish: String? = nil, times: Int = 1) {
        let now = Date()
        keepsakes.note(what, now: now, times: times)
        if let st = sticker, keepsakes.award(st, now: now) {
            particles.emit(.sparkle, at: headPoint(dy: 14), rise: 30, duration: 1.2, startScale: 0.5, endScale: 1.3)
        }
        if let w = wish ?? Keepsakes.wishes.first(where: { $0.id == what })?.id, keepsakes.grant(w, now: now) {
            economy.setFish(economy.fish + Keepsakes.wishFish); economyDirty = true
            keepsakes.award("wish", now: now)
            for i in 0..<3 { particles.emit(.heart, at: headPoint(dx: CGFloat(i * 14 - 14)), rise: 44, duration: 1.2) }
        }
        keepsDirty = true; economyDirty = true
    }
    var todaysWish: Keepsakes.WishInfo? { keepsakes.wish.flatMap { w in Keepsakes.wishes.first { $0.id == w } } }

    // MARK: - rev 23: the household

    /// kici's familiarity with each guest is her friendship with it (kept in her mind, as always).
    func syncHousehold() {
        for (g, v) in mind.friendships where GuestCat.named(g) != nil {
            household.setFamiliarity(Household.kici, g, v)
            if let gm = guestMind(g) { household.introduce(Household.kici, mind, g, gm) }
        }
    }
    /// A cat's mind: kici's, a resident's, or a guest's (as it was born).
    func guestMind(_ name: String) -> Mind? {
        if name == Household.kici { return mind }
        if let m = household.minds[name] { return m }
        return GuestCat.named(name).map { Mind(born: $0.fullBirthTraits) }
    }
    /// Every cat she's met (the household first).
    var knownCats: [String] {
        household.everyone + mind.friendships.keys.filter { GuestCat.named($0) != nil && !household.lives($0) }.sorted()
    }
    /// Welcome home.
    func inviteToLive(_ name: String) {
        syncHousehold()
        guard let g = GuestCat.named(name) else { return }
        var m = Mind(born: g.fullBirthTraits)
        m.ageOverride = Mind.adultAt + 4                     // (a grown cat, not a kitten)
        if household.moveIn(name, mind: m) { keep("movedin"); householdDirty = true; economyDirty = true }
    }
    func setTrait(_ id: String, _ v: Double, of cat: String) {
        if cat == Household.kici { mind.setTrait(id, v) } else if household.minds[cat] != nil { household.minds[cat]!.setTrait(id, v); economyDirty = true }
    }
    func setVisibleLimit(_ n: Int) { household.visibleLimit = max(0, min(8, n)); economyDirty = true; residentsSecond(now: Date()) }

    /// The other cats who are out, as cat `me` sees them.
    private func othersFor(_ me: String) -> [OtherCat] {
        var out: [OtherCat] = []
        func add(_ n: String, _ o: BrainOutput?) {
            guard n != me, let o else { return }
            out.append(OtherCat(name: n, position: o.position, dominance: guestMind(n)?.trait("dominance") ?? 0.5,
                                myAffinity: household.affinity(me, toward: n) ?? 0, herAffinity: household.affinity(n, toward: me) ?? 0,
                                eating: o.anim == "eat", moving: o.moving))
        }
        add(Household.kici, lastOut)
        for c in residents.cats.values { add(c.name, c.last) }
        return out
    }

    /// What a housemate did: dinner, the tray, getting on (or not) with the others.
    private func residentEvents(_ n: String, _ evs: [BrainEvent]) {
        guard let c = residents.cats[n] else { return }
        for e in evs {
            switch e {
            case .mealEaten:
                if let meal = pendingMeal, portions.contains(n) {
                    var m = c.metrics; _ = rules.feed(&m, meal, now: Date()); c.metrics = m
                    portions.remove(n)
                    if portions.isEmpty { pendingMeal = nil; refreshCareProps() }
                }
            case .usedLitter(let protest, let at):
                if protest || !hasTray { poop?.show(at: at); metrics.protestPile = protest || metrics.protestPile }
                else { metrics.litterCount += 1 }                            // (one tray: it fills faster)
                dirty = true
            case .hissedAt(let o): catsQuarrel(n, o, c.panel.particles, c.panel.headPoint)
            case .groomedWith(let o): catsGetOn(n, o, c.panel.particles, c.panel.headPoint)
            default: break
            }
        }
    }
    private func catsQuarrel(_ a: String, _ b: String, _ fx: ParticleEmitter, _ at: CGPoint) {
        household.nudgeAffinity(a, toward: b, by: -0.05); household.nudgeAffinity(b, toward: a, by: -0.02)
        fx.emit(.vein, at: at, rise: 8, duration: 1.2); economyDirty = true
    }
    private func catsGetOn(_ a: String, _ b: String, _ fx: ParticleEmitter, _ at: CGPoint) {
        household.nudgeAffinity(a, toward: b, by: 0.03); household.nudgeAffinity(b, toward: a, by: 0.02)
        household.meet(a, b, by: 0.02)
        fx.emit(.heart, at: at, rise: 30, duration: 1.0); economyDirty = true
    }

    /// Petting one of the housemates.
    private func petResident(_ n: String) {
        guard let c = residents.cats[n] else { return }
        lastInteraction = Date()
        c.brain.wake(now: Date())
        c.brain.play("happy", for: 1.0, now: Date())
        c.metrics.engagement = min(1, c.metrics.engagement + PettingTracker.loveGain)
        c.panel.particles.emit(.heart, at: c.panel.headPoint, rise: 36, duration: 1.1)
    }

    /// Once a second: who's out, everyone gets hungry, and cats near each other get to know each other.
    private func residentsSecond(now: Date) {
        if now >= nextRotationAt, household.residents.count > household.visibleLimit, household.visibleLimit > 0 {
            nextRotationAt = now.addingTimeInterval(Double.random(in: 1500...2700))
            residents.writeBack(into: &household)
            let first = household.residents.removeFirst(); household.residents.append(first)     // someone else's turn
        }
        residents.sync(visible: household.visible, household: household, screen: world.screen)
        for c in residents.cats.values {
            var m = c.metrics
            let evs = rules.advance(&m, by: 1, now: now)
            c.metrics = m
            if evs.contains(.poopAppeared) {
                let dirtyTray = hasTray && PetRules.litterTooDirty(count: metrics.litterCount, finicky: c.brain.mind.trait("finicky"))
                c.brain.needLitter(protest: dirtyTray, now: now)
            }
        }
        // familiarity: time spent near each other (an adaptable cat warms up faster)
        var here: [(String, CGPoint)] = residents.positions.map { ($0.name, $0.p) }
        if let o = lastOut { here.append((Household.kici, o.position)) }
        if let v = lastVisitor { here.append((v.name, CGPoint(x: v.x, y: world.screen.minY))) }
        for i in here.indices { for j in here.indices where j > i {
            let (a, pa) = here[i], (b, pb) = here[j]
            guard hypot(pa.x - pb.x, pa.y - pb.y) < 220 else { continue }
            let k = 0.5 + ((guestMind(a)?.trait("adaptability") ?? 0.5) + (guestMind(b)?.trait("adaptability") ?? 0.5)) / 2
            household.meet(a, b, by: 0.0006 * k)
            if a == Household.kici || b == Household.kici {                 // (kici's side is her friendship)
                let g = a == Household.kici ? b : a
                if GuestCat.named(g) != nil { mind.friendships[g] = household.familiarity(a, b) }
            }
            if let ma = guestMind(a), let mb = guestMind(b) { household.introduce(a, ma, b, mb) }
        } }
        residents.writeBack(into: &household)
        economyDirty = true
    }

    /// Once a minute or so: today's wish, the graphs, her birthday, streak bookkeeping.
    private var lastKeepsTick = Date.distantPast
    private func keepsTick(now: Date) {
        guard now.timeIntervalSince(lastKeepsTick) >= 30 else { return }
        lastKeepsTick = now
        _ = keepsakes.todaysWish(now: now) { Int.random(in: 0..<$0) }
        keepsakes.sample(hunger: metrics.hunger, engagement: metrics.engagement, now: now)
        if (keepsakes.diary[Keepsakes.day(now)]?["playsec"] ?? 0) >= 300 { streakTick(played: true) }
        if keepsakes.isBirthday(now), keepsakes.lastBirthday != Calendar.current.component(.year, from: now) { celebrateBirthday() }
        keepsDirty = true
    }
    private func streakTick(fed: Bool = false, played: Bool = false) {
        let fish = keepsakes.tick(fed: fed, played: played, now: Date())
        if fish > 0 { economy.setFish(economy.fish + fish); economyDirty = true }
        if keepsakes.streak >= 7 { keepsakes.award("streak7", now: Date()) }
        if keepsakes.streak >= 30 { keepsakes.award("streak30", now: Date()) }
        keepsDirty = true
    }
    /// Her birthday: a party hat, a cake, and her best friend comes round.
    func celebrateBirthday() {
        keepsakes.lastBirthday = Calendar.current.component(.year, from: Date())
        keep("birthday", sticker: "birthday")
        birthdayUntil = Date().addingTimeInterval(4 * 3600)
        if let best = mind.friendships.filter({ GuestCat.named($0.key) != nil }).max(by: { $0.value < $1.value })?.key { summon(best) }
        for i in 0..<5 { particles.emit(.sparkle, at: headPoint(dx: CGFloat(i * 12 - 24), dy: 20), rise: 40, duration: 1.4) }
    }
    @Published private(set) var birthdayUntil: Date?
    var isBirthdayParty: Bool { birthdayUntil.map { Date() < $0 } ?? false }

    // MARK: - appearance

    func setLook(opacity: Double? = nil, outline: Double? = nil, inverted: Bool? = nil, fadeNear: Bool? = nil, hidden: Bool? = nil) {
        var l = look
        if let v = opacity { l.opacity = max(0.15, min(1, v)) }
        if let v = outline { l.outline = max(0, min(1, v)) }
        if let v = inverted { l.inverted = v }
        if let v = fadeNear { l.fadeNear = v }
        if let v = hidden { l.hidden = v }
        let artChanged = l.outline != look.outline || l.inverted != look.inverted
        look = l
        settings.set(l.opacity, forKey: "lookOpacity"); settings.set(l.outline, forKey: "lookOutline")
        settings.set(l.inverted, forKey: "lookInverted"); settings.set(l.fadeNear, forKey: "lookFadeNear")
        pushLook(reloadArt: artChanged)
    }

    func toggleHidden() { setLook(hidden: !look.hidden) }

    private func pushLook(reloadArt: Bool) {
        let a = Appearance.shared
        a.opacity = look.opacity; a.outline = look.outline; a.inverted = look.inverted
        a.fadeNearPointer = look.fadeNear; a.hidden = look.hidden
        a.apply(mouse: NSEvent.mouseLocation)
        guard reloadArt else { return }
        // throw the decoded art away; everything re-makes its pictures with the new look
        library.flush()
        sheetKey = ""
        for p in [poop, toyPanel, ballPanel, postPanel, mirrorPanel, boxPanel, bowlPanel, bowlFullPanel, trayPanel, trayUsedPanel,
                  bagPanel, catnipPanel, puddlePanel] + Array(knickPanels.values) { p?.reloadImage() }
        for p in critterPanels.values { p.forceReload() }
        visitorPanel?.forceReload()
        // and the code-drawn ones
        laserToy?.setImage(CursorToy.laserImage())
        brushToy?.setImage(CursorToy.brushImage(ink: library.palette.line))
        featherToy?.refresh(); bubble?.refresh(); skyPanel?.refresh(); kiosk?.reloadImages()
        art.rebuild()
    }

    // MARK: - test mode, and which cat you're playing

    /// Test mode: try any dial, age or purchase; nothing is saved, and it all goes back when you switch it off.
    func setTestMode(_ on: Bool) {
        guard on != testMode else { return }
        if on {
            save(); saveMind(); saveEconomy()
            testSnapshot = (mind, economy, metrics, activeCat)
            testCats = [:]
            testMode = true
        } else {
            testMode = false
            if let s = testSnapshot { mind = s.mind; economy = s.economy; metrics = s.metrics; activeCat = s.cat; sheetKey = "" }
            testSnapshot = nil
            testCats = [:]
            mindDirty = false; economyDirty = false
        }
    }

    /// Everyone you can play as: kici, and the guests she's best friends with.
    var playableCats: [String] { ["kici"] + GuestCat.roster.map(\.name).filter { economy.canPlay($0) } }

    /// Switch to another cat. Each has her own state and mind; a guest starts as a kitten with her nature fixed.
    func play(as name: String) {
        guard name != activeCat, economy.canPlay(name) else { return }
        save(); saveMind()
        // put the current cat away (in test mode, only in memory)
        if testMode { testCats[activeCat] = (metrics, mind) } else {
            if let d = try? JSONEncoder().encode(metrics) { settings.set(d, forKey: "cat.\(activeCat).metrics") }
            if let d = try? JSONEncoder().encode(mind) { settings.set(d, forKey: "cat.\(activeCat).mind") }
        }
        // and bring the other one out (newborn the first time)
        if testMode, let (m, mi) = testCats[name] { metrics = m; mind = mi }
        else {
            if let d = settings.data(forKey: "cat.\(name).metrics"), let m = try? JSONDecoder().decode(PetMetrics.self, from: d) { metrics = m }
            else { var m = PetMetrics(); rules.rollover(&m, now: Date()); metrics = m }
            if let d = settings.data(forKey: "cat.\(name).mind"), let m = try? JSONDecoder().decode(Mind.self, from: d) { mind = m }
            else if let g = GuestCat.named(name) { var m = Mind(born: g.birthTraits); m.learn("habit_" + name); mind = m }
            else { mind = Mind() }
        }
        activeCat = name
        if !testMode { settings.set(name, forKey: "activeCat") }
        sheetKey = ""                                       // her strips need recolouring
        save(); saveMind()
    }

    // MARK: - the shop

    var shopState: String { !shopOpen ? "closed" : shopWindow.isShown ? "browsing" : brain.isAtShop ? "arrived" : "open" }

    /// The kiosk comes up from below the screen and assembles itself; the shopkeeper pops up behind it.
    func openShop() {
        guard let kiosk, !shopOpen else { return }
        lastInteraction = Date()
        shopOpen = true
        let s = world.screen
        // somewhere with room: the right-hand side, clear of the weather window
        let x = min(max(s.minX + s.width * 0.72, s.minX + 140), s.maxX - 140)
        kiosk.open(at: CGPoint(x: x, y: s.minY))
        panel.orderFrontRegardless()
    }

    /// Put the shop away: the interface closes, she's free to go, and the kiosk drops back down.
    func closeShop() {
        guard shopOpen else { return }
        shopOpen = false
        shopWindow.hide()
        brain.leaveShop()
        kiosk?.close()
    }

    func toggleShop() { shopOpen ? closeShop() : openShop() }

    /// You clicked the shopkeeper: kici runs down to the counter; the interface opens when she gets there.
    func keeperClicked() {
        guard shopOpen, let kiosk, kiosk.assembled else { return }
        lastInteraction = Date()
        if shopWindow.isShown { return }
        kiosk.play("wave", for: 1.2)
        brain.visitShop(x: kiosk.groundPoint.x - kiosk.widthPt / 2 - 30, now: Date())
    }

    private func shopArrived() {
        guard shopOpen, let kiosk else { brain.leaveShop(); return }
        shopWindow.show(pet: self, above: kiosk.topPoint)
    }

    /// Buy something at the counter: the shopkeeper nods, and it's hers.
    func buyInShop(_ id: String) {
        guard !economy.tooYoung(id, age: mind.age), economy.buy(id) else { return }
        if id == "plant" { settings.set(Date(), forKey: "plantSince") }
        kiosk?.play("sell", for: 1.2)
        particles.emit(.sparkle, at: headPoint(dy: 6), rise: 24, duration: 0.9)
        // a calling card: its cat comes round to say hello
        if id.hasPrefix("card_"), !visitorCat.isOut { summon(String(id.dropFirst(5))) }
        if id == "bag" && !bagOn { toggleBag() }
        if id == "post" && !postOn { togglePost() }
    }

    // MARK: - guest cats

    /// Bring a guest in now: the named one, or whoever is free to come.
    func summon(_ name: String? = nil) {
        if let n = name, let g = GuestCat.named(n) { visitorCat.spawnSoon(g, friendship: guestFriendship(n)); return }
        if let g = pickGuest() { visitorCat.spawnSoon(g, friendship: guestFriendship(g.name)) }
    }

    /// Who comes next: any guest who's allowed to visit (the night cat only at night).
    private func pickGuest() -> GuestCat? {
        GuestCat.roster.filter { economy.guestUnlocked($0) && $0.name != activeCat && ($0.quirk != .nightVisitor || clock.night) }
            .randomElement()
    }

    private func guestFriendship(_ name: String?) -> Double { name.flatMap { mind.friendships[$0] } ?? 0 }

    private func handleGuest(_ events: [VisitorEvent], name: String?) {
        guard let name, let g = GuestCat.named(name) ?? (name == "Stray" ? VisitorDirector.stray : nil) else { return }
        for e in events {
            switch e {
            case .arrived:
                // a good friend she hasn't seen for a while: the pair of them tear about together
                var last = settings.dictionary(forKey: "guestLastSeen") as? [String: Double] ?? [:]
                let gap = Date().timeIntervalSince1970 - (last[name] ?? 0)
                if guestFriendship(name) >= 0.7, gap > 6 * 3600, mind.isOn("reunion") { brain.startZoomies(now: Date()) }
                last[name] = Date().timeIntervalSince1970
                if !testMode { settings.set(last, forKey: "guestLastSeen") }
            case .left(_, let met, let hissed):
                guard met else { break }
                // each visit they took part in brings them closer; a sociable kici and a warm guest, faster
                let before = guestFriendship(name)
                let step = (hissed ? 0.06 : 0.12) * g.warmth * (0.6 + 0.8 * mind.trait("sociability"))
                mind.friendships[name] = min(1, before + step)
                earn(.guestMet)
                keep("guest")
                // learning by watching: once they're well acquainted she picks up that cat's habit
                if before < 0.5 && before + step >= 0.5 { learn("habit_" + name) }
                // the very best of friends: you can now play as that cat
                if before + step >= 0.999, economy.unlockPlayable(name) {
                    for i in 0..<3 { particles.emit(.heart, at: headPoint(dx: CGFloat(i * 14 - 14)), rise: 44, duration: 1.2) }
                }
            case .ateBowl:
                if pendingMeal != nil { pendingMeal = nil; bowlRefused = false; refreshCareProps() }
                brain.play("glare", for: 2.0, now: Date())
            case .vomited(let at):
                puddlePanel?.show(at: at)
                puddleX = at.x
            case .tattled:
                think("litter")
            case .broughtFish(let n):
                economy.earn(.playMinute, times: n)
                visitorPanel?.particles.emit(.sparkle, at: visitorPanel?.headPoint ?? .zero, rise: 22, duration: 0.9)
            case .leftGift(let at):
                brain.placeToy(at: at, now: Date())
            case .birdTagsAlong: birds.spawnSoon()
            case .mouseTagsAlong: mice.spawnSoon()
            case .caughtFaking:
                earn(.savedKnick)
                visitorPanel?.particles.emit(.exclaim, at: visitorPanel?.headPoint ?? .zero, rise: 14, duration: 0.8)
            case .letIn:
                mind.friendships[name] = min(1, guestFriendship(name) + 0.1)
            case .petted:
                if guestFriendship(name) >= 0.3 {
                    visitorPanel?.particles.emit(.heart, at: visitorPanel?.headPoint ?? .zero, rise: 30, duration: 1.0)
                }
            case .askedToShare:
                // a nose touch: may it lie in the sun with her? A sociable kici says yes with a slow blink
                let ok = mind.isOn("sharesun") && mind.trait("sociability") >= 0.35 && !brain.isSulking
                shareAnswer = ok
                brain.glance(ok ? "slowblink" : "glare", for: 1.6, now: Date())
                if ok { metrics.engagement = min(1, metrics.engagement + 0.02); dirty = true }
            case .bagTurn:
                if mind.isOn("baggame") { brain.bagTurn(now: Date()) }
            case .bagGameOver:
                keep("baggame", sticker: "baggame")
                brain.show("groom", for: 3, now: Date())
                metrics.engagement = min(1, metrics.engagement + 0.04); dirty = true
                toyScores["bag", default: 0] += 15
            case .playFight(let x):
                brain.playFight(at: x, now: Date()); keep("playfight")
            case .stareStart(let x):
                brain.stareStart(at: x, now: Date())
            case .stareDown(let kiciWins):
                brain.stareResult(kiciWins: kiciWins, now: Date())
                if kiciWins { particles.emit(.sparkle, at: headPoint(dy: 14), rise: 16, duration: 0.8) }
            case .marked(let x):
                brain.remark(at: x)
            case .droppedToy(let p):
                brain.placeToy(at: p, now: Date()); keep("gift")
            case .sleepover:
                keep("sleepover")
            }
        }
    }
    func setAgeOverride(_ age: Int?) { mind.ageOverride = age }
    func resetMind() { mind = Mind() }
    func setWorld(night: Bool? = nil, weather: WorldClock.Weather? = nil, held: Bool? = nil) {
        if let n = night { clock.night = n }
        if let w = weather { clock.weather = w }
        if night != nil || weather != nil { showSkyWindow(for: 30) }
        if let h = held { clock.held = h }
        saveMind()
    }
    /// The window to the outside: up it comes at the side of the screen nearest your window, for a while.
    func showSkyWindow(for seconds: Double) {
        guard let sky = skyPanel else { return }
        let s = world.screen
        let ref = world.active.map { $0.frame.midX } ?? shown.x
        let x = ref < s.midX ? s.minX + 60 : s.maxX - 60
        if !sky.isUp || abs(sky.x - x) > 1 {
            if sky.isUp { sky.disappear() }
            DispatchQueue.main.asyncAfter(deadline: .now() + (sky.isUp ? 0.6 : 0)) { [weak self] in
                guard let self else { return }
                sky.appear(at: CGPoint(x: x, y: s.minY), clock: self.clock)
                self.panel.orderFrontRegardless()
            }
        }
        skyWindowUntil = max(skyWindowUntil ?? .distantPast, Date().addingTimeInterval(seconds))
    }

    func rollWorld() {
        let held = clock.held
        clock.held = false; clock.changesAt = .distantPast
        clock.tick(now: Date())
        clock.held = held
        showSkyWindow(for: 30)
        saveMind()
    }
    func setHunger(_ v: Double) { metrics.hunger = min(1, max(0, v)); dirty = true }
    func setEngagement(_ v: Double) { metrics.engagement = min(1, max(0, v)); dirty = true }

    private func learn(_ id: String) { if !mind.knows(id) { mind.learn(id) } }

    private let brainWindow = BrainWindowController()
    func openBrain() {
        brainWindow.onClose = { [weak self] in self?.brainClosed() }
        brainWindow.show(pet: self)
    }
    func closeBrain() { brainWindow.close() }
    /// The menu bar icon: open the Brain view, or close it if it's already open.
    func toggleBrain() { brainWindow.isShown ? closeBrain() : openBrain() }
    /// However the Brain view was closed: if she's in the basket, out she hops.
    private func brainClosed() { if brain.isInBasket { closeBasketMenu() } }

    /// The guest cats she can know (one stray for now).
    var guestNames: [String] { GuestCat.roster.map(\.name) }
    func guestUnlocked(_ name: String) -> Bool { GuestCat.named(name).map { economy.guestUnlocked($0) } ?? false }

    /// Every behaviour, for the Brain window: a switch where there is one, and "do it now".
    var behaviourRows: [BehaviourRow] {
        func b(_ kp: ReferenceWritableKeyPath<PetController, Bool>) -> Binding<Bool> {
            Binding(get: { [unowned self] in self[keyPath: kp] }, set: { [unowned self] in self[keyPath: kp] = $0 })
        }
        func m(_ id: String) -> Binding<Bool> {
            Binding(get: { [unowned self] in self.mind.isOn(id) }, set: { [unowned self] in self.mind.setOn(id, $0) })
        }
        func ch(_ id: String) -> Binding<Double> {
            Binding(get: { [unowned self] in self.mind.chance(id) }, set: { [unowned self] in self.mind.setChance(id, $0); self.mindDirty = true })
        }
        let now = { Date() }
        let own = "On her own", care = "Care", play = "Play", pomodoro = "Pomodoro"
        let manners = "Mannerisms", traits = "Temperament", people = "With you", cats = "With other cats", world = "The world", home = "Her home"
        return [
            .init(id: "mice", title: "Mice", group: own, isOn: b(\.miceOn), run: mouseNow),
            .init(id: "birds", title: "Birds", group: own, isOn: b(\.birdsOn), run: birdNow),
            .init(id: "vacuum", title: "Robot vacuum", group: own, isOn: b(\.vacuumOn), run: vacuumNow),
            .init(id: "visitor", title: "Guest cats", group: own, isOn: b(\.visitorOn), run: visitorNow),
            .init(id: "zoomies", title: "Zoomies", group: own, isOn: b(\.zoomiesOn), run: zoomiesNow),
            .init(id: "knock", title: "Knocking things off", group: own, isOn: b(\.knockOn), run: knockNow),
            .init(id: "gifts", title: "Gifts", group: own, isOn: b(\.giftsOn), run: giftNow),
            .init(id: "hide", title: "Hide and seek", group: own, isOn: b(\.hideSeekOn), run: hideNow),
            .init(id: "break", title: "Break reminders", group: own, isOn: b(\.breakBuddyOn), run: breakNow),
            .init(id: "mischief", title: "Mischief when you're away", group: own, isOn: m("mischief"), run: { [unowned self] in self.brain.mischief(now: now()) }),
            .init(id: "caught", title: "Caught in the act", group: own, help: "Run after Mischief", run: { [unowned self] in self.brain.caught(now: now()) }),
            .init(id: "mess", title: "A mess to come back to", group: own, isOn: m("mess"), run: { [unowned self] in self.brain.leaveMess(now: now()) }),
            .init(id: "tv", title: "Television", group: own, help: "Watches a video app once", isOn: m("tv"),
                  run: { [unowned self] in if let a = self.world.active { self.brain.watchTV(windowID: a.id, now: now()) } }),
            .init(id: "packing", title: "Packing sulk", group: own, isOn: m("packing"), run: { [unowned self] in self.brain.packing(now: now()) }),

            .init(id: "meal", title: "Full meal in her bowl", group: care, run: { [unowned self] in self.feed(.full) }),
            .init(id: "litter", title: "Litter trip", group: care, run: { [unowned self] in self.litterNow() }),
            .init(id: "litterprotest", title: "Protest at a dirty tray", group: care, isOn: m("litterprotest")),
            .init(id: "scoop", title: "Scoop the tray", group: care, run: { [unowned self] in self.scoop() }),
            .init(id: "bowlfussy", title: "Fussy about where the bowl is", group: care, isOn: m("bowlfussy")),
            .init(id: "askfood", title: "Asks for food and leads you", group: care, isOn: m("askfood"), run: { [unowned self] in self.brain.askForFoodNow(now: now()) }),
            .init(id: "dinnerreview", title: "Burying scratch after an unwanted meal", group: care, isOn: m("dinnerreview"),
                  run: { [unowned self] in self.brain.show("bury", for: 2.4, now: now()) }),
            .init(id: "withheldpurr", title: "The withheld purr", group: care, isOn: m("withheldpurr")),

            .init(id: "call", title: "Call her", group: play, run: { [unowned self] in self.callHer() }),
            .init(id: "treat", title: "Treat", group: play, run: { [unowned self] in self.giveTreat() }),
            .init(id: "toy", title: "Toy mouse", group: play, run: { [unowned self] in self.giveToy() }),
            .init(id: "ball", title: "Ball", group: play, run: { [unowned self] in self.giveBall() }),
            .init(id: "scratch", title: "Scratch the post", group: play, run: { [unowned self] in self.brain.scratchPost(now: now()) }),
            .init(id: "catnip", title: "Catnip", group: play, run: { [unowned self] in self.brain.catnip(strength: 1, now: now()) }),
            .init(id: "shop", title: "The shop", group: play, run: { [unowned self] in self.toggleShop() }),
            .init(id: "keeper", title: "Click the shopkeeper", group: play, run: { [unowned self] in self.keeperClicked() }),

            .init(id: "embarrass", title: "Embarrassment wash", group: manners, isOn: m("embarrass"), run: { [unowned self] in self.brain.embarrassNow(now: now()) }),
            .init(id: "giveup", title: "Gives up after two misses", group: manners, isOn: m("giveup")),
            .init(id: "deflate", title: "Deflated after a tumble", group: manners, isOn: m("deflate"), run: { [unowned self] in self.brain.deflateNow(now: now()) }),
            .init(id: "startle", title: "Startled by a window that jumps", group: manners, isOn: m("startle"), run: { [unowned self] in self.brain.startleNow(now: now()) }),
            .init(id: "wallstare", title: "Wall stare (learned from Sidney)", group: manners, isOn: m("wallstare"),
                  run: { [unowned self] in self.brain.show("stare", for: 3.5, then: [("bat", 0.6)], now: now()) }),
            .init(id: "greettail", title: "Greeting tail", group: manners, run: { [unowned self] in self.brain.show("tailup", for: 2.5, now: now()) }),
            .init(id: "pawlift", title: "Lifted paw (the silent mew)", group: manners, run: { [unowned self] in self.brain.show("pawlift", for: 2.5, now: now()) }),
            .init(id: "lookback", title: "Follow me", group: manners, run: { [unowned self] in self.brain.show("lookback", for: 2.5, now: now()) }),
            .init(id: "lookaway", title: "Pointedly not looking", group: manners, run: { [unowned self] in self.brain.show("lookaway", for: 3, now: now()) }),
            .init(id: "wrapsit", title: "Thinking of nothing", group: manners, run: { [unowned self] in self.brain.show("wrapsit", for: 4, now: now()) }),
            .init(id: "flehmen", title: "Sniff and grimace", group: manners, run: { [unowned self] in self.brain.show("flehmen", for: 2, now: now()) }),
            .init(id: "windowswim", title: "Window swimming at a bird", group: manners, isOn: m("windowswim"), run: { [unowned self] in self.brain.show("swat", for: 2.5, now: now()) }),
            .init(id: "sprawl", title: "Sleeps sprawled when hot", group: manners, isOn: m("sprawl")),
            .init(id: "murmur", title: "Murmurs to herself", group: manners, isOn: m("murmur")),
            .init(id: "oneeye", title: "One eye when called asleep", group: manners, isOn: m("oneeye")),

            .init(id: "grudge", title: "The grudge", group: traits, help: "After 8 hours away", isOn: m("grudge"),
                  run: { [unowned self] in self.brain.grudge(minutes: 0.5, now: now()) }),
            .init(id: "forgive", title: "Forgive", group: traits, run: { [unowned self] in self.brain.forgive(now: now()) }),
            .init(id: "huff", title: "A huff", group: traits, isOn: m("huff"), run: { [unowned self] in self.brain.huff(now: now()) }),
            .init(id: "patience", title: "Limited patience with petting", group: traits, isOn: m("patience")),
            .init(id: "novelty", title: "Toys go stale", group: traits, isOn: m("novelty")),
            .init(id: "curiosity", title: "Inspects and marks windows", group: traits, isOn: m("curiosity"),
                  run: { [unowned self] in if let a = self.world.active { self.brain.inspectNow(windowID: a.id, now: now()) } }),
            .init(id: "trip", title: "Sits where your cursor stops", group: traits, isOn: m("trip"), run: { [unowned self] in self.brain.tripNow(now: now()) }),

            .init(id: "returnspot", title: "Walks back if you move her", group: people, isOn: m("returnspot")),
            .init(id: "newplace", title: "Wary lap of a new place", group: people, isOn: m("newplace"), run: { [unowned self] in self.brain.inspectPlace(now: now()) }),
            .init(id: "schedule", title: "Yawns past your usual stopping time", group: people, isOn: m("schedule"),
                  run: { [unowned self] in self.brain.show("yawn", for: 2.5, now: now()) }),

            .init(id: "defuse", title: "Quarrels fizzle out", group: cats, isOn: m("defuse")),
            .init(id: "reunion", title: "Zoomies when a friend comes back", group: cats, isOn: m("reunion")),
            .init(id: "sharesun", title: "Lets a friend share the sunbeam", group: cats, isOn: m("sharesun")),
            .init(id: "baggame", title: "The bag game with a friend", group: cats, isOn: m("baggame")),
            .init(id: "mousedish", title: "A mouse shares her dish", group: care, isOn: m("mousedish"),
                  run: { [unowned self] in self.mice.shareDish(x: self.bowlX + 34, now: now()) }),
            .init(id: "scrollwatch", title: "Watches you scroll", group: manners, isOn: m("scrollwatch"), chance: ch("scrollwatch"),
                  run: { [unowned self] in self.input.fakeScroll = (CGPoint(x: (self.lastOut?.position.x ?? 400) + 120, y: (self.lastOut?.position.y ?? 200) - 120), 900, now().addingTimeInterval(4)) }),
            .init(id: "cursornap", title: "Sleeps on the cursor", group: manners, isOn: m("cursornap"),
                  run: { [unowned self] in self.brain.cursorNapSoon(now: now()) }),
            .init(id: "dragbat", title: "Bats at what you drag", group: manners, isOn: m("dragbat"), chance: ch("dragbat")),
            .init(id: "dockpounce", title: "Pounces when an app opens", group: manners, isOn: m("dockpounce"), chance: ch("dockpounce"),
                  run: { [unowned self] in self.brain.appLaunched(dock: InputWatcher.dockSide, now: now()) }),
            .init(id: "battery", title: "Feels the battery", group: care, isOn: m("battery"),
                  run: { [unowned self] in self.brain.pluggedIn(now: now()) }),
            .init(id: "bedtime", title: "Bedtime nudges", group: care, isOn: m("bedtime")),
            .init(id: "mirror", title: "The cat in the mirror", group: manners, isOn: m("mirror"),
                  run: { [unowned self] in self.brain.mirrorSoon() }),
            .init(id: "peekaboo", title: "Peekaboo round a window", group: people, isOn: m("peekaboo"),
                  run: { [unowned self] in self.brain.peekaboo(now: now()) }),
            .init(id: "tug", title: "Tug of war with the toy", group: people, isOn: m("tug")),
            .init(id: "treathunt", title: "Sniffs out a hidden treat", group: people, isOn: m("treathunt"),
                  run: { [unowned self] in self.hideTreat() }),
            .init(id: "catquarrels", title: "Housemates who dislike each other keep apart (and hiss)", group: cats, isOn: m("catquarrels")),
            .init(id: "catvisits", title: "Goes to see housemates she likes", group: cats, isOn: m("catvisits")),
            .init(id: "playfight", title: "Play-fights with a friend", group: cats, isOn: m("playfight")),
            .init(id: "staredown", title: "Stare-downs with a rival", group: cats, isOn: m("staredown")),
            .init(id: "scentwar", title: "Re-marks what a guest rubbed", group: cats, isOn: m("scentwar")),
            .init(id: "kittens", title: "Kittens in tow", group: cats, isOn: m("kittens"), run: { [unowned self] in self.kittensNow() }),
            .init(id: "home_fountain", title: "Drinks at the fountain", group: home, isOn: m("home_fountain"), run: { [unowned self] in self.visitHome("fountain") }),
            .init(id: "home_feeder", title: "Paws at the puzzle feeder", group: home, isOn: m("home_feeder"), run: { [unowned self] in self.visitHome("feeder") }),
            .init(id: "home_tank", title: "Watches the fish", group: home, isOn: m("home_tank"), run: { [unowned self] in self.visitHome("tank") }),
            .init(id: "home_plant", title: "Nibbles the plant", group: home, isOn: m("home_plant"), run: { [unowned self] in self.visitHome("plant") }),
            .init(id: "home_grass", title: "Grazes the cat grass", group: home, isOn: m("home_grass"), run: { [unowned self] in self.visitHome("grass") }),
            .init(id: "home_trash", title: "Gets into the bin", group: home, isOn: m("home_trash"), run: { [unowned self] in self.visitHome("trash") }),
            .init(id: "home_bed", title: "Sleeps in her bed", group: home, isOn: m("home_bed")),
            .init(id: "home_hammock", title: "Naps in the hammock", group: home, isOn: m("home_hammock")),
            .init(id: "blanket", title: "Pounces under the blanket", group: home, isOn: m("blanket")),
            .init(id: "windup", title: "Chases the wind-up mouse", group: home, isOn: m("windup")),
            .init(id: "bubbles", title: "Pops bubbles", group: home, isOn: m("bubbles")),
            .init(id: "ice", title: "An ice cube when it's hot", group: home, isOn: m("ice")),
            .init(id: "shedding", title: "Leaves fur where she sleeps", group: home, isOn: m("shedding")),
            .init(id: "talk", title: "Talks to you (click back)", group: people, isOn: m("talk")),
            .init(id: "lickcursor", title: "Grooms your pointer", group: people, isOn: m("lickcursor")),
            .init(id: "shadow", title: "Shadows your pointer", group: people, isOn: m("shadow")),
            .init(id: "closesit", title: "Sits on the close button", group: people, isOn: m("closesit")),
            .init(id: "chinscratch", title: "Chin scratches", group: people, isOn: m("chinscratch")),
            .init(id: "boop", title: "Nose boops", group: people, isOn: m("boop")),
            .init(id: "laptime", title: "Lap time while you type", group: people, isOn: m("laptime")),
            .init(id: "keywalk", title: "Walks on the keyboard", group: people, isOn: m("keywalk"),
                  run: { [unowned self] in self.brain.keyboardWalk(now: now()) }),
            .init(id: "photobomb", title: "Photobombs your calls", group: people, isOn: m("photobomb"),
                  run: { [unowned self] in if let a = self.world.active { self.brain.photobomb(window: a.id, now: now()) } }),
            .init(id: "dizzy", title: "Dizzy when you switch apps a lot", group: people, isOn: m("dizzy"),
                  run: { [unowned self] in self.brain.dizzy(now: now()) }),
            .init(id: "wakegreet", title: "Greets the Mac waking up", group: people, isOn: m("wakegreet"),
                  run: { [unowned self] in self.brain.wakeGreeting(now: now()) }),
            .init(id: "notch", title: "Visits the notch", group: world, isOn: m("notch"),
                  run: { [unowned self] in if let n = InputWatcher.notch { self.brain.visitNotch(n, now: now()) } }),
            .init(id: "fly", title: "A fly", group: world, isOn: m("fly"), run: { [unowned self] in self.fly.spawnSoon() }),
            .init(id: "music", title: "Bobs to your music", group: world, isOn: m("music")),
            .init(id: "moon", title: "Gazes at the moon", group: world, isOn: m("moon")),
            .init(id: "clockwatch", title: "Watches the clock before dinner", group: care, isOn: m("clockwatch")),
            .init(id: "claws", title: "Claws that need trimming", group: care, isOn: m("claws")),
            .init(id: "pawprints", title: "Paw prints in wet weather", group: world, isOn: m("pawprints")),
            .init(id: "yowl", title: "The 3 am yowl", group: manners, isOn: m("yowl")),
            .init(id: "hiccups", title: "Kitten hiccups", group: manners, isOn: m("hiccups")),
            .init(id: "flop", title: "Flops for attention", group: manners, isOn: m("flop")),
            .init(id: "toebeans", title: "Toe beans", group: manners, isOn: m("toebeans")),
            .init(id: "parkour", title: "Parkour in her zoomies", group: manners, isOn: m("parkour")),
            .init(id: "bridge", title: "Naps bridging two windows", group: manners, isOn: m("bridge")),
            .init(id: "draped", title: "Naps draped over an edge", group: manners, isOn: m("draped")),
            .init(id: "sleeprun", title: "Runs in her sleep", group: manners, isOn: m("sleeprun")),
            .init(id: "snore", title: "Snores", group: manners, isOn: m("snore")),
            .init(id: "sniff", title: "Sniffs new windows", group: manners, isOn: m("sniff")),
            .init(id: "squint", title: "Happy squint when petted", group: people, isOn: m("squint")),
            .init(id: "airknead", title: "Air biscuits when petted", group: people, isOn: m("airknead")),
            .init(id: "tailchase", title: "Chases her tail", group: manners, isOn: m("tailchase"), run: { [unowned self] in self.brain.moodNow("tailchase", now: now()) }),
            .init(id: "nodoff", title: "Nods off (late, or after dinner)", group: manners, isOn: m("nodoff"), run: { [unowned self] in self.brain.moodNow("nodoff", now: now()) }),
            .init(id: "blep", title: "The blep", group: manners, isOn: m("blep"), run: { [unowned self] in self.brain.moodNow("blep", now: now()) }),
            .init(id: "humansit", title: "Sits like a person", group: manners, isOn: m("humansit"), run: { [unowned self] in self.brain.moodNow("humansit", now: now()) }),
            .init(id: "paweyes", title: "Paw over her eyes when it's bright", group: manners, isOn: m("paweyes"), run: { [unowned self] in self.brain.moodNow("paweyes", now: now()) }),
            .init(id: "arch", title: "Halloween arch when spooked", group: manners, isOn: m("arch"), run: { [unowned self] in self.brain.moodNow("arch", now: now()) }),
            .init(id: "liplick", title: "Licks her lips after food", group: care, isOn: m("liplick"), run: { [unowned self] in self.brain.moodNow("liplick", now: now()) }),
            .init(id: "pawshake", title: "Shakes a wet or dirty paw", group: care, isOn: m("pawshake"), run: { [unowned self] in self.brain.moodNow("pawshake", now: now()) }),
            .init(id: "earswivel", title: "Ears turn to sounds while she sleeps", group: manners, isOn: m("earswivel"), run: { [unowned self] in self.brain.moodNow("earswivel", now: now()) }),
            .init(id: "headtilt", title: "Head tilt at something new", group: manners, isOn: m("headtilt"), run: { [unowned self] in self.brain.moodNow("headtilt", now: now()) }),
            .init(id: "taillash", title: "Tail lash when annoyed", group: people, isOn: m("taillash"), run: { [unowned self] in self.brain.moodNow("taillash", now: now()) }),
            .init(id: "dustmotes", title: "Bats at dust in the sunbeam", group: world, isOn: m("dustmotes"), run: { [unowned self] in self.brain.moodNow("dustmotes", now: now()) }),
            .init(id: "wantout", title: "Asks to be let out when bored", group: people, isOn: m("wantout"), run: { [unowned self] in self.brain.moodNow("wantout", now: now()) }),
            .init(id: "showoff", title: "Kitten showing off", group: manners, isOn: m("showoff"), run: { [unowned self] in self.brain.showOffNow(now: now()) }),

            .init(id: "skywatch", title: "Watches bad weather from her window", group: world, isOn: m("skywatch"), run: { [unowned self] in self.brain.skyWatchNow(now: now()) }),
            .init(id: "skywindow", title: "Show the window to the outside", group: world, run: { [unowned self] in self.showSkyWindow(for: 30) }),
            .init(id: "stormhide", title: "Hides in a storm (if timid)", group: world, isOn: m("stormhide")),
            .init(id: "rollworld", title: "New time and weather", group: world, run: { [unowned self] in self.rollWorld() }),

            .init(id: "pomoWork", title: "Work done (she fetches you)", group: pomodoro, run: { [unowned self] in self.pomoEndWork() }),
            .init(id: "pomoBreak", title: "Break done", group: pomodoro, run: { [unowned self] in self.pomoEndBreak() }),
        ]
    }

    func litterNow() {
        brain.needLitter(protest: hasTray && PetRules.litterTooDirty(count: metrics.litterCount, finicky: mind.trait("finicky")),
                         now: Date())
    }

    private func saveMind() {
        if testMode { mindDirty = false; return }
        if let d = try? JSONEncoder().encode(mind) { settings.set(d, forKey: "mind") }
        if let d = try? JSONEncoder().encode(clock) { settings.set(d, forKey: "worldClock") }
        mindDirty = false
    }

    // MARK: - input

    private func petTapped() {
        let now = Date()
        lastInteraction = now
        if brain.isPosed { brain.dropFromPose(now: now); return }    // down from the notch / the close button
        if brain.talkBack(now: now) { return }                       // she said mrrp; you answered
        if let o = lastOut, mind.isOn("boop") {                       // right on the nose
            let nose = headPoint(dx: o.facingRight ? 16 : -16, dy: -4)
            let m = NSEvent.mouseLocation
            if hypot(m.x - nose.x, m.y - nose.y) < 9 { brain.boop(now: now); return }
        }
        if brain.isWantingOut {                                      // let her out
            brain.letOut(now: now)
            return
        }
        if brain.trainingTrick != nil {                              // the clicker
            if brain.trainingClick(now: now) { metrics.hunger = max(0, metrics.hunger - 0.02); dirty = true }
            return
        }
        if brain.isNudgingBedtime {                                  // "five more minutes"
            brain.snoozeBedtime(now: now)
            particles.emit(.zzz, at: headPoint(dy: 6), rise: 24, duration: 1.2)
            return
        }
        if brain.isHiding {                                         // found her!
            earn(.foundHiding)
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
        if brain.isUpToSomething {
            // caught at it and chased: to her this is the best game there is
            brain.bolt(now: now)
            metrics.engagement = min(1, metrics.engagement + 0.02); dirty = true
            return
        }
        if now < petsIgnoredUntil { return }                        // she's had enough for now
        if crossReason != nil, mind.isOn("withheldpurr") {
            // the withheld purr: she lets you, pointedly, and it's worth nothing until you fix it
            brain.wake(now: now)
            brain.play("lookaway", for: 1.4, now: now)
            return
        }
        var m = metrics
        let reaction = petting.pet(at: now, metrics: &m)
        if reaction == .loved {
            // patience: a few in a row and she's had enough, and walks off
            petStreak = now.timeIntervalSince(petStreakAt) < 120 ? petStreak + 1 : 1
            petStreakAt = now
            if mind.isOn("patience"), petStreak > 3 + Int(mind.trait("patience") * 4) {
                petStreak = 0
                petsIgnoredUntil = now.addingTimeInterval(60)
                brain.huff(now: now)
            }
        }
        if reaction == .loved {             // a pet is worth more to an affectionate cat
            m.engagement = min(1, max(0, m.engagement + PettingTracker.loveGain * (mind.trait("affection") - 0.5)))
        }
        if reaction == .loved && brain.rubBonusActive(now: now) {       // petting right after a cheek rub
            m.engagement = min(1, m.engagement + PettingTracker.loveGain)
            particles.emit(.heart, at: headPoint(dx: -14), rise: 50, drift: -12, duration: 1.2)
        }
        metrics = m
        brain.wake(now: now)
        switch reaction {
        case .loved:
            let r = Double.random(in: 0...1)
            if mind.isOn("airknead"), mind.trait("affection") > 0.6, r < 0.3 { brain.play("airknead", for: 2.4, now: now) }
            else if mind.isOn("squint"), r < 0.6 { brain.play("squint", for: 1.4, now: now) }
            else { brain.play("happy", for: 1.0, now: now) }
            particles.emit(.heart, at: headPoint(), rise: 40, drift: -8, duration: 1.1)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                self.particles.emit(.heart, at: self.headPoint(dx: 14), rise: 46, drift: 10, duration: 1.1)
            }
        case .irritated:
            brain.play("hiss", for: 1.4, now: now)
            brain.annoyed(now: now)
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
        world.windows.insert(contentsOf: homeProps?.furniture() ?? [], at: 0)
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
        if engagedTime > 0 {
            rules.engaged(&m, for: engagedTime); economy.played(seconds: engagedTime)
            keepsakes.note("playsec", now: now, times: max(1, Int(engagedTime.rounded())))
            engagedTime = 0
        }
        keepsTick(now: now)
        quirksSecond(now: now)
        syncHousehold()
        residentsSecond(now: now)
        lastMetricsTick = now
        metrics = m
        handle(events)
        checkBreakfast(now: now)
        if clock.tick(now: now) { saveMind(); showSkyWindow(for: 45) }       // the world changed: have a look
        // she's done looking (and nothing else needs it): away it goes
        if let u = skyWindowUntil, now >= u, !brain.isSkyWatching { skyWindowUntil = nil; skyPanel?.disappear() }
        // past the time you usually stop: a pointed yawn every ten minutes
        if mind.isOn("schedule"), let stop = settings.object(forKey: "usualStop") as? Double {
            let c = Calendar.current.dateComponents([.hour, .minute], from: now)
            let h = Double(c.hour ?? 0) + Double(c.minute ?? 0) / 60
            let late = (h - stop + 24).truncatingRemainder(dividingBy: 24)
            if late < 1.5, Int(now.timeIntervalSince1970) % 600 == 0 { brain.show("yawn", for: 2.5, now: now) }
        }
        if favouriteToy != nil { learn("favToy") }
        if favouriteSpot != nil { learn("favSpot") }
        economy.grewUp(to: mind.developed)          // growing up pays: once per real point, never for a pinned age
        if mind.ageOverride == nil {
            if mind.stage != .kitten { keepsakes.award("adult", now: Date()) }
            if mind.stage == .senior { keepsakes.award("senior", now: Date()) }
        }
        lastAge = mind.age
        economy.rollCraving(dayKey: rules.dayKey(now))
        if mindDirty { saveMind() }
        if economyDirty { saveEconomy() }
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
                keep("pomodoro", sticker: "pomodoro")
                learn("pomodoro")
                earn(.pomodoro)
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

    static let videoApps: Set<String> = ["TV", "QuickTime Player", "VLC", "IINA", "Infuse 7", "Infuse", "mpv", "Elmedia Player",
                                         "Netflix", "YouTube", "Prime Video", "Disney+", "Plex", "Movist Pro"]

    static let toyNames = ["laser": "Laser", "feather": "Feather", "brush": "Brush", "toy": "Toy mouse",
                           "box": "Box", "vacuum": "Vacuum rides", "mice": "Mice", "birds": "Birds",
                           "ball": "Ball", "post": "Scratching post", "bag": "Paper bag"]

    private func updateFavourites() {
        favouriteToy = toyScores.filter { $0.value >= 60 }.max { $0.value < $1.value }?.key
        favouriteSpot = spotScores.filter { $0.value >= 120 }.max { $0.value < $1.value }?.key
    }

    private func saveFavourites() {
        settings.set(toyFreshness, forKey: "toyFreshness")
        settings.set(lastSeenAt, forKey: "lastSeenAt")
        settings.set(toyScores, forKey: "favToys")
        settings.set(spotScores, forKey: "favSpots")
    }

    var friendshipLabel: String {
        guard let n = guestName else { return "Nobody yet" }
        return "\(n) (\(GuestCat.level(guestFriendship(n)).lowercased()))"
    }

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
            case "toy", "box", "ball", "post", "bowl", "litter": return library.prop(thing).map { ($0.0, whole) }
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
            case .poopAppeared:
                // she goes to her tray (or beside it, if it's too dirty for her)
                metrics.pendingPoop = metrics.litterCount > 0 || metrics.protestPile
                let dirty = hasTray && mind.isOn("litterprotest")
                    && PetRules.litterTooDirty(count: metrics.litterCount, finicky: mind.trait("finicky"))
                brain.needLitter(protest: dirty, now: Date())
            case .becameSick, .becameOverweight:
                for i in 0..<2 { particles.emit(.sweat, at: headPoint(dx: CGFloat(18 + i * 8)), rise: -20, duration: 0.9) }
            case .recovered: particles.emit(.sparkle, at: headPoint(), rise: 30)
            default: break
            }
        }
    }

    private func save() {
        if testMode { dirty = false; lastSave = Date(); return }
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
                if let l = visitorPanel?.layer { probe.snapshot(l, name: "snap_guest.png") }
                for (n, c) in residents.cats { if let l = c.panel.layer { probe.snapshot(l, name: "snap_res_\(n).png") } }
                if let k = kiosk, k.isOpen { probe.snapshot(k.snapshotLayer, name: "snap_kiosk.png") }
                if let s = skyPanel { probe.snapshot(s.snapshotLayer, name: "snap_sky.png") }
                if let m = mirrorPanel, m.isShown, let l = m.snapshotLayer { probe.snapshot(l, name: "snap_mirror.png") }
            case "poopnow": metrics.poopDueAt = Date()
            case "bored": brain.forceBored(now: Date())
            case "gift": brain.forceGift(now: Date())
            case "engagement": if parts.count > 1, let a = Double(parts[1]) { metrics.engagement = a }
            case "mouse": mice.spawnSoon()
            // rev 14
            case "scroll":      // scroll X Y SPEED [SECONDS]
                if parts.count >= 4, let x = Double(parts[1]), let y = Double(parts[2]), let v = Double(parts[3]) {
                    let s = parts.count > 4 ? Double(parts[4]) ?? 3 : 3
                    input.fakeScroll = (CGPoint(x: x, y: y), CGFloat(v), Date().addingTimeInterval(s))
                }
            case "drag":        // drag X Y | drag end X Y | drag off
                if parts.count >= 3, parts[1] == "end", let x = Double(parts[2]), let y = Double(parts[3]) {
                    debugDrag = nil; brain.dragEnded(at: CGPoint(x: x, y: y), now: Date())
                } else if parts.count >= 3, let x = Double(parts[1]), let y = Double(parts[2]) { debugDrag = CGPoint(x: x, y: y) }
                else { debugDrag = nil }
            case "launch": brain.appLaunched(dock: InputWatcher.dockSide, now: Date())
            case "mood": if parts.count > 1 { brain.moodNow(String(parts[1]), now: Date()) }
            case "chance": if parts.count > 2, let v = Double(parts[2]) { mind.setChance(String(parts[1]), v) }
            case "basket": basket.swingOut(); DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { self.putInBasket() }
            case "basketclose": closeBasketMenu()
            case "snapbasket":
                basket.snapshot(to: probe.dir.appendingPathComponent("basket.png"))
            case "snapbrain":
                let v = NSHostingView(rootView: BrainView(pet: self, page: parts.count > 1 ? Int(parts[1]) ?? 0 : 0))
                v.frame = CGRect(origin: .zero, size: BrainWindowController.size)
                v.layoutSubtreeIfNeeded()
                if let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                    v.cacheDisplay(in: v.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: probe.dir.appendingPathComponent("brain.png"))
                }
            case "fly": fly.spawnSoon()
            case "kittens": kittensNow()
            case "hidetreat": hideTreat()
            case "familiarity": if parts.count >= 4, let v = Double(parts[3]) { household.setFamiliarity(String(parts[1]), String(parts[2]), v) }
            case "invite": if parts.count > 1 { inviteToLive(String(parts[1])) }
            case "drop":        // drop post|mirror|box|bag X Y
                if parts.count >= 4, let x = Double(parts[2]), let y = Double(parts[3]) {
                    let k = String(parts[1]), nx = dropProp(k, at: CGPoint(x: x, y: y))
                    switch k { case "post": movePost(to: nx); case "mirror": moveMirror(to: nx); case "box": boxX = nx; case "bag": bagX = nx; default: break }
                }
            case "toss":        // toss post|mirror|box|bag
                if parts.count >= 2 {
                    let k = String(parts[1]); placedOn[k] = nil
                    switch k { case "post": togglePost(); case "mirror": toggleMirror(); case "box": toggleBox(); case "bag": toggleBag(); default: break }
                }
            case "toymode": toyMode = parts.count > 1 && parts[1] == "on"
            case "peekaboo": brain.peekaboo(now: Date())
            case "where": whereIsShe()
            case "wear": if parts.count > 1 { wear(String(parts[1])) }
            case "home": if parts.count > 1 { toggleHome(String(parts[1])) }
            case "visit": if parts.count > 1 { visitHome(String(parts[1])) }
            case "kind": if parts.count > 1 { giveBall(kind: String(parts[1])) }
            case "bubbles": toggleBubbles(); floatField.blow(at: NSEvent.mouseLocation)
            case "windup": homeClicked("windup")
            case "mic": input.fakeMic = parts.count > 1 ? parts[1] == "on" : nil; micSince = nil; photobombDone = false
            case "music": input.fakeMusic = parts.count > 1 ? (parts[1] != "off", parts[1] == "loud") : nil
            case "notch": brain.visitNotch(InputWatcher.notch ?? CGRect(x: world.screen.midX - 90, y: world.screen.maxY, width: 180, height: 32), now: Date())
            case "keywalk": brain.keyboardWalk(now: Date())
            case "dizzy": brain.dizzy(now: Date())
            case "wake": brain.wakeGreeting(now: Date())
            case "bath": brain.bath(now: Date())
            case "boop": brain.boop(now: Date())
            case "talk": brain.moodNow("talk", now: Date())
            case "unlock": setEverythingUnlocked(parts.count < 2 || parts[1] == "on")
            case "run": if parts.count > 1 { behaviourRows.first { $0.id == String(parts[1]) }?.run?() }
            case "battery":     // battery LEVEL 0|1 (on power) | battery real
                if parts.count >= 3, let l = Double(parts[1]) { input.fakeBattery = (l, parts[2] == "1") } else { input.fakeBattery = nil }
            case "bedtime": fakeBedtime = parts.count > 1 ? (parts[1] == "on" ? true : parts[1] == "off" ? false : nil) : nil
            case "mirror": if (parts.count > 1 && parts[1] == "on") != mirrorOn { toggleMirror() }
            case "teach": if parts.count > 1 { teach(String(parts[1])) }
            case "ask": if parts.count > 1 { ask(String(parts[1])) }
            case "photo": takePhoto()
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
            case "friendship":      // friendship NAME F
                if parts.count == 3, let f = Double(parts[2]) { setFriendship(String(parts[1]), f) }
            case "guest": summon(parts.count > 1 ? String(parts[1]) : nil)
            case "playas": if parts.count > 1 { play(as: String(parts[1])) }
            case "testmode": setTestMode(parts.count < 2 || parts[1] == "on")
            case "grudge": brain.grudge(minutes: parts.count > 1 ? Double(parts[1]) ?? 1 : 1, now: Date())
            case "forgive": brain.forgive(now: Date())
            case "huff": brain.huff(now: Date())
            case "mischief": brain.mischief(now: Date())
            case "caught": brain.caught(now: Date())
            case "catnip": economy.everythingUnlocked ? giveCatnip() : brain.catnip(strength: 1, now: Date())
            case "tv": if let a = world.active { brain.watchTV(windowID: a.id, now: Date()) }
            case "packing": brain.packing(now: Date())
            case "newplace": brain.inspectPlace(now: Date())
            case "mess": brain.leaveMess(now: Date())
            case "bag": if (parts.count > 1 && parts[1] == "on") != bagOn { toggleBag() }
            case "shop": parts.count > 1 && parts[1] == "close" ? closeShop() : openShop()
            case "clickkeeper": keeperClicked()
            case "clickguest": visitorCat.clicked()
            case "fish": if parts.count > 1, let n = Int(parts[1]) { setFish(n) }
            case "buy": if parts.count > 1 { buy(String(parts[1])) }
            case "unlockall": setEverythingUnlocked(parts.count < 2 || parts[1] == "on")
            case "hour": hourOverride = parts.count > 1 ? Double(parts[1]) : nil
            case "world":           // world day|night [clear|cloudy|rain|storm|snow|heat] (holds it) / world roll
                if parts.count > 1, parts[1] == "roll" { clock.held = false; rollWorld() }
                else { setWorld(night: parts.count > 1 ? parts[1] == "night" : nil,
                                weather: parts.count > 2 ? WorldClock.Weather(rawValue: String(parts[2])) : nil, held: true) }
            case "age": setAgeOverride(parts.count > 1 ? Int(parts[1]) : nil)
            case "trait": if parts.count == 3, let v = Double(parts[2]) { setTrait(String(parts[1]), v) }
            case "litternow": litterNow()
            case "brain": openBrain()
            case "look":            // look opacity|outline V / look invert|fade|hide on|off
                if parts.count == 3 {
                    let v = Double(parts[2]), on = parts[2] == "on"
                    switch parts[1] {
                    case "opacity": setLook(opacity: v); case "outline": setLook(outline: v)
                    case "invert": setLook(inverted: on); case "fade": setLook(fadeNear: on); case "hide": setLook(hidden: on)
                    default: break
                    }
                }
            case "window": showSkyWindow(for: parts.count > 1 ? Double(parts[1]) ?? 30 : 30)
            case "bowlat": if parts.count > 1, let x = Double(parts[1]) { moveBowl(to: CGFloat(x)) }
            case "trayat": if parts.count > 1, let x = Double(parts[1]) { moveTray(to: CGFloat(x)) }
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
            "laser": laserOn, "portions": Array(portions), "residents": residents.cats.mapValues { c in [c.last?.anim ?? "", Int(c.last?.position.x ?? 0), Int(c.last?.position.y ?? 0)] as [Any] }, "toysTakeClicks": PoopPanel.interactive, "placed": placedOn.mapValues { [$0.sid, Int($0.offset)] }, "postAt": postOn ? [Double(ground("post", x: postX ?? 0).x), Double(ground("post", x: postX ?? 0).y)] : [], "curled": brain.isCurledOnCursor, "lesson": lessonTrick ?? "", "lowBatt": brain.isLowBattery, "nudging": brain.isNudgingBedtime, "photo": lastPhoto?.lastPathComponent ?? "", "mirror": mirrorOn ? (mirrorX ?? -1) : -1, "tricks": Tricks.all.map { brain.trickProgress($0.id) }, "laserDot": laserDot, "toyButton": toyButton?.isShown ?? false, "toggles": [miceOn, birdsOn, giftsOn, hideSeekOn, breakBuddyOn, vacuumOn], "vacuum": lastVacuum.map { [$0.x, $0.facingRight ? 1 : -1] } ?? [], "visitor": lastVisitor.map { [$0.x, $0.settled ? 1 : 0] } ?? [], "visitorAnim": visitorPanel?.lastAnim ?? "", "friendship": guestFriendship(lastVisitor?.name), "guest": lastVisitor?.name ?? "", "guestMood": lastVisitor?.demeanour.rawValue ?? "", "fish": economy.fish, "cat": activeCat, "testMode": testMode, "developed": mind.developed, "sulking": brain.isSulking, "hidden": lastOut?.hidden ?? false, "bagOn": bagOn, "shop": shopState, "feather": featherOn, "box": boxX ?? -1, "knick": lastOut?.knick.map { [$0.kind, $0.position.x, $0.position.y] as [Any] } ?? [], "hour": currentHour, "world": clock.label, "age": mind.age, "stage": mind.stage.rawValue, "bowl": [Double(bowlX), pendingMeal != nil ? 1 : 0], "tray": [Double(trayX), Double(metrics.litterCount), metrics.protestPile ? 1 : 0], "cross": crossReason ?? "", "sunbeam": world.sunbeam.map { [$0.lowerBound, $0.upperBound] } ?? [], "favToy": favouriteToy ?? "", "toy": lastOut?.toy.map { [$0.x, $0.y] } ?? [], "ball": lastOut?.ball.map { [$0.position.x, $0.position.y] } ?? [], "post": postOn ? (postX ?? -1) : -1, "pomo": [pomo.phase.rawValue, pomo.stage?.rawValue ?? "", pomo.running ? "running" : "stopped", pomo.clock], "bigUp": bigKici?.isUp ?? false, "timerShown": timerPanel?.isShown ?? false, "away": brain.isAway, "cursor": [world.cursor?.x ?? 0, world.cursor?.y ?? 0], "favSpot": favouriteSpot ?? "", "brush": brushOn, "masked": o?.occluder != nil || o?.clipBelow != nil,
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
        basketTick(dt: dt)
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
        world.hour = currentHour
        world.night = clock.night
        world.weather = clock.weather
        world.sunbeam = clock.sunny ? sunbeam?.beam(progress: clock.progress(now: now), screen: world.screen) : nil
        world.bowl = hasBowl ? CGPoint(x: bowlX, y: world.screen.minY) : nil
        world.bowlFull = pendingMeal != nil && (portions.isEmpty || portions.contains(Household.kici))
        world.litter = hasTray ? CGPoint(x: trayX, y: world.screen.minY) : nil
        world.hot = clock.weather == .heat || ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.fair.rawValue
        world.bag = bagOn ? bagX : nil
        world.skyWindow = (skyPanel?.isUp ?? false) ? skyPanel?.x : nil
        if let u = sunLampUntil {
            if now >= u { sunLampUntil = nil }
            else if world.sunbeam == nil { world.sunbeam = sunbeam?.beam(progress: 0.5, screen: world.screen) }
        }
        if Int(now.timeIntervalSince1970 * 2) % 2 == 0 {
            sunbeam?.show(world.sunbeam, floor: world.screen.minY)
            skyPanel?.update(clock: clock, t: now.timeIntervalSinceReferenceDate)
        }
        if featherOn, let c = world.cursor { featherToy?.update(cursor: c, dt: dt); world.feather = featherToy?.tip }
        else { world.feather = nil }
        world.box = boxX
        world.post = postOn ? postX : nil
        input.tick(dt: dt)
        world.scrollPoint = input.scrollPoint; world.scrollSpeed = input.scrollSpeed
        world.drag = debugDrag ?? input.drag
        world.battery = input.battery; world.onPower = input.onPower
        world.pastBedtime = pastBedtime
        world.mirror = mirrorOn ? mirrorX : nil
        world.puddle = puddlePanel?.isShown == true ? puddleX : nil
        world.hiddenTreat = hiddenTreat
        world.music = input.audioPlaying && !input.micInUse
        world.loud = world.music && input.volume > 0.85
        world.mealSoon = metrics.hunger >= 0.7 && pendingMeal == nil
        world.clawsLong = clawsLong
        world.fly = fly.update(dt: dt, now: now, screen: world.screen, near: lastOut?.position ?? shown, enabled: mind.isOn("fly"))
        homeFrame(dt: dt, now: now)
        placeToysFrame()
        flyFlap += dt
        for (i, p) in flyPanels.enumerated() {
            if let f = world.fly, (Int(flyFlap * 22) % 2) == i { p.move(to: f); if !p.isShown { p.show(at: f) } } else if p.isShown { p.hide() }
        }
        if lessonTrick != nil && brain.trainingTrick == nil { lessonTrick = nil }
        world.boxRim = boxRim
        let kOut = lastOut
        let onFloor = kOut.map { $0.perchWindowID == nil && abs($0.position.y - world.screen.minY) < 4 } ?? false
        if clock.night != lastNight { lastNight = clock.night; visitorCat.tuning.spawnEvery = clock.night ? 1100...3300 : 1800...5400 }
        if visitorCat.due(now: now, enabled: visitorOn), let g = pickGuest() {
            visitorCat.spawnSoon(g, friendship: guestFriendship(g.name))
        }
        let here = visitorCat.currentGuest?.name
        var gw = GuestWorld(screen: world.screen)
        gw.kici = kOut?.position ?? shown
        gw.kiciOnFloor = onFloor
        gw.kiciAnim = kOut?.anim ?? ""
        gw.cursor = world.cursor
        gw.bowl = hasBowl ? bowlX : nil
        gw.bowlFull = pendingMeal != nil
        gw.tray = hasTray ? trayX : nil
        gw.trayDirty = metrics.protestPile || PetRules.litterTooDirty(count: metrics.litterCount, finicky: mind.trait("finicky"))
        gw.friendship = guestFriendship(here)
        gw.box = boxX; gw.boxRim = boxRim; gw.sunbeam = world.sunbeam; gw.bag = bagOn ? bagX : nil
        gw.kiciInBox = brain.isInBox; gw.kiciSunbathing = brain.isSunbathing; gw.kiciInBag = brain.isInBag
        gw.shareAllowed = shareAnswer
        gw.night = clock.night
        gw.marks = [hasBowl ? bowlX : nil, postOn ? postX : nil, boxX].compactMap { $0 }
        if here == nil { shareAnswer = nil }
        let vis = visitorCat.update(dt: dt, now: now, world: gw)
        world.visitor = vis.info
        lastVisitor = vis.info
        if let n = vis.info?.name, n != guestName { guestName = n }
        renderVisitor(vis.draw, dt: dt)
        handleGuest(vis.events, name: vis.info?.name ?? here)
        world.friendship = guestFriendship(vis.info?.name)
        world.favouriteToy = favouriteToy
        world.favouriteWindowID = favouriteSpot.flatMap { fav in world.windows.first { $0.owner == fav }?.id }
        if laserDot, let c = world.cursor { laserToy?.move(to: c) }
        if brushOn, let c = world.cursor { brushToy?.move(to: c); brushStep(cursor: c, now: now) }
        if let b = debugBanner { world.banner = b }
        let out = brain.update(dt: dt, now: now, world: world, metrics: metrics)
        // (debug probe only) turning round on the spot, frame after frame: record what she's doing
        if let probe, let l = lastOut, l.facingRight != out.facingRight, abs(l.position.x - out.position.x) < 4 {
            oscCount += 1
            if oscCount >= 3 && oscCount % 30 == 3 {
                probe.log(["osc": oscCount, "anim": out.anim, "pos": [out.position.x, out.position.y], "perch": out.perchWindowID ?? 0,
                           "state": out.state.rawValue, "place": String(describing: brain.place), "plan": String(describing: brain.plan),
                           "cursor": [world.cursor?.x ?? 0, world.cursor?.y ?? 0], "active": world.active?.id ?? 0,
                           "hunting": out.hunting, "moving": out.moving])
            }
        } else if lastOut?.facingRight == out.facingRight { oscCount = 0 }
        // what she's playing with right now; a toy she's had a lot of lately is worth less (it comes back)
        let toyNow: String? = laserDot ? "laser" : featherOn ? "feather" : brushOn ? "brush" : out.ball?.moving == true ? "ball"
            : (boxX != nil && out.clipBelow != nil) ? "box" : nil
        let fade = 0.0006 + 0.003 * mind.trait("novelty")
        for k in toyFreshness.keys where k != toyNow { toyFreshness[k] = min(1, (toyFreshness[k] ?? 1) + dt * 0.0002) }
        var worth = 1.0
        if let t = toyNow, mind.isOn("novelty") {
            worth = toyFreshness[t] ?? 1
            toyFreshness[t] = max(0.2, worth - dt * fade)
        }
        if out.engaged || laserOn || brushOn || featherOn { engagedTime += dt * worth }
        // out of sight in the bag; little notes when she trots about by herself
        let alpha: Float = out.hidden ? 0 : 1
        if view.layer?.opacity != alpha { view.layer?.opacity = alpha }
        if out.anim == "run" && !out.engaged && mind.isOn("murmur") {
            murmurClock += dt
            if murmurClock > 5 { murmurClock = 0
                particles.emit(.note, at: headPoint(dx: 10, dy: 4), rise: 20, drift: 6, duration: 0.9, startScale: 0.3, endScale: 0.55) }
        }
        // favourite toys: time spent playing with each
        if laserDot { toyScores["laser", default: 0] += dt }
        if featherOn { toyScores["feather", default: 0] += dt }
        if brushOn && cursorOverHer { toyScores["brush", default: 0] += dt }
        if boxX != nil, out.clipBelow != nil, out.perchWindowID == nil { toyScores["box", default: 0] += dt; learn("boxSitter") }
        if let v = lastVacuum, abs(out.position.y - v.seatY) < 1, abs(out.position.x - v.x) < 12 {
            toyScores["vacuum", default: 0] += dt
            learn("vacuumRider")
            keep("vacuum", sticker: "vacuum")
        }
        // pomodoro: pop up once she's off the screen; animate the big head
        if headPending && brain.isAway { headPending = false; bigKici?.rise(meowing: pomo.stage == .calling) }
        bigKici?.update(dt: dt, mouse: NSEvent.mouseLocation)
        kiosk?.update(dt: dt, mouse: NSEvent.mouseLocation)
        appearanceClock += dt
        if appearanceClock > 0.1 { appearanceClock = 0; Appearance.shared.apply(mouse: NSEvent.mouseLocation) }
        // eating at her bowl: the pose draws the bowl, so the prop steps aside until she's done
        let eatingNow = out.anim == "eat" && hasBowl && abs(out.position.x - bowlX) < 70
        if eatingNow != eatingAtBowl { eatingAtBowl = eatingNow; refreshCareProps() }
        // the ball
        let ballPanelNow = out.ball.flatMap { ballKinds[$0.kind] } ?? ballPanel
        for p in [ballPanel] + Array(ballKinds.values) where p !== ballPanelNow || out.ball == nil { if p?.isShown == true && p?.isFading == false { p?.hide() } }
        if let b = out.ball {
            showBehindHer(ballPanelNow, at: b.position); ballPanelNow?.setRotation(b.angle); ballPanelNow?.setScale(b.size)
            floatField.yarn(at: b.kind == "yarn" ? b.position : nil)
        }
        // the prop she's knocking off
        for (kind, p) in knickPanels {
            if let k = out.knick, k.kind == kind { showBehindHer(p, at: k.position) } else if p.isShown { p.hide() }
        }
        if out.state != lastOut?.state {
            dirty = true
            if out.state == .napping { keep("nap") }
        }
        handle(out.events)
        if let tp = out.toy { showBehindHer(toyPanel, at: tp) } else if toyPanel?.isShown == true { toyPanel?.hide() }
        lastOut = out
        updateReflection(out)
        world.others = othersFor(Household.kici)
        residents.update(dt: dt, now: now) { [unowned self] n in
            var w = self.world
            w.others = self.othersFor(n)
            w.bowlFull = self.pendingMeal != nil && self.portions.contains(n)
            return w
        } events: { [unowned self] n, evs in self.residentEvents(n, evs) }
        quirksFrame(out, dt: dt, now: now)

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
            // playing as a guest: their own look at her age (sick is shown as it is)
            if let g = activeGuest, out.variant != "sick" { sheet = library.guestSheet(out.anim, guest: g, age: mind.stage) }
            else { sheet = library.sheet(out.anim, variant: out.variant) }
            frame = -1
            // dangling hangs far below its anchor (the scruff): give it room in the panel
            panelAnchor = out.anim == "dangle" ? CGPoint(x: baseAnchor.x, y: panelSize.height - spritePt * 0.35) : baseAnchor
            CATransaction.begin(); CATransaction.setDisableActions(true)
            view.anchorLayer.position = panelAnchor
            CATransaction.commit()
        }
        animTime += dt * out.animRate
        guard let sheet else { return }
        var f = sheet.loop ? Int(animTime * library.manifest.fps) % sheet.frames
                           : min(Int(animTime * library.manifest.fps), sheet.frames - 1)
        if out.anim == "basket" {                                    // in the basket: her head follows the pointer
            f = basketFrame(head: CGPoint(x: out.position.x, y: out.position.y + 40), mouse: NSEvent.mouseLocation, frames: sheet.frames)
        }
        if f != frame || facingRight != out.facingRight {
            frame = f
            facingRight = out.facingRight
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            view.spriteLayer.contents = sheet.image
            view.spriteLayer.contentsRect = sheet.contentsRect(f)
            view.spriteLayer.anchorPoint = sheet.anchor
            view.spriteLayer.transform = CATransform3DMakeScale(facingRight || out.anim == "basket" ? 1 : -1, 1, 1)
            dress(sheet: sheet, frame: f, facingRight: facingRight || out.anim == "basket")
            CATransaction.commit()
        }

        let origin = CGPoint(x: (shown.x - panelAnchor.x).rounded(), y: (shown.y - panelAnchor.y).rounded())
        panel.setFrameOrigin(origin)
        updateMask(out, origin: origin)
        updateHitTest(sheet, out: out)
        ambientParticles(out, dt: dt)

        // drop to 24 Hz when nothing is travelling (sprite rate is 24 fps anyway)
        let settled = !out.moving && !out.hunting && t >= fastTrackUntil && critterPanels.isEmpty && !laserOn && !brushOn
            && !featherOn && out.knick == nil && !(out.ball?.moving ?? false) && !(bigKici?.isUp ?? false) && !shopOpen
            && lastVisitor == nil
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
                keep("gift", sticker: "gift")
                metrics.engagement = min(1, metrics.engagement + 0.1)
                for i in 0..<3 { particles.emit(.heart, at: headPoint(dx: CGFloat(i * 14 - 14)), rise: 44, duration: 1.2) }
                dirty = true
            case .zoomiesOver:
                keep("zoomies", sticker: "zoomies")
            case .giftBatted, .breakReminder:
                break
            case .dream(let thing), .wish(let thing):
                think(thing)
            case .knockedOff:
                metrics.engagement = min(1, metrics.engagement + 0.02); dirty = true
            case .embarrassed:
                particles.emit(.sweat, at: headPoint(dx: 18, dy: 6), rise: -10, duration: 0.8)
            case .startled:
                particles.emit(.exclaim, at: headPoint(dy: 10), rise: 16, duration: 0.7, startScale: 0.4, endScale: 1.1)
            case .caughtRedHanded:
                particles.emit(.sweat, at: headPoint(dx: 18, dy: 6), rise: -10, duration: 0.8)
            case .forgave:
                particles.emit(.heart, at: headPoint(), rise: 36, duration: 1.1)
            case .askedForFood:
                think("bowl")
            case .watchedTV:
                learn("seenTV")
                if let o = world.active?.owner { tvSeen.insert(o); settings.set(Array(tvSeen), forKey: "tvSeen") }
            case .bagPounce:
                metrics.engagement = min(1, metrics.engagement + 0.02); dirty = true
                toyScores["bag", default: 0] += 10
            case .markedWindow(let id):
                learn("marked")
                if let w = world.windows.first(where: { $0.id == id }), !w.owner.isEmpty { spotScores[w.owner, default: 0] += 30 }
            case .arrivedAtShop:
                shopArrived()
            case .wantsWindow:
                showSkyWindow(for: 25)
            case .showedOff:
                particles.emit(.sparkle, at: headPoint(dy: 4), rise: 22, duration: 0.9)
            case .unstuck(let what):
                // keep a record (the last 50) so a stuck moment can be looked into afterwards
                let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                    .appendingPathComponent("kici", isDirectory: true)
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let url = dir.appendingPathComponent("stuck.log")
                let line = "\(ISO8601DateFormatter().string(from: Date())) \(what) windows \(world.windows.map { "\($0.id):\($0.owner):\(Int($0.frame.minX)),\(Int($0.frame.minY)),\(Int($0.frame.width))x\(Int($0.frame.height))" })\n"
                let old = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
                let lines = (old + line).split(separator: "\n", omittingEmptySubsequences: true).suffix(50)
                try? (lines.joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8)
            case .knickSaved:
                brain.huff(now: Date())
                earn(.savedKnick)
                metrics.engagement = min(1, metrics.engagement + 0.03); dirty = true
                particles.emit(.vein, at: headPoint(dx: 16, dy: 16), rise: 4, duration: 1.0, startScale: 0.3, endScale: 0.8, hold: true)
            case .featherCaught:
                keep("feather")
                metrics.engagement = min(1, metrics.engagement + 0.02); dirty = true
                toyScores["feather", default: 0] += 5
                if let f = featherToy { f.heldAt = f.tip
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak f] in f?.heldAt = nil } }
                particles.emit(.sparkle, at: headPoint(dy: 4), rise: 20, duration: 0.8)
            case .mealEaten:
                keep("meal", sticker: "meal"); streakTick(fed: true)
                if let meal = pendingMeal {
                    // the review: if she wasn't hungry, the burying scratch after she's eaten
                    if metrics.hunger > 0.85, mind.isOn("dinnerreview") { brain.afterThis("bury", 2.4) }
                    // too full to finish it: now and then a mouse comes and shares what's left, and she lets it
                    if metrics.hunger > 0.85, mind.isOn("mousedish"), Double.random(in: 0...1) < 0.35 {
                        let bx = bowlX
                        DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) { [weak self] in
                            self?.mice.shareDish(x: bx + 34, now: Date())
                        }
                    }
                    portions.remove(Household.kici)
                    if portions.isEmpty { pendingMeal = nil }                 // (the bowl's empty once everyone's had theirs)
                    bowlRefused = false; eat(meal, atBowl: true)
                    economy.mealEaten(dayKey: rules.dayKey(Date()))
                }
                learn("bowlSpot")
                refreshCareProps()
            case .bowlRefused:
                bowlRefused = true
                think("bowl")
                particles.emit(.sweat, at: headPoint(dx: 18, dy: 6), rise: -10, duration: 0.8)
            case .usedLitter(let protest, let at):
                if protest {
                    metrics.protestPile = true
                    poop?.show(at: at)
                } else if hasTray {
                    metrics.litterCount += 1
                    learn("litterHabit")
                } else {
                    poop?.show(at: at)
                }
                metrics.pendingPoop = true
                dirty = true
                refreshCareProps()
            case .ballBatted:
                keep("ball")
                learn("ballPlayer")
                toyScores["ball", default: 0] += 3
            case .ballLost:
                particles.emit(.sweat, at: headPoint(dx: 18, dy: 6), rise: -10, duration: 0.8)
            case .dockPounce:
                particles.emit(.exclaim, at: headPoint(dy: 10), rise: 14, duration: 0.7, startScale: 0.4, endScale: 1.0)
            case .warmSpot:
                particles.emit(.heart, at: headPoint(dy: 4), rise: 26, duration: 1.0)
            case .rolledOff:
                keep("cursornap", sticker: "cursornap")
                particles.emit(.vein, at: headPoint(dy: 8), rise: 10, duration: 1.4)
            case .pouncedDrop, .pouncedScroll:
                metrics.engagement = min(1, metrics.engagement + 0.01); dirty = true
                if Double.random(in: 0...1) < 0.15 { takePhoto(candid: true) }
            case .bedtimeNudge:
                particles.emit(.zzz, at: headPoint(dy: 8), rise: 26, duration: 1.6)
            case .mirrorHiss:
                keep("mirror", sticker: "mirror")
                particles.emit(.vein, at: headPoint(dy: 8), rise: 10, duration: 1.2)
                takePhoto(candid: true)
            case .mirrorCurious:
                particles.emit(.exclaim, at: headPoint(dy: 10), rise: 14, duration: 0.7, startScale: 0.4, endScale: 1.0)
            case .mirrorKnown:
                learn("mirror")
            case .trickRewarded:
                particles.emit(.sparkle, at: headPoint(dy: 4), rise: 18, duration: 0.7)
                metrics.engagement = min(1, metrics.engagement + 0.02); dirty = true
            case .trickLearned(let t):
                learn("trick_" + t)
                keep("trick", sticker: "trick")
                if Tricks.all.allSatisfy({ mind.knows("trick_" + $0.id) }) { keepsakes.award("alltricks", now: Date()) }
                for i in 0..<3 { particles.emit(.heart, at: headPoint(dx: CGFloat(i * 14 - 14)), rise: 40, duration: 1.2) }
            case .trickMissed:
                particles.emit(.scribble, at: headPoint(dy: 10), rise: 10, duration: 0.8)
            case .trickDone(let t):
                particles.emit(.sparkle, at: headPoint(dy: 4), rise: 18, duration: 0.8)
                metrics.engagement = min(1, metrics.engagement + 0.02); dirty = true
                if t == "highfive" { takePhoto(candid: true) }
            case .trickRefused:
                break
            // rev 15
            case .tailChase:
                if Double.random(in: 0...1) < 0.1 { DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) { self.takePhoto(candid: true) } }
            case .blep:
                if Double.random(in: 0...1) < 0.25 { DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { self.takePhoto(candid: true) } }
            case .humanSit:
                if Double.random(in: 0...1) < 0.2 { DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.takePhoto(candid: true) } }
            case .spooked:
                particles.emit(.exclaim, at: headPoint(dy: 12), rise: 16, duration: 0.8, startScale: 0.4, endScale: 1.2)
                particles.emit(.sweat, at: headPoint(dx: 14, dy: 6), rise: -6, duration: 0.9)
            case .tailLash:
                particles.emit(.vein, at: headPoint(dx: 14, dy: 14), rise: 6, duration: 1.4, startScale: 0.3, endScale: 1.0, hold: true)
            case .dustMotes:
                for i in 0..<6 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.45) {
                        self.particles.emit(.sparkle, at: self.headPoint(dx: CGFloat.random(in: -24...24), dy: CGFloat.random(in: 26...56)),
                                            rise: CGFloat.random(in: -6...10), drift: CGFloat.random(in: -10...10), duration: 1.1,
                                            startScale: 0.4, endScale: 0.7)
                    }
                }
            case .wantsOut:
                particles.emit(.note, at: headPoint(dy: 8), rise: 20, duration: 1.2)
            case .wentOut:
                break
            case .cameBackIn:
                keep("wentout", sticker: "wentout")
            case .mrrp:
                particles.emitText("mrrp?", at: headPoint(dy: 24))
            case .chirped(let n):
                particles.emitText(n % 2 == 1 ? "mrrp!" : "mrow?", at: headPoint(dy: 24))
                metrics.engagement = min(1, metrics.engagement + 0.02); dirty = true
                keep("talk")
            case .booped:
                particles.emit(.heart, at: headPoint(dy: 8), rise: 30, duration: 1.0)
            case .inNotch:
                particles.emit(.sparkle, at: headPoint(dy: -10), rise: -14, duration: 0.8)
            case .lickedCursor:
                particles.emit(.sparkle, at: headPoint(dx: lastOut?.facingRight == true ? 26 : -26, dy: 26), rise: 16, duration: 0.8)
            case .yowled:
                particles.emitText("MROWWW", at: headPoint(dy: 26), bubble: false, rise: 30, size: 15)
                keep("yowl")
            case .flopped, .parkour:
                break
            case .snagged:
                particles.emitText("!", at: headPoint(dy: 20))
            case .bathed:
                for i in 0..<4 { particles.emit(.sweat, at: headPoint(dx: CGFloat(i * 12 - 18), dy: 10), rise: -10, duration: 0.9) }
                keep("bath", sticker: "bath")
            case .clappedAtFly(let p):
                if fly.swat(at: p) {
                    keep("fly", sticker: "fly")
                    particles.emit(.sparkle, at: headPoint(dy: 30), rise: 20, duration: 0.8)
                    brain.lickLips(now: Date())
                }
            case .drank: keep("drank")
            case .kibble:
                for i in 0..<3 { particles.emit(.sparkle, at: headPoint(dx: CGFloat(i * 10 - 10), dy: -30), rise: 6, duration: 0.6, startScale: 0.3, endScale: 0.5) }
                metrics.hunger = max(0, metrics.hunger - 0.02); dirty = true
            case .tankPaw: keep("tank")
            case .nibbled: keep("plant")
            case .spilledSoil:
                if let x = homeProps.placed["plant"] { soilPanel?.show(at: CGPoint(x: x + 26, y: world.screen.minY)) }
            case .hairball:
                puddlePanel?.show(at: CGPoint(x: lastOut?.position.x ?? shown.x + 24, y: world.screen.minY)); puddleX = lastOut?.position.x
            case .tippedTrash: homeProps.trashDown = true
            case .rummaged: keep("trash")
            case .pouncedBump: keep("blanket")
            case .caughtWindup:
                windup = nil; keep("windup", sticker: "windup")
            case .poppedBubble(let p):
                if floatField.pop(near: p) != nil { particles.emit(.sparkle, at: headPoint(dy: 34), rise: 10, duration: 0.6) }
            case .ballMelted:
                break
            case .yarnDone:
                ballKinds["yarn"]?.fadeOut(); floatField.fadeStrand()
            case .ballPutAway, .toyPutAway:
                break
            case .tugWon:
                particles.emitText("mine!", at: headPoint(dy: 24)); keep("tug")
            case .tugLost:
                keep("tug")
            case .foundTreat:
                hiddenTreat = nil; treatPanel?.hide()
                metrics.hunger = max(0, metrics.hunger - 0.04); metrics.engagement = min(1, metrics.engagement + 0.03); dirty = true
                keep("treathunt"); brain.lickLips(now: Date())
            case .hissedAt(let o): catsQuarrel(Household.kici, o, particles, headPoint())
            case .groomedWith(let o): catsGetOn(Household.kici, o, particles, headPoint())
            case .beckoned, .rebuffed: break
            case .inBasket, .outOfBasket:
                break                                                 // (the basket menu follows brain.isInBasket)
            case .scratched:
                learn("postScratcher")
                metrics.engagement = min(1, metrics.engagement + 0.02); dirty = true
                toyScores["post", default: 0] += 10
                particles.emit(.sparkle, at: headPoint(dy: -4), rise: 18, duration: 0.8)
            case .fetched:
                keep("fetch", sticker: "fetch")
                learn("fetcher")
                earn(.fetched)
                metrics.engagement = min(1, metrics.engagement + 0.03); dirty = true
                toyScores["toy", default: 0] += 20
                for i in 0..<2 { particles.emit(.heart, at: headPoint(dx: CGFloat(i * 16 - 8)), rise: 36, duration: 1.1) }
            case .mouseMissed:
                keep("mice")
                toyScores["mice", default: 0] += 15
                particles.emit(.sweat, at: headPoint(dx: 20, dy: -4), rise: -14, duration: 0.8)
            case .birdMissed:
                keep("birds")
                toyScores["birds", default: 0] += 15
                particles.emit(.vein, at: headPoint(dx: 16, dy: 16), rise: 4, duration: 1.0, startScale: 0.3, endScale: 0.8, hold: true)
            case .laserSpotted:
                keep("laser")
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
        if visitorPanel?.onClick == nil { visitorPanel?.onClick = { [weak self] in self?.visitorCat.clicked() } }
        let guest = GuestCat.named(o.name) ?? VisitorDirector.stray
        visitorPanel?.update(kind: "", anim: o.anim, position: o.position, facingRight: o.facingRight, clipBelow: o.clipBelow,
                             dt: dt, variant: "visitor", rate: o.animRate, guest: guest)
        visitorPanel?.setHidden(o.hidden)
        visitorPanel?.updateHit(mouse: NSEvent.mouseLocation)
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
            if brushStrokes == 6 { keep("brush") }
            brain.lean(now: now)
            particles.emit(.purr, at: headPoint(dx: -22, dy: -30), rise: 10, drift: -8, duration: 0.7)
            if brushStrokes % 2 == 0 && brushGain < 0.15 {
                metrics.engagement = min(1, metrics.engagement + 0.02); brushGain += 0.02; dirty = true
            }
            if let s = brushSessionStart, now.timeIntervalSince(s) > 8 {
                brain.nip(now: now)
                brain.annoyed(now: now)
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
        // while you're not looking she gets up to things (sooner, the more of a menace she is)
        let lapse = 600 - 480 * mind.trait("mischief")
        if idle >= lapse {
            if !idleMischiefDone, mind.trait("mischief") >= 0.3 { idleMischiefDone = true; brain.mischief(now: Date()) }
        } else if idle < 3 {
            if idleMischiefDone { brain.caught(now: Date()) }
            idleMischiefDone = false
        }
        if idle >= 600 {
            if awaySince == nil { awaySince = Date().addingTimeInterval(-idle) }
        } else if let since = awaySince, idle < 3 {
            awaySince = nil
            let away = Date().timeIntervalSince(since)
            brain.welcomeBack(hungry: metrics.hunger < 0.3 && away > 2 * 3600, now: Date())
            holdGrudgeIfAway(away)
            // your schedule: when you tend to stop for the day (a running average of when long absences begin)
            if away > 4 * 3600 {
                let c = Calendar.current.dateComponents([.hour, .minute], from: since)
                let stop = Double(c.hour ?? 0) + Double(c.minute ?? 0) / 60
                let old = settings.object(forKey: "usualStop") as? Double
                settings.set(old.map { $0 * 0.7 + stop * 0.3 } ?? stop, forKey: "usualStop")
                learn("schedule")
            }
            // a bored cat left alone: something will be on the floor
            if away > 1800, metrics.engagement < 0.4 { brain.leaveMess(now: Date()) }
        }
        lastSeenAt = Date()
        // packing up: several windows closing in a minute reads as you leaving
        let ids = Set(world.windows.map(\.id))
        let closed = lastWindowIDs.subtracting(ids).count
        if closed > 0 { windowsGone += Array(repeating: Date(), count: closed) }
        windowsGone = windowsGone.filter { Date().timeIntervalSince($0) < 60 }
        if windowsGone.count >= 4 { windowsGone = []; brain.packing(now: Date()) }
        lastWindowIDs = ids
        // television: a video app in front that she hasn't seen before
        if let a = world.active, PetController.videoApps.contains(a.owner), !tvSeen.contains(a.owner) {
            brain.watchTV(windowID: a.id, now: Date())
        }
        // tray liners: one scoops the tray for you when it gets too dirty
        if hasTray, PetRules.litterTooDirty(count: metrics.litterCount, finicky: mind.trait("finicky")) || metrics.protestPile,
           (economy.stock["liner"] ?? 0) > 0, economy.use("liner") { scoop() }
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
