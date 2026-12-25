import Foundation
import CoreGraphics

/// A normal application window, in Cocoa global coordinates (origin bottom-left of the primary screen).
public struct TrackedWindow: Equatable, Sendable {
    public var id: Int
    public var frame: CGRect
    public var owner: String
    public init(id: Int, frame: CGRect, owner: String = "") {
        self.id = id; self.frame = frame; self.owner = owner
    }
}

public struct WorldSnapshot: Sendable {
    /// visibleFrame of the screen the pet is on (above the Dock, below the menu bar). Its bottom is the floor.
    public var screen: CGRect
    /// Frontmost window of the frontmost other app, or nil (desktop, our own UI, nothing open).
    public var active: TrackedWindow?
    /// Every on-screen normal window, front to back.
    public var windows: [TrackedWindow]
    /// Mouse location (global Cocoa coordinates), for hunting.
    public var cursor: CGPoint?
    /// True while her perch window is being tracked every frame (a drag), so its velocity is real.
    public var perchTracked = false
    /// Mice she can see (from MouseDirector).
    public var mice: [MouseInfo] = []
    /// Perched birds (from BirdDirector); she has to notice them first.
    public var birds: [MouseInfo] = []
    /// Laser pointer dot, while it's switched on (nil when off, even if the pointer is in hand).
    public var laser: CGPoint?
    /// A notification banner on screen (top-right), if any.
    public var banner: CGRect?
    /// The robot vacuum, while one is out (from VacuumDirector).
    public var vacuum: VacuumInfo?
    /// Local time of day in hours (0..<24), for her daily rhythm.
    public var hour: Double?
    /// The patch of sunlight on the floor (x range), in daylight hours.
    public var sunbeam: ClosedRange<CGFloat>?
    /// The feather on the end of the wand, while it's in hand.
    public var feather: CGPoint?
    /// The cardboard box on the floor (its centre x) and how high its front rim is.
    public var box: CGFloat?
    public var boxRim: CGFloat = 40
    /// The visitor cat, and how well she knows it (0...1).
    public var visitor: VisitorInfo?
    /// Somewhere a guest is already using (the box, the sunbeam): she leaves it to them.
    public var friendship: Double = 0
    /// Favourites (kept by the app): her favourite toy, and her favourite app's window if it's on screen.
    public var favouriteToy: String?
    public var favouriteWindowID: Int?
    /// The scratching post on the floor (its centre x), if it's out.
    public var post: CGFloat?
    /// Her bowl (where you put it) and whether there's a meal in it; her litter tray.
    public var bowl: CGPoint?
    public var bowlFull = false
    public var litter: CGPoint?
    /// The game world's time of day and weather (random, changes every two hours).
    public var night: Bool?
    public var weather: WorldClock.Weather?
    /// It's hot (the weather, or the Mac itself is running hot): she sleeps sprawled out.
    public var hot = false
    /// The paper bag on the floor, and the little window she watches the weather through (centre x).
    public var bag: CGFloat?
    public var skyWindow: CGFloat?
    /// Rev 14. Where you're scrolling (the cursor, while the wheel or trackpad moves; nil otherwise) and how
    /// fast (pt/s); where you're dragging something (nil when not); the floor mirror; the battery
    /// (0...1, nil on a Mac without one) and whether it's on power; whether it's past your bedtime.
    public var scrollPoint: CGPoint?
    public var scrollSpeed: CGFloat = 0
    public var drag: CGPoint?
    public var mirror: CGFloat?
    public var battery: Double?
    public var onPower = true
    public var pastBedtime = false
    /// -1: the charger's on the left of the screen (MagSafe), 1: right.
    public var chargerSide: CGFloat = -1
    /// Rev 15: a guest's puddle on the floor (its x), if there is one.
    public var puddle: CGFloat?
    /// Rev 19: a fly buzzing about; music playing (and too loud); dinner due soon; her claws want trimming.
    public var fly: CGPoint?
    public var music = false
    public var loud = false
    public var mealSoon = false
    public var clawsLong = false
    /// Her home: the props out on the floor (id -> centre x), the wind-up mouse, the bump under the
    /// blanket, and bubbles in the air.
    public var props: [String: CGFloat] = [:]
    public var windup: CGPoint?
    public var blanketBump: CGFloat?
    public var bubbles: [CGPoint] = []
    /// The hammock, slung under a window: which window, and where she lies in it.
    public var hammock: (window: Int, seat: CGPoint)?
    /// A treat you've hidden somewhere for her to sniff out.
    public var hiddenTreat: CGPoint?
    /// Rev 20: where her toys are standing (a window top or ledge id; missing = the floor), by name:
    /// "box", "post", "mirror", "bag", "blanket", and her home things by their shop id.
    public var surfaceOf: [String: Int] = [:]
    /// Rev 24: the other cats of the household who are out (for waiting at the bowl, and getting on).
    public var others: [OtherCat] = []

    public init(screen: CGRect, active: TrackedWindow?, windows: [TrackedWindow] = [], cursor: CGPoint? = nil) {
        self.screen = screen
        self.active = active
        var ws = windows
        if let a = active {
            if let i = ws.firstIndex(where: { $0.id == a.id }) { ws[i] = a } else { ws.insert(a, at: 0) }
        }
        self.windows = ws
        self.cursor = cursor
    }

    public var frames: [Int: CGRect] { Dictionary(windows.map { ($0.id, $0.frame) }, uniquingKeysWith: { a, _ in a }) }

    /// Replace one window's frame (fast tracking of the perch while it is dragged).
    public mutating func update(id: Int, frame: CGRect) {
        if let i = windows.firstIndex(where: { $0.id == id }) { windows[i].frame = frame }
        if active?.id == id { active?.frame = frame }
    }
}

/// Another cat of the household, as this one sees it.
public struct OtherCat: Equatable, Sendable {
    public var name: String
    public var position: CGPoint
    public var dominance: Double
    /// How this cat feels about her (-1...1), and how she feels about this cat.
    public var myAffinity: Double
    public var herAffinity: Double
    public var eating: Bool
    public var moving: Bool
    public init(name: String, position: CGPoint, dominance: Double, myAffinity: Double, herAffinity: Double, eating: Bool, moving: Bool) {
        self.name = name; self.position = position; self.dominance = dominance
        self.myAffinity = myAffinity; self.herAffinity = herAffinity; self.eating = eating; self.moving = moving
    }
}

public enum BrainEvent: Equatable, Sendable {
    case dropped(height: CGFloat)    // landed after being carried and let go
    case flung(speed: CGFloat)       // launched off a window that stopped suddenly, now landed
    case rubbed                      // cheek rub done: petting bonus window opens
    case greeted(hungry: Bool)
    case mouseMissed                 // a mouse got away (they always do)
    case birdMissed                  // a bird flew off (they always do)
    case laserSpotted                // she saw the laser dot appear (first sighting: scurry)
    case laserLost                   // the dot vanished in front of her: where did it go?
    case laserForgotten              // a minute without the dot: lost interest
    case found                       // her hiding spot was found
    case quakeOver                   // the shaking stopped: hiss and leave
    case breakReminder               // she sat down to stare at you
    case called(ignored: Bool)
    case giftOffered, giftAccepted, giftBatted
    case dream(String)                 // napping: a thought bubble of something she met recently
    case wish(String)                  // a bit bored: a thought bubble of her favourite toy
    case zoomiesOver
    case knockedOff                    // pushed it right off the edge
    case knickSaved                    // you rescued it first
    case featherCaught
    case fetched                       // brought the toy back to you
    case ballBatted                    // whack
    case ballLost                      // it rolled off the screen
    case scratched                     // a good scratch on the post
    // rev 14
    case dockPounce, warmSpot, rolledOff, pouncedDrop, pouncedScroll, bedtimeNudge
    case mirrorHiss, mirrorCurious, mirrorKnown
    case trickRewarded(String), trickLearned(String), trickMissed, trickDone(String), trickRefused
    // rev 15
    case tailChase, blep, humanSit, spooked, tailLash, dustMotes, wantsOut, wentOut, cameBackIn
    // rev 16
    case inBasket, outOfBasket
    // rev 19
    case mrrp, chirped(Int), booped, inNotch, lickedCursor(CGPoint), yowled, flopped, snagged, parkour, bathed
    case clappedAtFly(CGPoint)
    case tugWon, tugLost, foundTreat
    case ballPutAway, yarnDone, toyPutAway
    // rev 24: with the other cats
    case hissedAt(String), beckoned(String), rebuffed(String), groomedWith(String)
    case ballMelted, drank, kibble, tankPaw, nibbled, spilledSoil, hairball, tippedTrash, rummaged, pouncedBump
    case caughtWindup, poppedBubble(CGPoint)
    case mealEaten                     // she got to the bowl and started on it
    case bowlRefused                   // she won't eat with the bowl there
    case usedLitter(protest: Bool, at: CGPoint)
    case embarrassed                   // a miss or a tumble: she washes as if nothing happened
    case startled                      // a window jumped
    case caughtRedHanded               // you came back while she was up to something
    case forgave                       // the grudge is over
    case askedForFood
    case watchedTV
    case bagPounce
    case markedWindow(Int)             // cheek-rubbed a window: it's hers now
    case arrivedAtShop
    case wantsWindow                   // she'd like to look out at the weather: show her the window
    case showedOff
    case unstuck(String)               // the safety net fired: she was turning round on the spot (what she was doing)
}

public struct BrainOutput: Equatable, Sendable {
    public var anim: String
    public var variant: String
    public var facingRight: Bool
    /// Logical anchor (pt): paws for ground anims, wall line for "climb", window corner for "scramble".
    public var position: CGPoint
    public var state: PetState
    public var moving: Bool
    /// The window under her is being moved right now (render should follow it without lag).
    public var riding: Bool
    /// Window she is standing/hanging/climbing on, if any.
    public var perchWindowID: Int?
    public var hunting: Bool
    public var held = false
    public var events: [BrainEvent] = []
    /// The gift toy's base point, if one is out.
    public var toy: CGPoint?
    /// Hide sprite pixels inside this rect (she's behind a window).
    public var occluder: CGRect?
    /// Hide sprite pixels below this y (she's sitting inside a small window).
    public var clipBelow: CGFloat?
    /// Playback-rate multiplier for the current anim (run/climb cycles follow her actual speed).
    public var animRate: Double = 1
    /// She has something to do (you, the laser, prey, the vacuum, the cursor, a call, a gift): engagement rises.
    public var engaged = false
    /// The pen or mug she's pushing off a window (or that's falling / lying where it landed).
    public var knick: PropOutput?
    /// The ball: where it is (bottom of the ball) and how far it has rolled round (radians).
    public var ball: BallOutput?
    /// Out of sight (inside the paper bag).
    public var hidden = false
}

public final class PetBrain {
    public struct Wall: Equatable, Sendable {
        public var windowID: Int
        public var wallX: CGFloat
        public var catOnLeft: Bool   // which side of the edge line the cat hangs on
        public var edgeIsMin: Bool
    }

    public enum Place: Equatable, Sendable {
        /// Standing on the floor (windowID 0, offset = x) or a window top (offset from its minX).
        case surface(windowID: Int, offset: CGFloat)
        case jump(from: CGPoint, to: CGPoint, t: Double, duration: Double, height: CGFloat,
                  nearMiss: Bool, cornerX: CGFloat?, windowID: Int)
        case wallLeap(from: CGPoint, to: CGPoint, t: Double, wall: Wall)
        case wall(Wall)
        /// Near miss: hanging from a window's top corner, scrambling up.
        case hang(windowID: Int, cornerOffset: CGFloat, catOnLeft: Bool, until: Date)
        case air(vx: CGFloat, vy: CGFloat)
        /// Carried by the scruff (position = the scruff point, under the cursor).
        case held
        /// Riding the robot vacuum (offset from its centre).
        case vacuum(offset: CGFloat)
        /// Sitting in the cardboard box, peeking over the rim.
        case cardboard(until: Date)
        /// Sick: climbing slowly down a window's side edge, then dropping the last bit.
        case descend(Wall, stopY: CGFloat)
        /// If it fits, she sits: loafing inside a small window, low wall hiding her body.
        case boxed(windowID: Int, offset: CGFloat, until: Date)
        /// Curled up asleep on the cursor.
        case curled(at: CGPoint)
        /// Sitting in the basket (the basket menu is open).
        case basket(at: CGPoint)
        /// Held in a pose at a fixed point: hanging from the notch, bridging two windows. `anchor` is the
        /// window it hangs on (she drops if it goes), or a negative tag for the screen.
        case posed(at: CGPoint, anchor: Int, anim: String)
    }

    public struct Tuning: Sendable {
        public var nav = NavTuning()
        public var gravity: CGFloat = 2600
        public var climbAnchorHeight: CGFloat = 34  // climb anchor above the paws line
        public var nearMissChance: Double = 0.3
        public var nearMissMinDist: CGFloat = 160
        public var hangDuration: ClosedRange<Double> = 0.8...1.2
        public var settleDelay: Double = 0.45       // window still this long = it has settled
        public var glareDuration: Double = 2.2
        public var idleEvery: ClosedRange<Double> = 5...12
        /// Idle repertoire: animation, seconds (whole loops of the strip), weight, allowed when sad.
        public var idles: [(anim: String, seconds: Double, weight: Double, whenSad: Bool)] = [
            ("groom", 3.0, 3.0, true), ("stretch", 2.0, 2.0, false), ("yawn", 1.5, 2.0, true),
            ("scratch", 2.0, 1.5, true), ("roll", 3.0, 1.0, false), ("knead", 3.0, 1.5, false),
            ("lookaround", 3.0, 2.5, true), ("sneeze", 1.25, 0.7, true), ("slowblink", 2.0, 1.5, false),
            ("sploot", 6.0, 1.0, true), ("chatter", 2.0, 1.0, false),
            ("earclean", 2.4, 1.2, true), ("toenibble", 2.4, 0.8, true),
        ]
        public var napCheckAfter: ClosedRange<Double> = 40...90
        public var napChance: Double = 0.35
        public var napDuration: ClosedRange<Double> = 60...180
        public var wanderEvery: ClosedRange<Double> = 8...20
        public var boredAfter: ClosedRange<Double> = 15...35
        public var huntGiveUp: Double = 3
        public var huntMax: Double = 45
        public var crouchEnter: CGFloat = 130        // cursor this close (x) and near/above the top: crouch
        public var crouchBelow: CGFloat = 110        // ...and no further than this below the top
        public var crouchBreak: CGFloat = 210        // crouch holds until the cursor is this far away...
        public var crouchBreakTime: Double = 0.5     // ...for this long
        public var minCrouch: Double = 0.5
        public var windup: ClosedRange<Double> = 0.35...0.7   // butt wiggle before the pounce
        public var pounceReach: CGFloat = 220        // cursor above the top within this: pounce
        public var followDeadZone: CGFloat = 80      // ignore cursor moves smaller than this
        public var reaction: ClosedRange<Double> = 0.25...0.6
        public var approachGap: CGFloat = 55         // stop this short of the cursor
        public var stalkSpeed: CGFloat = 70
        /// Gaits (pt/s; nav.runSpeed is the ordinary run). Every trip gets its own pace from these.
        public var walkSpeed: CGFloat = 110
        public var trotSpeed: CGFloat = 200
        public var sprintSpeed: CGFloat = 1000
        /// Momentum: how fast she gets up to speed, and how hard she brakes into a stop.
        public var accel: CGFloat = 3200
        public var brake: CGFloat = 4500
        /// Pace of an ordinary trip, as a multiple of the run; long trips (>dashMinDist) dash sometimes.
        public var tripPace: ClosedRange<Double> = 0.8...1.25
        public var dashChance: Double = 0.2
        public var dashMinDist: CGFloat = 450
        public var runAbove: CGFloat = 220           // further than this: run instead of stalk
        public var scruffDrop: CGFloat = 55            // scruff-to-paws when dangling (set from the manifest)
        public var highDrop: CGFloat = 300             // dropped from higher than this: glare
        public var gentleDrop: CGFloat = 60            // set down from lower than this: happy
        public var flingSpeed: CGFloat = 1300          // window stopping from this speed launches her
        public var rubStill: Double = 2.0              // cursor parked this long next to her: cheek rub
        public var rubCooldown: Double = 30
        public var rubBonus: Double = 6                // seconds after the rub that petting counts double
        public var giftEvery: ClosedRange<Double> = 1200...2400
        public var giftEngagement: Double = 0.7
        public var giftPatience: Double = 60           // then she bats it away
        public var mopeSpeed: CGFloat = 45
        public var mopeEvery: ClosedRange<Double> = 8...16
        /// Dot on this long before she stops scurrying and starts stalking (crouch, wiggle, pounce).
        public var laserStalkAfter: Double = 2.5
        /// From a surface she'll leap this far up at the dot, or pounce this far down onto it.
        public var laserReachUp: CGFloat = 170
        public var laserReachDown: CGFloat = 260
        /// Within this distance (and on her surface) she stalks rather than scurries.
        public var laserNear: CGFloat = 150
        public var laserCrouch: ClosedRange<Double> = 0.5...1.1
        public var laserWindup: ClosedRange<Double> = 0.3...0.6
        /// Dot switched off within this distance of her: she saw it vanish and searches hard.
        public var laserSawVanish: CGFloat = 320
        /// Frantic searching lasts this long, then she sits and stares at the spot.
        public var laserSearch: Double = 12
        /// Interest is gone after this long without seeing the dot.
        public var laserForget: Double = 60
        public var boxMax = CGSize(width: 480, height: 360)
        public var boxMin = CGSize(width: 110, height: 90)
        public var boxStay: Double = 45
        public var hideMax: Double = 300
        /// Robot vacuum: she boards it from the floor within this range (and runs over if it's further),
        /// and hops off when it's this close to the edge it's leaving by.
        public var vacuumBoardRange: CGFloat = 230
        public var vacuumHopOff: CGFloat = 230
        public var spinTime: Double = 0.5
        /// Up on a window when it comes: chance she gets down for a ride.
        public var vacuumKeenChance = 0.75
        /// Bottom-edge hiding: how far below the floor she sinks (only her ears and eyes peek over).
        public var peekSink: CGFloat = 44
        public var stareMax: Double = 180
        public var quakeReversals = 3
        public var vomitEvery: Double = 9
        public var vomitDuration: Double = 1.5
        public init() {}
    }

    struct Hunt {
        enum Mode { case watch, crouch, windup }
        var started: Date
        var mode: Mode = .watch
        var since: Date
        var goalX: CGFloat?
        var pending: (x: CGFloat, at: Date)?
        var running = false
        var lostSince: Date?
        var farSince: Date?
        var anim = "sit"
    }

    public var tuning = Tuning()
    /// Menu toggle: she leaves gifts on her own.
    public var giftsEnabled = true
    public internal(set) var place: Place = .surface(windowID: 0, offset: 0)
    public internal(set) var position: CGPoint
    public internal(set) var facingRight = true
    public internal(set) var state: PetState = .roaming
    public internal(set) var napUntil: Date?
    public internal(set) var plan: [Move]?

    var planTarget: Int?
    var planSurfaces: [Surface] = []
    var oneShot: (anim: String, until: Date)?
    var idleSince: Date?
    var nextGroomAt: Date?
    var groomUntil: Date?
    var idleAnim: String?
    var lastIdle: String?
    var nextNapCheckAt: Date?
    var boredAt: Date?
    var hunt: Hunt?
    var wanderTarget: CGFloat?
    var wanderSpeed: CGFloat = 110
    var nextWanderAt: Date?
    var nextVomitAt: Date?
    var vomitUntil: Date?
    var perchID: Int?
    var perchRect: CGRect?
    var perchMovedAt: Date?
    var riding = false
    var events: [BrainEvent] = []
    enum Landing { case drop(fromY: CGFloat), fling(speed: CGFloat) }
    var landing: Landing?
    var perchVel = CGVector.zero
    var perchSampleAt: Date?
    var lastCursor: CGPoint?
    var cursorStillSince: Date?
    var rubTarget: CGFloat?
    var rubCooldownUntil: Date?
    var rubBonusUntil: Date?
    var pendingGreet: (anim: String, hungry: Bool, until: Date)?
    var nextGiftAt: Date?
    var giftForced = false
    struct Toy { var windowID: Int; var offset: CGFloat; var air: CGVector?; var pos: CGPoint
                         var offeredAt: Date; var batted = false; var removeAt: Date?
                         /// Let go right at the edge of the screen, moving out: it's going away (rev 22).
                         var tossedAway = false }

    /// You let go of something at `p` moving at `v`: was that throwing it off the screen? Only if you let
    /// go right at the edge (or beyond it), moving outward. Anything else stays on the screen.
    public func throwsAway(at p: CGPoint, velocity v: CGVector, screen s: CGRect) -> Bool {
        if p.x < s.minX || p.x > s.maxX { return true }
        return (p.x < s.minX + 40 && v.dx < -250) || (p.x > s.maxX - 40 && v.dx > 250)
    }
    var toy: Toy?
    var batPending = false
    var nextMopeAt: Date?
    var mopeTarget: CGFloat?
    var oneShotQueue: [(String, Double)] = []
    var chasingMouse = false
    var chasingBird = false
    var birdFirstSeen: [Int: (seen: Date, delay: Double)] = [:]
    var mousePounceAt: Date?
    var callTarget: (point: CGPoint, until: Date, eager: Bool)?
    var callStartsAt: Date?         // she heard you; she'll come in her own time
    struct Laser {
        enum Mode { case chase, crouch, windup, search, stare }
        var mode: Mode = .chase
        var onSince: Date?              // dot continuously visible since
        var lastSeen: CGPoint
        var lastSeenAt: Date
        var until: Date = .distantPast  // crouch / windup / next search beat
        var searchSince: Date?
        var searchX: CGFloat?
        var dartSpeed: CGFloat = 300
    }
    var laser: Laser?
    /// Current ground speed (momentum) and whether she stepped this frame.
    var groundSpeed: CGFloat = 0
    var groundDir: CGFloat = 0
    var stepped = false
    /// Pace multiplier for the current trip (picked when a route is planned).
    var tripPace: CGFloat = 1
    /// She's in a hurry (laser, mice, birds, an eager call): sprint legs, faster climbs and jumps.
    var rushUntil: Date = .distantPast
    var rushing = false
    var laserAnim: String?
    var life = Life()
    /// Her traits, what she's learned, her age (set by the app; see Mind).
    public var mind = Mind()
    static let vacuumID = -2           // windowID tag for a jump aimed at the vacuum's lid
    var habits = Habits()
    var moods = Moods()
    var quirks = Quirks()
    /// She hopped out of the basket because food was put out (the menu stays open for you).
    public internal(set) var leftBasketForFood = false
    var lastFacingOut = true
    var lastFlipAt = Date.distantPast
    var home = Home()
    var social = Social()
    static let hammockID = -42
    var habitsEngaged = false
    var lowBattery = false
    var chargerSide: CGFloat = -1
    var spinUntil: Date?
    var vacuumWasTurning = false
    var vacuumDone: Set<Int> = []      // rides she's finished (she doesn't get back on as it leaves)
    var vacuumKeen: [Int: Bool] = [:]  // decided once per vacuum: worth getting down for?
    var seenWindows: Set<Int>?
    var boxTarget: (id: Int, until: Date)?
    var bannerSwatAt: Date?
    var bannerSeen = false
    struct Hide { var windowID: Int; var fromLeft: Bool; var since: Date; var hidden = false
                          var edgeX: CGFloat = 0
                          var peekaboo = false
                          static let edge = -1 }      // windowID for "below the bottom edge of the screen"
    var hide: Hide?
    var hideEdgeOnly = false      // debug: skip the windows, use the bottom edge
    var stareUntil: Date?
    var quakeSigns: [(Date, Int)] = []
    var quaking = false
    var fleeFrom: (id: Int, until: Date)?
    var cachedMap: SurfaceMap?
    var cachedWindows: [TrackedWindow] = []
    let random: (ClosedRange<Double>) -> Double

    public init(position: CGPoint, state: PetState = .roaming, napUntil: Date? = nil,
                random: @escaping (ClosedRange<Double>) -> Double = { Double.random(in: $0) }) {
        self.position = position
        self.place = .surface(windowID: 0, offset: position.x)
        self.random = random
        if state == .napping, let u = napUntil, u > Date() {
            self.state = .napping; self.napUntil = u
        }
    }

    /// Transient full-body animation (eat, hiss, happy). Movement pauses while it plays.
    public func play(_ anim: String, for seconds: Double, now: Date) {
        guard case .surface = place else { return }
        if state == .sick && anim != "vomit" { return }
        hunt = nil
        oneShot = (anim, now.addingTimeInterval(seconds))
    }

    public var isPlayingOneShot: Bool { oneShot != nil }

    public func wake(now: Date) {
        guard state == .napping else { return }
        state = isPerched ? .resting : .roaming
        napUntil = nil
        idleSince = now
    }

    public var isPerched: Bool {
        if case .surface(let id, _) = place { return id != 0 }
        return false
    }

    public var isHunting: Bool { hunt != nil }

    /// Make her bored right now (debug/test hook).
    public func forceBored(now: Date) { boredAt = now }

    // MARK: - interactions

    /// Carry her: call every frame with the scruff point under the cursor.
    public func hold(at p: CGPoint, now: Date) {
        if place != .held {
            // picked up from where she'd settled to sleep: she'll go straight back
            if state == .napping, mind.isOn("returnspot"), case .surface(let sid, _) = place { life.m.returnTo = (sid, position.x) }
            place = .held
            hunt = nil; plan = nil; oneShot = nil; rubTarget = nil; riding = false
            if state == .napping { napUntil = nil }
            if state != .sick { state = .roaming }
        }
        position = p
    }

    public var isHeld: Bool { place == .held }

    /// Let go, with the cursor's velocity (pt/s).
    public func release(velocity v: CGVector, now: Date) {
        guard place == .held else { return }
        position.y -= tuning.scruffDrop
        landing = .drop(fromY: position.y)
        place = .air(vx: max(-900, min(900, v.dx * 0.6)), vy: max(-600, min(700, v.dy * 0.6)))
    }

    /// Petting right after a cheek rub counts double.
    public func rubBonusActive(now: Date) -> Bool { rubBonusUntil.map { now < $0 } ?? false }

    /// The user is back after a long time away.
    public func welcomeBack(hungry: Bool, now: Date) {
        pendingGreet = (hungry ? "glare" : "tailup", hungry, now.addingTimeInterval(30))       // tail up, tip fluttering
        if state == .napping { wake(now: now) }
    }

    public func acceptGift(now: Date) {
        guard let t = toy, !t.batted else { return }
        toy = nil
        events.append(.giftAccepted)
        if case .surface = place, state != .sick { oneShot = ("happy", now.addingTimeInterval(1.2)) }
    }

    /// Debug/test hook: offer a gift at the next opportunity.
    public func forceGift(now: Date) { nextGiftAt = now; giftForced = true }

    /// Play several full-body animations back to back (e.g. beg, then eat).
    public func playSequence(_ seq: [(String, Double)], now: Date) {
        guard let first = seq.first else { return }
        play(first.0, for: first.1, now: now)
        if oneShot != nil { oneShotQueue = Array(seq.dropFirst()) }
    }

    /// Queue another full-body animation after the one that's playing (e.g. the burying scratch after a meal).
    public func afterThis(_ anim: String, _ seconds: Double) {
        guard oneShot != nil else { return }
        oneShotQueue.append((anim, seconds))
    }

    /// "kici!": come to the surface under this point. With low engagement she may just look.
    public func call(to p: CGPoint, ignore: Bool, eager: Bool = false, delay: Double = 0, now: Date) {
        if state == .napping { wake(now: now) }
        events.append(.called(ignored: ignore))
        if ignore { oneShot = ("lookaround", now.addingTimeInterval(2.0)); return }
        callTarget = (p, now.addingTimeInterval(20 + delay), eager)
        callStartsAt = delay > 0.05 ? now.addingTimeInterval(delay) : nil
        hunt = nil; rubTarget = nil
    }

    /// Belly trap: she was rolled over and got her belly touched.
    public func bellyTrap(now: Date) {
        oneShot = ("bunnykick", now.addingTimeInterval(1.5))
        idleAnim = nil
        state = isPerched ? .resting : .roaming
        groomUntil = nil
    }

    /// Being brushed: lean into it (call per stroke).
    public func lean(now: Date) {
        guard case .surface = place, state != .sick else { return }
        hunt = nil
        if state == .napping { wake(now: now) }
        oneShot = ("headbump", now.addingTimeInterval(0.9))
    }

    /// Too much brushing: a quick nip.
    public func nip(now: Date) {
        guard case .surface = place else { return }
        oneShot = ("hiss", now.addingTimeInterval(1.0))
    }

    /// Nobody has played with her for ages: go and hide behind a window.
    public func startHiding(now: Date, edgeOnly: Bool = false) {
        guard hide == nil, state != .sick, place != .held else { return }
        hide = Hide(windowID: 0, fromLeft: true, since: now)
        hideEdgeOnly = edgeOnly
    }

    public var isHiding: Bool { hide?.hidden ?? false }

    /// Her tail was spotted and clicked.
    public func foundHiding(now: Date) {
        guard let h = hide, h.hidden else { return }
        hide = nil
        events.append(.found)
        let dx: CGFloat = h.fromLeft ? -90 : 90
        let floorY = h.windowID == Hide.edge ? position.y + tuning.peekSink : position.y   // pop up out of the edge
        startJump(to: CGPoint(x: position.x + dx, y: floorY), cornerX: nil, windowID: 0, allowNearMiss: false)
        oneShotQueue = [("greet", 2.0)]
    }

    /// Break buddy: you've been typing for ages; she comes and stares until you take a break.
    public func breakReminder(now: Date) {
        guard state != .sick else { return }
        if state == .napping { wake(now: now) }
        hunt = nil; rubTarget = nil
        stareUntil = now.addingTimeInterval(tuning.stareMax)
    }

    public var isStaring: Bool { stareUntil != nil }

    /// You clicked her while she stared: break taken. She naps while you're away.
    public func breakTaken(now: Date) {
        stareUntil = nil
        hunt = nil; oneShot = nil; oneShotQueue = []; groomUntil = nil
        state = .napping
        napUntil = now.addingTimeInterval(600)
    }

    // MARK: - update

    public func update(dt rawDT: Double, now: Date, world: WorldSnapshot, metrics: PetMetrics) -> BrainOutput {
        let dt = CGFloat(min(max(rawDT, 0), 0.1))
        // (events are cleared after each frame's output, not before it: anything raised between frames by a
        // click or a menu action is reported with the next frame instead of being lost)
        defer { events = [] }
        laserAnim = nil
        life.anim = nil; life.runAnim = nil
        life.hour = world.hour; life.sunbeam = world.sunbeam; life.favouriteWindowID = world.favouriteWindowID
        life.engagement = metrics.engagement; life.sad = metrics.isSad; life.hunger = metrics.hunger
        life.night = world.night; life.weather = world.weather; life.hot = world.hot
        stepped = false
        habitsEngaged = false
        tuning.nav.maxJumpUp = mind.stage == .senior ? 120 : 170
        home.props = world.props; home.hammock = world.hammock
        lowBattery = mind.isOn("battery") && (world.battery.map { $0 < 0.2 } ?? false) && !world.onPower
        chargerSide = world.chargerSide
        rushing = now < rushUntil
        if let c = world.cursor {
            if let l = lastCursor, hypot(c.x - l.x, c.y - l.y) <= 3 {} else { cursorStillSince = now }
            lastCursor = c
        }
        let map: SurfaceMap
        if let c = cachedMap, cachedWindows == world.windows, c.screen == world.screen { map = c } else {
            map = SurfaceMap(world: world, tuning: tuning.nav)
            cachedMap = map; cachedWindows = world.windows
        }
        let screen = world.screen
        let sick = metrics.weightStatus == .sick
        // overweight cats are slow; an old cat takes her time
        let speedK: CGFloat = (metrics.weightStatus == .overweight ? 0.5 : 1.0) * (mind.stage == .senior ? 0.85 : 1.0)
            * (lowBattery ? 0.6 : 1.0)
        var moving = false
        var rodeThisFrame = false

        let peeking = hide.map { $0.hidden && $0.windowID == Hide.edge } ?? false
        if place != .held, !peeking, life.away == nil, !screen.insetBy(dx: -60, dy: -60).contains(position) {   // moved to another display
            position = CGPoint(x: min(max(position.x, screen.minX + 40), screen.maxX - 40), y: screen.maxY - 80)
            place = .air(vx: 0, vy: 0)
        }
        if let o = oneShot, now >= o.until { oneShot = nil }
        if oneShot == nil, case .surface(let qid, _) = place, oneShotQueue.first?.0 == "leapinplace" {
            oneShotQueue.removeFirst()                       // a hop straight up: pretended astonishment
            startJump(to: position, cornerX: nil, windowID: qid, allowNearMiss: false)
        }
        if oneShot == nil, case .surface = place, !oneShotQueue.isEmpty {
            let n = oneShotQueue.removeFirst()           // next queued beat, once she's on her feet
            oneShot = (n.0, now.addingTimeInterval(n.1))
        }

        if sick {
            if state != .sick {
                state = .sick; napUntil = nil; oneShot = nil; hunt = nil; plan = nil
                nextVomitAt = now.addingTimeInterval(0.5)
            }
        } else if state == .sick {
            state = isPerched ? .resting : .roaming
            idleSince = now
        }
        if state == .napping, let u = napUntil, now >= u {
            state = isPerched ? .resting : .roaming
            napUntil = nil
            idleSince = now
        }

        updateToy(map: map, now: now, dt: dt)
        moodsNotice(world: world, now: now)

        switch place {
        case .held:
            facingRight = true

        case .curled(let at):
            curledTick(at: at, world: world, now: now)

        case .basket(let at):
            position = at
            if world.bowlFull && state != .sick { hopOutOfBasket(now: now); leftBasketForFood = true }   // dinner!

        case .posed(let at, let anchor, _):
            posedTick(at: at, anchor: anchor, map: map, now: now)

        case .cardboard(let until):
            cardboardTick(until: until, world: world, map: map, now: now)

        case .vacuum(let off):
            guard let v = world.vacuum else {                     // it's gone (or switched off): drop down
                place = .air(vx: 0, vy: 0); break
            }
            position = CGPoint(x: v.x + off, y: v.seatY)
            rodeThisFrame = true
            moving = true
            if v.turning && !vacuumWasTurning { spinUntil = now.addingTimeInterval(tuning.spinTime) }
            vacuumWasTurning = v.turning
            if spinUntil.map({ now >= $0 }) == true { spinUntil = nil }
            if spinUntil == nil { facingRight = v.facingRight }
            if v.leaving && abs(v.exitEdge - position.x) < tuning.vacuumHopOff && spinUntil == nil {
                // leap off before it carries her off screen: back toward the middle
                vacuumDone.insert(v.id)
                let inward: CGFloat = v.exitEdge < map.screen.midX ? 1 : -1
                startJump(to: CGPoint(x: position.x + inward * 150, y: map.screen.minY), cornerX: nil, windowID: 0,
                          allowNearMiss: false)
            }

        case .boxed(let id, let off, let until):
            guard let r = map.rects[id], !sick else { fall(); break }
            position = CGPoint(x: r.minX + off, y: r.minY + 6)
            let leave = now >= until || (world.active.map { $0.id != id } ?? false)
            if leave {
                // hop out onto the window's top
                startJump(to: CGPoint(x: position.x, y: min(r.maxY, map.cap)), cornerX: nil, windowID: id, allowNearMiss: false)
            }

        case .descend(let wall, let stopY):
            guard let r = map.rects[wall.windowID] else { fall(); break }
            position.x = wall.edgeIsMin ? r.minX : r.maxX
            facingRight = wall.catOnLeft
            position.y -= tuning.mopeSpeed * 1.4 * dt
            moving = true
            if position.y <= stopY { place = .air(vx: 0, vy: 0) }

        case .air(let vx, var vy):
            vy -= tuning.gravity * dt
            let ny = position.y + vy * dt
            let nx = position.x + vx * dt
            if vy <= 0, let s = map.landing(x: nx, from: position.y, to: ny) {
                land(on: s, x: nx, map: map, now: now)
            } else {
                position = CGPoint(x: min(max(nx, screen.minX + 20), screen.maxX - 20), y: max(ny, screen.minY))
                place = .air(vx: vx, vy: vy)
            }
            moving = true

        case .jump(let from, let to, var t, let dur, let h, let nearMiss, let corner, let wid):
            t += Double(dt) / dur
            let k = CGFloat(min(t, 1))
            position = CGPoint(x: from.x + (to.x - from.x) * k, y: from.y + (to.y - from.y) * k + 4 * h * k * (1 - k))
            facingRight = to.x >= from.x
            moving = true
            if t < 1 {
                place = .jump(from: from, to: to, t: t, duration: dur, height: h, nearMiss: nearMiss,
                              cornerX: corner, windowID: wid)
            } else if nearMiss, let c = corner, let r = map.rects[wid], let top = map.perchY(wid) {
                position = CGPoint(x: c, y: top)
                place = .hang(windowID: wid, cornerOffset: c - r.minX, catOnLeft: to.x > from.x,
                              until: now.addingTimeInterval(random(tuning.hangDuration)))
                state = .climbing
            } else if wid == Self.poseFloat {
                // parkour: up the wall... and a backflip off it
                quirks.parkour = (now.addingTimeInterval(1.2), true)
                place = .air(vx: position.x < map.screen.midX ? 160 : -160, vy: 260)
            } else if wid == Self.hammockID, let h = home.hammock {
                place = .posed(at: h.seat, anchor: h.window, anim: "nap")          // in the hammock, swinging
                position = h.seat
                state = .napping; napUntil = now.addingTimeInterval(random(tuning.napDuration))
                quirks.poseUntil = napUntil
            } else if wid == Self.cursorID {
                place = .curled(at: to)                                    // curled up round the cursor
                position = to
                state = .napping
                napUntil = now.addingTimeInterval(random(600...1500))
            } else if wid == Self.boxID, world.box != nil {
                place = .cardboard(until: now.addingTimeInterval(random(30...90)))     // in she goes
                position = to
                state = .roaming
            } else if wid == Self.vacuumID, let v = world.vacuum, abs(to.x - v.x) < 40 {
                place = .vacuum(offset: max(-8, min(8, to.x - v.x)))      // landed on the lid
                position = CGPoint(x: v.x + max(-8, min(8, to.x - v.x)), y: v.seatY)
                vacuumWasTurning = v.turning
                state = .roaming
            } else if let s = map.standing(at: to, tolerance: 10) {
                land(on: s, x: to.x, map: map, now: now)
            } else {
                // whatever she aimed for isn't there any more (or it was the cursor): fall
                place = .air(vx: (to.x - from.x) / CGFloat(dur) * 0.35, vy: 0)
            }

        case .wallLeap(let from, let to, var t, let wall):
            t += Double(dt) / (rushing ? 0.22 : 0.35)
            let k = CGFloat(min(t, 1))
            position = CGPoint(x: from.x + (to.x - from.x) * k, y: from.y + (to.y - from.y) * k + sin(.pi * k) * 30)
            facingRight = wall.catOnLeft
            moving = true
            place = t >= 1 ? .wall(wall) : .wallLeap(from: from, to: to, t: t, wall: wall)
            state = .climbing

        case .wall(let wall):
            guard !sick, let r = map.rects[wall.windowID], let top = map.perchY(wall.windowID) else {
                fall(); break
            }
            state = .climbing
            facingRight = wall.catOnLeft
            position.x = wall.edgeIsMin ? r.minX : r.maxX
            // a window slid in front of the edge: she loses her grip
            guard map.edgeVisible(wall.windowID, x: position.x, from: position.y - 20, to: top) else { fall(); break }
            position.y += tuning.nav.climbSpeed * (rushing ? 1.7 : 1) * speedK * dt
            moving = true
            if position.y >= top - 6 {
                let x = position.x + (wall.edgeIsMin ? tuning.nav.topInset : -tuning.nav.topInset)
                place = .surface(windowID: wall.windowID, offset: x - r.minX)
                position = CGPoint(x: x, y: top)
                arrived(now: now)
            }

        case .hang(let wid, let off, let catOnLeft, let until):
            guard let r = map.rects[wid], let top = map.perchY(wid) else { fall(); break }
            position = CGPoint(x: r.minX + off, y: top)
            facingRight = catOnLeft
            state = .climbing
            if now >= until {
                let x = position.x + (catOnLeft ? tuning.nav.topInset : -tuning.nav.topInset)
                place = .surface(windowID: wid, offset: x - r.minX)
                position = CGPoint(x: x, y: top)
                arrived(now: now)
            }

        case .surface(let id, let offset):
            // resolve where the surface is now; ride it if it moved
            if id == 0 {
                // (she may be off the side of the screen on a pomodoro errand)
                let x = life.away != nil ? offset : min(max(offset, screen.minX + 30), screen.maxX - 30)
                position = CGPoint(x: x, y: screen.minY)
                place = .surface(windowID: 0, offset: position.x)
                perchID = nil; perchRect = nil
            } else {
                guard let r = map.rects[id], let top = map.perchY(id) else { fall(); break }
                let x = r.minX + offset
                guard x >= r.minX - 8, x <= r.maxX + 8 else { fall(); break }
                if perchID == id, let last = perchRect {
                    let d = CGVector(dx: r.minX - last.minX, dy: r.maxY - last.maxY)
                    if last != r {
                        perchMovedAt = now
                        rodeThisFrame = true
                        if let at = perchSampleAt, abs(d.dx) + abs(d.dy) > 0.5 {
                            let span = max(now.timeIntervalSince(at), 1.0 / 120)
                            let v = CGVector(dx: d.dx / span, dy: d.dy / span)
                            perchVel = CGVector(dx: perchVel.dx * 0.4 + v.dx * 0.6, dy: perchVel.dy * 0.4 + v.dy * 0.6)
                            // earthquake: fast back-and-forth shaking
                            if abs(v.dx) > 500 {
                                let sign = v.dx > 0 ? 1 : -1
                                if quakeSigns.last?.1 != sign { quakeSigns.append((now, sign)) }
                                quakeSigns.removeAll { now.timeIntervalSince($0.0) > 1.2 }
                                if quakeSigns.count >= tuning.quakeReversals + 1 { quaking = true }
                            }
                        }
                        perchSampleAt = now
                        if !riding {
                            riding = true
                            hunt = nil; rubTarget = nil
                            if state == .napping { wake(now: now) }
                        }
                    } else if riding, !quaking, world.perchTracked, let at = perchSampleAt, now.timeIntervalSince(at) < 0.15,
                              hypot(perchVel.dx, perchVel.dy) > tuning.flingSpeed {
                        // the window stopped dead; she keeps going
                        let speed = hypot(perchVel.dx, perchVel.dy)
                        position = CGPoint(x: x, y: top)
                        place = .air(vx: max(-1200, min(1200, perchVel.dx * 0.7)), vy: max(perchVel.dy * 0.7, 0) + 320)
                        landing = .fling(speed: speed)
                        riding = false; perchVel = .zero; perchSampleAt = nil
                        perchID = nil; perchRect = nil
                        moving = true
                        break
                    }
                } else {
                    perchVel = .zero; perchSampleAt = nil
                }
                perchID = id; perchRect = r
                position = CGPoint(x: x, y: top)
            }
            if riding, let m = perchMovedAt, now.timeIntervalSince(m) >= tuning.settleDelay {
                riding = false
                perchVel = .zero; perchSampleAt = nil
                if quaking {
                    // that was an earthquake: hiss, then get off this window
                    quaking = false; quakeSigns = []
                    events.append(.quakeOver)
                    if !sick {
                        oneShot = ("hiss", now.addingTimeInterval(1.2))
                        fleeFrom = (id, now.addingTimeInterval(15))
                    }
                } else if !sick { oneShot = ("glare", now.addingTimeInterval(tuning.glareDuration)) }
                boredAt = nil
                idleSince = now
            }
            guard !riding, oneShot == nil, state != .napping else { break }
            if sick {
                moving = sickBehaviour(id: id, map: map, now: now, dt: dt)
                break
            }
            if let m = specialBehaviour(id: id, map: map, world: world, now: now, dt: dt, speedK: speedK) {
                moving = m
                break
            }
            moving = surfaceBehaviour(id: id, map: map, world: world, now: now, dt: dt, speedK: speedK,
                                      sad: metrics.isSad, engagement: metrics.engagement)
        }

        let perch: Int? = {
            switch place {
            case .surface(let id, _): return id == 0 ? nil : id
            case .wall(let w), .descend(let w, _): return w.windowID
            case .boxed(let id, _, _): return id
            case .hang(let id, _, _, _): return id
            default: return nil
            }
        }()
        lifeTick(world: world, map: map, now: now, dt: dt)
        mannersTick(world: world, map: map, now: now)
        moodsTick(world: world, map: map, now: now)
        quirksTick(world: world, map: map, now: now)
        if !stepped { groundSpeed = 0 }
        // (turning round needs a moment when she's barely moving: a pointer wobbling right above her
        // shouldn't flick her head back and forth)
        if facingRight != lastFacingOut {
            let quick = moving && abs(groundSpeed) > 90
            if !quick, case .surface = place, now.timeIntervalSince(lastFlipAt) < 0.35 { facingRight = lastFacingOut }
            else { lastFlipAt = now; lastFacingOut = facingRight }
        }
        var anim = animName(now: now, metrics: metrics, moving: moving)
        if lowBattery && (anim == "sit" || anim == "wrapsit" || anim == "rest") { anim = "sploot" }     // the battery's low: flat out
        anim = quirkAnim(anim, moving: moving)
        moods.lastAnim = anim
        var animRate = 1.0
        if ["run", "zoom", "carry"].contains(anim) && stepped { animRate = Double(min(max(groundSpeed / tuning.nav.runSpeed, 0.45), 2.6)) }
        if anim == "climb" && rushing { animRate = 1.7 }
        return BrainOutput(anim: anim,
                           variant: variantName(metrics), facingRight: facingRight, position: position,
                           state: state, moving: moving, riding: riding || rodeThisFrame,
                           perchWindowID: perch.map { SurfaceMap.window(of: $0) }, hunting: hunt != nil, held: place == .held,
                           events: events, toy: toy.flatMap { $0.windowID == Self.mouthToy ? nil : $0.pos },
                           occluder: hide?.hidden == true && hide!.windowID != Hide.edge ? map.rects[hide!.windowID] : nil,
                           clipBelow: {
                               if case .boxed(let id, _, _) = place, let r = map.rects[id] { return r.minY + 30 }
                               if let h = hide, h.hidden, h.windowID == Hide.edge { return map.screen.minY }
                               if case .cardboard = place { return map.screen.minY + world.boxRim }
                               return nil }(),
                           animRate: animRate,
                           engaged: laser != nil || chasingMouse || chasingBird || hunt != nil || callTarget != nil
                               || toy != nil || place == .held || rubTarget != nil || hide != nil || boxTarget != nil
                               || { if case .vacuum = place { return true }; return false }() || lifeEngaged || habitsEngaged || isInBasket,
                           knick: life.knick.map { PropOutput(kind: $0.kind, position: $0.pos) },
                           ball: life.ball.map { b in BallOutput(position: b.pos, angle: b.angle,
                                                             moving: b.held || b.surface == nil || b.vel.dx != 0, kind: b.kind,
                                                             size: b.meltAt.map { CGFloat(max(0.25, $0.timeIntervalSince(now) / 150)) } ?? 1) },
                           hidden: life.m.inBag)
    }

    // MARK: - on a surface

    /// Navigation, hunting and idling while standing on the floor or a window top. Returns "moving".
    func surfaceBehaviour(id: Int, map: SurfaceMap, world: WorldSnapshot, now: Date, dt: CGFloat,
                                  speedK: CGFloat, sad: Bool, engagement: Double) -> Bool {
        // your window: its top if she fits there, else its bottom edge
        let target = world.active.map { map.home(of: $0.id) }
        if let tgt = target, tgt != id, map.rects[tgt] != nil {
            hunt = nil
            wanderTarget = nil
            if state == .idleAction || state == .resting { state = .roaming; groomUntil = nil }
            return navigate(from: id, to: tgt, map: map, now: now, dt: dt, speedK: speedK)
        }
        plan = nil
        if let m = interactions(id: id, map: map, world: world, now: now, dt: dt, speedK: speedK,
                                sad: sad, engagement: engagement) { return m }
        if id != 0 {
            if hunt != nil { return huntStep(id: id, map: map, world: world, now: now, dt: dt, speedK: speedK) }
            if state != .idleAction { state = .resting }
            if boredAt == nil { boredAt = now.addingTimeInterval(random(tuning.boredAfter)) }
            // (not from a window's bottom edge: the window is above her there, not open sky)
            if let b = boredAt, now >= b, state == .resting, !SurfaceMap.isLedge(id), let c = world.cursor, let r = map.rects[id],
               r.insetBy(dx: -10, dy: -10).contains(c) {
                hunt = Hunt(started: now, since: now)
                state = .idleAction
                return huntStep(id: id, map: map, world: world, now: now, dt: dt, speedK: speedK)
            }
            idleBehaviour(now: now, perched: true, sad: sad)
            return false
        }
        // on the floor with nothing to go to: wander now and then
        if let t = wanderTarget {
            let dx = t - position.x
            if abs(dx) > 2 {
                step(toward: t, speed: wanderSpeed * speedK, dt: dt, surface: 0, map: map)
                return true
            }
            wanderTarget = nil; idleSince = now; scheduleIdle(now)
            return false
        }
        if nextWanderAt == nil { nextWanderAt = now.addingTimeInterval(random(tuning.wanderEvery) / activity()) }
        if let w = nextWanderAt, now >= w, state == .roaming {
            let s = map.screen
            wanderTarget = CGFloat(random(Double(s.minX + 60)...Double(s.maxX - 60)))
            // mostly a stroll or a trot; now and then she just takes off
            let r = random(0...1)
            wanderSpeed = r < 0.5 ? tuning.walkSpeed * CGFloat(random(0.85...1.15))
                : r < 0.9 ? tuning.trotSpeed * CGFloat(random(0.85...1.2)) : tuning.sprintSpeed * 0.7
            nextWanderAt = nil
            return false
        }
        idleBehaviour(now: now, perched: false, sad: sad)
        return false
    }

    func currentSurface(_ id: Int, map: SurfaceMap) -> Surface {
        if let s = map.standing(at: position, tolerance: 8), s.windowID == id { return s }
        if id != 0, let r = map.rects[id] {        // her spot is hidden behind another window
            return Surface(windowID: id, y: position.y, x0: r.minX, x1: r.maxX)
        }
        return map.surfaces[0]
    }

    func navigate(from id: Int, to tgt: Int, map: SurfaceMap, now: Date, dt: CGFloat, speedK: CGFloat) -> Bool {
        state = .roaming
        if plan == nil || planTarget != tgt || planSurfaces != map.surfaces {
            plan = map.plan(from: currentSurface(id, map: map), x: position.x, toWindow: tgt, speedK: speedK)
            if planTarget != tgt {
                // a new trip: pick its pace; long ones are sometimes a flat-out dash
                let far = (map.rects[tgt].map { abs($0.midX - position.x) } ?? 0) > tuning.dashMinDist
                tripPace = far && random(0...1) < tuning.dashChance ? tuning.sprintSpeed / tuning.nav.runSpeed * 0.8
                    : CGFloat(random(tuning.tripPace))
            }
            planTarget = tgt
            planSurfaces = map.surfaces
            if plan == nil && id != 0 {
                // no route from up here: hop off the nearer end and try again from below
                let s = currentSurface(id, map: map)
                plan = [.walk(x: position.x - s.x0 < s.x1 - position.x ? s.x0 - 30 : s.x1 + 30)]
            }
        }
        guard let move = plan?.first else { return false }
        switch move {
        case .walk(let x):
            if abs(x - position.x) > 2 {
                let pace = rushing ? tuning.sprintSpeed : tuning.nav.runSpeed * tripPace
                step(toward: x, speed: pace * speedK, dt: dt, surface: id, map: map)
                return true
            }
            plan?.removeFirst()
            return false
        case .jump(let to, let corner, let wid):
            plan?.removeFirst()
            startJump(to: to, cornerX: corner, windowID: wid, allowNearMiss: true)
            return true
        case .climb(let wallX, let catOnLeft, let wid, let bottomY, _):
            plan?.removeFirst()
            let wall = Wall(windowID: wid, wallX: wallX, catOnLeft: catOnLeft,
                            edgeIsMin: map.rects[wid].map { abs($0.minX - wallX) < abs($0.maxX - wallX) } ?? true)
            let a = tuning.climbAnchorHeight
            if bottomY > position.y + 4 {
                place = .wallLeap(from: CGPoint(x: position.x, y: position.y + a), to: CGPoint(x: wallX, y: bottomY + a),
                                  t: 0, wall: wall)
            } else {
                place = .wall(wall)
                position = CGPoint(x: wallX, y: position.y + a)
            }
            state = .climbing
            facingRight = catOnLeft
            return true
        }
    }

    /// Run along the current surface; walking off a window's end means falling.
    func step(toward x: CGFloat, speed: CGFloat, dt: CGFloat, surface id: Int, map: SurfaceMap) {
        let dx = x - position.x
        let dir: CGFloat = dx >= 0 ? 1 : -1
        if dir != groundDir { groundSpeed *= 0.25; groundDir = dir }      // turning round: skid, then go
        // accelerate toward the gait's speed, brake so she arrives rather than overshoots
        var v = groundSpeed > speed ? max(speed, groundSpeed - tuning.brake * dt)
                                    : min(groundSpeed + tuning.accel * dt, speed)
        v = min(v, max(sqrt(2 * tuning.brake * abs(dx)), 90))
        groundSpeed = v
        stepped = true
        let d = min(abs(dx), v * dt)
        position.x += dx > 0 ? d : -d
        facingRight = dx > 0
        if id == 0 {
            place = .surface(windowID: 0, offset: position.x)
        } else if let r = map.rects[id] {
            place = .surface(windowID: id, offset: position.x - r.minX)
            if position.x < r.minX - 4 || position.x > r.maxX + 4 { fall() }
        }
    }

    func startJump(to: CGPoint, cornerX: CGFloat?, windowID: Int, allowNearMiss: Bool) {
        let d = abs(to.x - position.x)
        let dy = to.y - position.y
        var nearMiss = false
        if allowNearMiss, let _ = cornerX, d >= tuning.nearMissMinDist, dy > -30,
           (tuning.nearMissChance >= 1 || random(0...1) < tuning.nearMissChance * (mind.stage == .senior ? 1.8 : 1)) { nearMiss = true }
        var dest = to
        if nearMiss, let c = cornerX { dest = CGPoint(x: c, y: to.y - 18) }
        let dur = (0.32 + Double(d) / 1100 + Double(max(0, dy)) / 1400) * (rushing ? 0.7 : 1)
        let h = 24 + d * 0.12 + max(0, dy) * 0.35
        place = .jump(from: position, to: dest, t: 0, duration: dur, height: h, nearMiss: nearMiss,
                      cornerX: cornerX, windowID: windowID)
        facingRight = to.x >= position.x
        state = .roaming
    }

    func land(on s: Surface, x: CGFloat, map: SurfaceMap, now: Date) {
        position = CGPoint(x: x, y: s.y)
        if s.isFloor {
            place = .surface(windowID: 0, offset: x)
        } else if let r = map.rects[s.windowID] {
            place = .surface(windowID: s.windowID, offset: x - r.minX)
        }
        perchID = nil; perchRect = nil
        if state != .sick { state = .roaming }
        plan = nil
        groomUntil = nil
        idleSince = now
        scheduleIdle(now)
        switch landing {
        case .drop(let fromY)?:
            let h = fromY - s.y
            events.append(.dropped(height: h))
            if state != .sick {
                if h > tuning.highDrop { oneShot = ("glare", now.addingTimeInterval(2.0)) }
                else if h < tuning.gentleDrop { oneShot = ("happy", now.addingTimeInterval(1.0)) }
            }
        case .fling(let speed)?:
            events.append(.flung(speed: speed))
            if state != .sick {
                oneShot = speed > 2500 ? ("hiss", now.addingTimeInterval(1.4)) : ("shake", now.addingTimeInterval(1.0))
            }
        case nil: break
        }
        landing = nil
    }

    func arrived(now: Date) {
        perchID = nil; perchRect = nil
        state = .roaming          // the idle branch decides next frame whether this is the destination
        plan = nil
        idleSince = now
        scheduleIdle(now)
    }

    func fall() {
        place = .air(vx: 0, vy: 0)
        rubTarget = nil
        if state != .sick { state = .roaming }
        napUntil = nil
        groomUntil = nil
        oneShot = nil
        hunt = nil
        plan = nil
        perchID = nil; perchRect = nil
    }



    // MARK: - special behaviours (mice, laser, call, banner, box, hide, stare, flee)

    /// Walk/route to a surface of `tgt` (0 = floor), then to x on it. nil once there.
    func goTo(_ tgt: Int, x: CGFloat?, id: Int, map: SurfaceMap, now: Date, dt: CGFloat, speedK: CGFloat,
                      speed: CGFloat? = nil) -> Bool? {
        if tgt != id {
            let m = navigate(from: id, to: tgt, map: map, now: now, dt: dt, speedK: speedK)
            return m || plan != nil ? m : nil
        }
        plan = nil
        guard let x else { return nil }
        let s = currentSurface(id, map: map)
        // never aim somewhere she can't stand: the floor keeps her 30 pt off the screen edges
        let margin: CGFloat = id == 0 ? 30 : 12
        let tx = min(max(x, s.x0 + margin), s.x1 - margin)
        if abs(tx - position.x) > 3 {
            step(toward: tx, speed: speed ?? tuning.nav.runSpeed * speedK, dt: dt, surface: id, map: map)
            return true
        }
        return nil
    }

    /// Highest surface under a point.
    func surfaceUnder(_ p: CGPoint, map: SurfaceMap) -> Surface? {
        map.landing(x: p.x, from: p.y + 4, to: -.greatestFiniteMagnitude)
    }

    func specialBehaviour(id: Int, map: SurfaceMap, world: WorldSnapshot, now: Date, dt: CGFloat,
                                  speedK: CGFloat) -> Bool? {
        // 0. pomodoro: off the side of the screen to fetch you (and back)
        if let m = awayStep(id: id, map: map, now: now, dt: dt, speedK: speedK) { return m }
        // 0b. dinner in her bowl, then her litter tray: both come before play
        if let m = mealStep(id: id, map: map, world: world, now: now, dt: dt, speedK: speedK) { return m }
        if let m = litterStep(id: id, map: map, world: world, now: now, dt: dt, speedK: speedK) { return m }
        // 0c. sulking (a grudge, or caught in the act): nothing else gets through to her
        if life.m.shopX != nil || life.m.grudgeUntil != nil || life.m.caughtUntil != nil || life.m.catnipUntil != nil {
            if let m = mannersStep(id: id, map: map, world: world, now: now, dt: dt, speedK: speedK) { return m }
        }
        // 1. hide and seek
        if var h = hide {
            if now.timeIntervalSince(h.since) > tuning.hideMax { hide = nil; return nil }
            if h.hidden && h.windowID == Hide.edge {
                // peeking up over the bottom edge of the screen: just ears and eyes show
                position = CGPoint(x: h.edgeX, y: map.screen.minY - tuning.peekSink)
                place = .surface(windowID: 0, offset: position.x)
                facingRight = h.fromLeft
                return false
            }
            if h.hidden {
                guard id == 0, let r = map.rects[h.windowID] else { hide = nil; return nil }
                position.x = h.fromLeft ? r.minX + 30 : r.maxX - 30
                // peekaboo: with your pointer well away she peeks round the edge; as it comes near, she ducks
                if h.peekaboo {
                    let edge = h.fromLeft ? r.minX : r.maxX
                    let far = world.cursor.map { hypot($0.x - edge, $0.y - map.screen.minY) > 300 } ?? true
                    if far { position.x = edge; life.anim = "peekedge" }
                }
                place = .surface(windowID: 0, offset: position.x)
                facingRight = h.fromLeft
                return false
            }
            if h.windowID == 0 {
                // pick a window that reaches the floor with an on-screen side
                let s = map.screen
                let cands = world.windows.filter { $0.frame.minY <= s.minY + 6 && $0.frame.maxY >= s.minY + 110 &&
                    $0.frame.width >= 220 && ($0.frame.minX > s.minX + 60 || $0.frame.maxX < s.maxX - 60) }
                if !hideEdgeOnly, let w = cands.min(by: { abs($0.frame.midX - position.x) < abs($1.frame.midX - position.x) }) {
                    h.windowID = w.id
                    h.fromLeft = w.frame.minX > s.minX + 60
                } else if h.peekaboo {
                    hide = nil; return nil                       // (peekaboo needs a window edge to peek round)
                } else {
                    // nowhere to hide behind (e.g. one maximized window): duck below the bottom edge,
                    // somewhere away from where she was
                    h.windowID = Hide.edge
                    let lo = Double(s.minX + 80), hi = Double(s.maxX - 80)
                    var x = CGFloat(random(lo...hi))
                    if abs(x - position.x) < 300 { x = position.x < s.midX ? min(position.x + 500, s.maxX - 80)
                                                                          : max(position.x - 500, s.minX + 80) }
                    h.edgeX = x
                    h.fromLeft = random(0...1) < 0.5
                }
                hide = h
            }
            if h.windowID == Hide.edge {
                if let m = goTo(0, x: h.edgeX, id: id, map: map, now: now, dt: dt, speedK: speedK) { return m }
                hide?.hidden = true
                return false
            }
            guard let r = map.rects[h.windowID] else { hide = nil; return nil }
            let spot = h.fromLeft ? r.minX + 30 : r.maxX - 30
            if let m = goTo(0, x: spot, id: id, map: map, now: now, dt: dt, speedK: speedK) { return m }
            hide?.hidden = true
            return false
        }
        // 2. earthquake aftermath: get off that window for a while
        if let f = fleeFrom {
            if now >= f.until { fleeFrom = nil }
            else if SurfaceMap.window(of: id) == f.id {
                let other = map.surfaces.filter { !$0.isFloor && SurfaceMap.window(of: $0.windowID) != f.id && $0.width > 120 }
                    .max { $0.width < $1.width }
                return goTo(other?.windowID ?? 0, x: nil, id: id, map: map, now: now, dt: dt, speedK: speedK) ?? false
            }
        }
        // birds need noticing first (1-4 s), whatever else she's doing
        for bird in world.birds where bird.visible && birdFirstSeen[bird.id] == nil {
            birdFirstSeen[bird.id] = (now, random(1...4))
        }
        let present = Set(world.birds.map(\.id))
        birdFirstSeen = birdFirstSeen.filter { present.contains($0.key) }
        // 3. laser pointer (see laserStep). A lit dot beats everything; but once it's out, a real mouse or a
        // noticed bird wins over searching for it (and she forgets the dot).
        let preyInSight = world.mice.contains(where: { $0.visible && !$0.friendly }) || world.birds.contains { b in
            b.visible && birdFirstSeen[b.id].map { now.timeIntervalSince($0.seen) >= $0.delay } == true }
        if world.laser == nil && preyInSight && laser != nil { laser = nil }
        if let m = laserStep(id: id, map: map, world: world, now: now, dt: dt, speedK: speedK) { return m }
        // 3b. the feather wand and fetch (you're playing with her)
        if let m = playStep(id: id, map: map, world: world, now: now, dt: dt, speedK: speedK) { return m }
        // 3c. what you're doing: scrolling, dragging, a trick lesson, an app opening
        if let m = habitsStep(id: id, map: map, world: world, now: now, dt: dt, speedK: speedK) { return m }
        // 4. mice and birds! (she never catches one). Birds need noticing first (1-4 s).
        let noticed = world.birds.filter { b in
            b.visible && birdFirstSeen[b.id].map { now.timeIntervalSince($0.seen) >= $0.delay } == true
        }
        // (two misses running and she pretends that game doesn't exist for a while)
        let stillTrying = life.m.ignorePreyUntil.map { now >= $0 } ?? true
        if state != .napping, stillTrying, let mouse = (world.mice.filter { $0.visible && !$0.friendly } + noticed)
            .min(by: { hypot($0.position.x - position.x, $0.position.y - position.y) <
                       hypot($1.position.x - position.x, $1.position.y - position.y) }) {
            let isBird = mouse.id >= 1000
            chasingMouse = !isBird; chasingBird = isBird
            hunt = nil; rubTarget = nil
            rushUntil = now.addingTimeInterval(0.3); rushing = true
            if mouse.windowID == id {
                let dx = mouse.position.x - position.x
                if abs(dx) < 150, now >= (mousePounceAt ?? .distantPast) {
                    mousePounceAt = now.addingTimeInterval(1.2)
                    startJump(to: mouse.position, cornerX: nil, windowID: id, allowNearMiss: false)
                    return true
                }
                return goTo(id, x: mouse.position.x, id: id, map: map, now: now, dt: dt, speedK: speedK,
                            speed: tuning.sprintSpeed * speedK) ?? false
            }
            if let m = goTo(mouse.windowID, x: mouse.position.x, id: id, map: map, now: now, dt: dt, speedK: speedK) { return m }
            if isBird, mind.isOn("windowswim") {                    // out of reach: up on her hind legs, paddling at it
                facingRight = mouse.position.x >= position.x
                life.anim = "swat"
            }
            return false
        } else if chasingMouse || chasingBird {
            plan = nil
            if chasingBird {
                events.append(.birdMissed)
                oneShot = ("chatter", now.addingTimeInterval(2.5))      // the classic bird chatter
            } else {
                events.append(.mouseMissed)
                oneShot = ("lookaround", now.addingTimeInterval(2.5))
            }
            chasingMouse = false; chasingBird = false
            return false
        }
        // 4b. the robot vacuum: she gets down off her window for it (usually), runs over and hops on
        if id != 0, let v = world.vacuum, !vacuumDone.contains(v.id), !v.leaving || abs(v.exitEdge - v.x) > 600 {
            if vacuumKeen[v.id] == nil { vacuumKeen[v.id] = random(0...1) < tuning.vacuumKeenChance }
            if vacuumKeen[v.id] == true {
                return goTo(0, x: v.x, id: id, map: map, now: now, dt: dt, speedK: speedK) ?? false
            }
        }
        if id == 0, let v = world.vacuum, !vacuumDone.contains(v.id), !v.leaving || abs(v.exitEdge - v.x) > 450,
           v.x > map.screen.minX + 40, v.x < map.screen.maxX - 40 {
            let dx = v.x - position.x
            if abs(dx) < tuning.vacuumBoardRange {
                // aim where the lid will be when she lands
                var to = CGPoint(x: v.x, y: v.seatY)
                for _ in 0..<2 {
                    let d = abs(to.x - position.x)
                    let dur = (0.32 + Double(d) / 1100 + Double(max(0, to.y - position.y)) / 1400) * (rushing ? 0.7 : 1)
                    to.x = v.x + (v.facingRight ? 1 : -1) * v.speed * CGFloat(dur)
                }
                hunt = nil; rubTarget = nil
                startJump(to: to, cornerX: nil, windowID: Self.vacuumID, allowNearMiss: false)
                return true
            }
            rushUntil = now.addingTimeInterval(0.3); rushing = true
            return goTo(0, x: v.x, id: id, map: map, now: now, dt: dt, speedK: speedK,
                        speed: tuning.sprintSpeed * 0.75 * speedK) ?? false
        }
        if world.vacuum == nil { vacuumDone = []; vacuumKeen = [:] }
        // 5. called
        if let c = callTarget {
            if now >= c.until { callTarget = nil; return nil }
            guard let s = surfaceUnder(c.point, map: map) else { callTarget = nil; return nil }
            if let st = callStartsAt {
                // she looks at you first, and comes when she's ready
                if now < st { facingRight = c.point.x >= position.x; life.anim = "sit"; return false }
                callStartsAt = nil
            }
            if c.eager { rushUntil = now.addingTimeInterval(0.3); rushing = true }   // she loves you: she bolts over
            if let m = goTo(s.windowID, x: c.point.x, id: id, map: map, now: now, dt: dt, speedK: speedK) { return m }
            callTarget = nil
            facingRight = c.point.x >= position.x
            if life.begAfterCall {                                   // breakfast: sit and beg until fed
                life.begAfterCall = false
                life.begUntil = now.addingTimeInterval(60)
                return false
            }
            if life.m.grumpyArrival {                                 // woken for this? no greeting
                life.m.grumpyArrival = false
                oneShot = ("glare", now.addingTimeInterval(1.6))
                return false
            }
            oneShot = ("greet", now.addingTimeInterval(1.6))
            return false
        }
        // 6. notification banner: go under it and swat
        if let b = world.banner {
            if !bannerSeen { bannerSeen = true; bannerSwatAt = nil }
            let p = CGPoint(x: b.midX, y: b.minY)
            if let s = surfaceUnder(p, map: map) {
                if let m = goTo(s.windowID, x: b.midX, id: id, map: map, now: now, dt: dt, speedK: speedK) { return m }
                if now >= (bannerSwatAt ?? .distantPast) {
                    bannerSwatAt = now.addingTimeInterval(1.6)
                    if b.minY - position.y <= tuning.nav.maxJumpUp + 60 {
                        startJump(to: CGPoint(x: b.midX, y: b.minY - 8), cornerX: nil, windowID: 0, allowNearMiss: false)
                        return true
                    }
                    oneShot = ("chatter", now.addingTimeInterval(1.5))   // too high: chatter at it
                }
                return false
            }
        } else { bannerSeen = false }
        // 7. if it fits, she sits: a new small window appeared
        let ids = Set(world.windows.map(\.id))
        if let seen = seenWindows {
            for w in world.windows where !seen.contains(w.id) && !SurfaceMap.isFurniture(w.id) {
                let f = w.frame
                if f.width <= tuning.boxMax.width, f.height <= tuning.boxMax.height,
                   f.width >= tuning.boxMin.width, f.height >= tuning.boxMin.height, map.screen.contains(f) {
                    boxTarget = (w.id, now.addingTimeInterval(30))
                }
            }
        }
        seenWindows = ids
        if let bt = boxTarget {
            guard now < bt.until, let r = map.rects[bt.id] else { boxTarget = nil; return nil }
            if let m = goTo(bt.id, x: r.midX, id: id, map: map, now: now, dt: dt, speedK: speedK) { return m }
            boxTarget = nil
            // hop down inside the window
            place = .boxed(windowID: bt.id, offset: position.x - r.minX, until: now.addingTimeInterval(tuning.boxStay))
            return true
        }
        // 8. break buddy: sit and stare (on the window you're using) until clicked
        if let su = stareUntil {
            if now >= su {
                stareUntil = nil
                oneShot = ("lookaround", now.addingTimeInterval(2))
                return false
            }
            return nil   // the normal idle branch routes her to your window; animName shows "stare"
        }
        // 9. her own life: the visitor, zoomies, the box, nap spots, knocking things off, wishes
        return lifeStep(id: id, map: map, world: world, now: now, dt: dt, speedK: speedK)
    }

    // MARK: - sick

    /// Sick: no climbing; shuffle and hop down window by window to the floor, then mope about.
    func sickBehaviour(id: Int, map: SurfaceMap, now: Date, dt: CGFloat) -> Bool {
        hunt = nil; rubTarget = nil
        if let v = vomitUntil, now < v { return false }          // never mid-vomit
        if id != 0 {
            if plan == nil || planTarget != 0 || planSurfaces != map.surfaces {
                plan = map.plan(from: currentSurface(id, map: map), x: position.x, toWindow: 0, downOnly: true)
                planTarget = 0
                planSurfaces = map.surfaces
                if plan == nil {
                    let s = currentSurface(id, map: map)
                    plan = [.walk(x: position.x - s.x0 < s.x1 - position.x ? s.x0 - 30 : s.x1 + 30)]
                }
            }
            guard let move = plan?.first else { return false }
            switch move {
            case .walk(let x):
                if abs(x - position.x) > 2 {
                    step(toward: x, speed: tuning.mopeSpeed, dt: dt, surface: id, map: map)
                    return true
                }
                plan?.removeFirst()
            case .jump(let to, _, let wid):
                plan?.removeFirst()
                // a long way down: climb down the window's side instead of leaping
                if position.y - to.y > 220, let r = map.rects[id] {
                    let left = abs(position.x - r.minX) < abs(position.x - r.maxX)
                    let wallX = left ? r.minX : r.maxX
                    let stop = max(r.minY, to.y) + 24
                    if map.edgeVisible(id, x: wallX, from: stop, to: position.y) {
                        place = .descend(Wall(windowID: id, wallX: wallX, catOnLeft: left, edgeIsMin: left), stopY: stop)
                        position = CGPoint(x: wallX, y: position.y - 10)
                        facingRight = left
                        state = .sick
                        return true
                    }
                }
                startJump(to: to, cornerX: nil, windowID: wid, allowNearMiss: false)
                state = .sick
                return true
            case .climb:
                plan = nil                                         // shouldn't happen (downOnly)
            }
            return false
        }
        plan = nil
        if let t = mopeTarget {
            if abs(t - position.x) > 2 {
                step(toward: t, speed: tuning.mopeSpeed, dt: dt, surface: 0, map: map)
                return true
            }
            mopeTarget = nil
        }
        if nextMopeAt == nil { nextMopeAt = now.addingTimeInterval(random(tuning.mopeEvery)) }
        if let n = nextMopeAt, now >= n {
            nextMopeAt = nil
            let dx = CGFloat(random(60...200)) * (random(0...1) < 0.5 ? -1 : 1)
            mopeTarget = min(max(position.x + dx, map.screen.minX + 40), map.screen.maxX - 40)
        }
        return false
    }

    // MARK: - interactions while idle

    /// Cheek rub, welcome-back greeting and gifts. Returns nil when none of them is in charge.
    func interactions(id: Int, map: SurfaceMap, world: WorldSnapshot, now: Date, dt: CGFloat,
                              speedK: CGFloat, sad: Bool, engagement: Double) -> Bool? {
        let s = currentSurface(id, map: map)
        // welcome back: greet (or glare, if she was left hungry) once she's settled
        if let g = pendingGreet {
            pendingGreet = nil
            if now < g.until {
                hunt = nil
                if let c = world.cursor { facingRight = c.x >= position.x }
                oneShot = (g.anim, now.addingTimeInterval(2.5))
                events.append(.greeted(hungry: g.hungry))
                return false
            }
        }
        // cheek rub: walk up to a cursor parked next to her and bump it
        if let t = rubTarget {
            guard let c = world.cursor, abs(c.x - position.x) < 140 else { rubTarget = nil; return nil }
            if abs(t - position.x) > 3 {
                step(toward: t, speed: 110 * speedK, dt: dt, surface: id, map: map)
                return true
            }
            rubTarget = nil
            facingRight = c.x >= position.x
            oneShot = ("headbump", now.addingTimeInterval(2.0))
            rubBonusUntil = now.addingTimeInterval(2.0 + tuning.rubBonus)
            rubCooldownUntil = now.addingTimeInterval(tuning.rubCooldown)
            events.append(.rubbed)
            return false
        }
        if hunt == nil, let c = world.cursor, let still = cursorStillSince,
           now.timeIntervalSince(still) >= tuning.rubStill, now >= (rubCooldownUntil ?? .distantPast),
           abs(c.x - position.x) < 90, c.y > position.y - 10, c.y < position.y + 120 {
            let side: CGFloat = c.x >= position.x ? -1 : 1
            rubTarget = min(max(c.x + side * 26, s.x0 + 10), s.x1 - 10)
            hunt = nil
            state = id == 0 ? .roaming : .resting
            return false
        }
        // gift: a toy left by her paws, now and then, when she's very fond of you
        if toy == nil, !sad, hunt == nil, giftsEnabled || giftForced {
            if nextGiftAt == nil { nextGiftAt = now.addingTimeInterval(random(tuning.giftEvery)) }
            if let g = nextGiftAt, now >= g {
                nextGiftAt = now.addingTimeInterval(random(tuning.giftEvery))
                let forced = giftForced
                giftForced = false
                if engagement >= tuning.giftEngagement || forced {
                    let dir: CGFloat = facingRight ? 1 : -1
                    let x = min(max(position.x + dir * 34, s.x0 + 10), s.x1 - 10)
                    let off = id == 0 ? x : x - (map.rects[id]?.minX ?? 0)
                    toy = Toy(windowID: id, offset: off, air: nil, pos: CGPoint(x: x, y: s.y), offeredAt: now)
                    oneShot = ("greet", now.addingTimeInterval(2.5))
                    events.append(.giftOffered)
                    return false
                }
            }
        }
        // ignored gift: go and bat it off the edge
        if let t = toy, !t.batted, t.air == nil, t.windowID == id,
           now.timeIntervalSince(t.offeredAt) > tuning.giftPatience {
            let toEdge: CGFloat = (t.pos.x - s.x0 < s.x1 - t.pos.x) ? -1 : 1
            let stand = min(max(t.pos.x - toEdge * 30, s.x0 + 6), s.x1 - 6)
            hunt = nil
            if abs(stand - position.x) > 3 {
                step(toward: stand, speed: tuning.nav.runSpeed * 0.4 * speedK, dt: dt, surface: id, map: map)
                return true
            }
            facingRight = toEdge > 0
            oneShot = ("bat", now.addingTimeInterval(0.5))
            toy?.air = CGVector(dx: toEdge * 520, dy: 260)
            toy?.batted = true
            events.append(.giftBatted)
            return false
        }
        return nil
    }

    func updateToy(map: SurfaceMap, now: Date, dt: CGFloat) {
        guard var t = toy else { return }
        if t.windowID == Self.heldToy || t.windowID == Self.mouthToy { return }    // in your hand / her mouth
        if let r = t.removeAt, now >= r { toy = nil; return }
        if now.timeIntervalSince(t.offeredAt) > 240 && !t.batted { toy = nil; return }
        if var v = t.air {
            v.dy -= tuning.gravity * dt
            let ny = t.pos.y + v.dy * dt, nx = t.pos.x + v.dx * dt
            if v.dy <= 0, let s = map.landing(x: nx, from: t.pos.y, to: ny) {
                t.pos = CGPoint(x: nx, y: s.y); t.air = nil
                t.windowID = s.windowID; t.offset = s.isFloor ? nx : nx - (map.rects[s.windowID]?.minX ?? 0)
                if t.batted { t.removeAt = now.addingTimeInterval(1.5) }
            } else if t.tossedAway && (nx < map.screen.minX - 80 || nx > map.screen.maxX + 80) {
                toy = nil; life.fetch = nil; events.append(.toyPutAway); return            // thrown off the screen: put away
            } else {
                var x = nx
                if !t.tossedAway {                                                      // the screen's edges are walls
                    if x < map.screen.minX + 8 { x = map.screen.minX + 8; v.dx = abs(v.dx) * 0.5 }
                    if x > map.screen.maxX - 8 { x = map.screen.maxX - 8; v.dx = -abs(v.dx) * 0.5 }
                }
                t.pos = CGPoint(x: x, y: max(ny, map.screen.minY)); t.air = v
                if ny < map.screen.minY { t.pos.y = map.screen.minY; t.air = nil; t.windowID = 0; t.offset = x }   // (never through the floor)
            }
        } else if t.windowID != 0 {
            guard let r = map.rects[t.windowID], let top = map.perchY(t.windowID) else {
                t.air = CGVector(dx: 0, dy: 0); toy = t; return
            }
            t.pos = CGPoint(x: r.minX + t.offset, y: top)
            if t.pos.x < r.minX - 4 || t.pos.x > r.maxX + 4 { t.air = CGVector(dx: 0, dy: 0) }
        }
        toy = t
    }

    // MARK: - laser pointer

    /// First sight: scurry to the dot. Once it's been on a while and she's close: crouch, wiggle, pounce.
    /// Switched off in front of her: frantic look-around, then sit and stare at the spot. A minute without
    /// seeing it and she's forgotten it (the next sighting is a first sighting again).
    func laserStep(id: Int, map: SurfaceMap, world: WorldSnapshot, now: Date, dt: CGFloat,
                           speedK: CGFloat) -> Bool? {
        laserAnim = nil
        if let dot = world.laser {
            hunt = nil; rubTarget = nil
            var l: Laser
            if let cur = laser {
                l = cur
                if l.onSince == nil {           // it's back!
                    l.onSince = now; l.mode = .chase; l.searchSince = nil; l.searchX = nil
                    events.append(.laserSpotted)
                }
            } else {
                l = Laser(onSince: now, lastSeen: dot, lastSeenAt: now)
                events.append(.laserSpotted)
                oneShotQueue = []
            }
            l.lastSeen = dot; l.lastSeenAt = now
            defer { laser = l }
            // first sighting, or it's far off: flat-out sprint (routes, climbs and jumps too)
            let farOff = hypot(dot.x - position.x, dot.y - position.y) > 260
            let fresh = now.timeIntervalSince(l.onSince!) < tuning.laserStalkAfter
            if farOff || fresh { rushUntil = now.addingTimeInterval(0.3); rushing = true }
            guard let s = laserPerch(dot, map: map) else { laserAnim = "sit"; return false }
            let dx = dot.x - position.x
            let dy = dot.y - position.y
            let near = s.windowID == id && abs(dx) < tuning.laserNear && dy < tuning.laserReachUp + 60
                && dy > -tuning.laserReachDown
            let settled = now.timeIntervalSince(l.onSince!) >= tuning.laserStalkAfter
            switch l.mode {
            case .windup:
                facingRight = dx >= 0
                laserAnim = "wiggle"
                if now >= l.until {
                    l.mode = .chase
                    if near {
                        // up at it (as high as she can leap, then she drops back), or down onto it off a top
                        let ty = dy > 0 ? position.y + min(dy - 10, tuning.laserReachUp) : dot.y - 10
                        startJump(to: CGPoint(x: dot.x, y: ty), cornerX: nil, windowID: 0, allowNearMiss: false)
                        l.onSince = now.addingTimeInterval(-tuning.laserStalkAfter + 0.4)   // a beat, then stalk again
                        return true
                    }
                }
                return false
            case .crouch:
                if abs(dx) > 24 { facingRight = dx >= 0 }
                laserAnim = "crouch"
                if !near { l.mode = .chase; return false }
                if now >= l.until { l.mode = .windup; l.until = now.addingTimeInterval(random(tuning.laserWindup)) }
                return false
            default:
                l.mode = .chase
                if near && settled {
                    l.mode = .crouch; l.until = now.addingTimeInterval(random(tuning.laserCrouch))
                    facingRight = dx >= 0
                    laserAnim = "crouch"
                    return false
                }
                if s.windowID != id {
                    return goTo(s.windowID, x: dot.x, id: id, map: map, now: now, dt: dt, speedK: speedK) ?? false
                }
                if abs(dx) < 18 { facingRight = dx >= 0; laserAnim = "crouch"; return false }   // right on it: low and ready
                return goTo(id, x: dot.x, id: id, map: map, now: now, dt: dt, speedK: speedK,
                            speed: (rushing ? tuning.sprintSpeed : tuning.nav.runSpeed * 1.2) * speedK) ?? false
            }
        }
        guard var l = laser else { return nil }
        if now.timeIntervalSince(l.lastSeenAt) > tuning.laserForget {
            laser = nil
            events.append(.laserForgotten)
            oneShot = ("groom", now.addingTimeInterval(3.0))   // pretend she never cared
            return false
        }
        defer { laser = l }
        if l.onSince != nil {
            // it just went out
            l.onSince = nil
            let sawIt = hypot(l.lastSeen.x - position.x, l.lastSeen.y - position.y) < tuning.laserSawVanish
            l.mode = .search
            l.searchSince = sawIt ? now : nil
            l.until = now
            if sawIt { events.append(.laserLost) }
        }
        let spot = laserPerch(l.lastSeen, map: map)
        if l.searchSince == nil {
            // she didn't see it go: wander over to where it was, then search there
            if let s = spot, let m = goTo(s.windowID, x: l.lastSeen.x, id: id, map: map, now: now, dt: dt,
                                          speedK: speedK) { return m }
            l.searchSince = now; l.until = now
            events.append(.laserLost)
        }
        if l.mode == .search && now.timeIntervalSince(l.searchSince!) > tuning.laserSearch { l.mode = .stare }
        if l.mode == .stare {
            if abs(l.lastSeen.x - position.x) > 20 { facingRight = l.lastSeen.x > position.x }
            laserAnim = "crouch"
            return false
        }
        // frantic search: whip round every half second or so, dart a few steps now and then
        if let x = l.searchX {
            let s = currentSurface(id, map: map)
            let m: CGFloat = id == 0 ? 30 : 12          // (the floor keeps her 30 pt off the edges)
            let tx = min(max(x, s.x0 + m), s.x1 - m)
            if abs(tx - position.x) > 3 {
                step(toward: tx, speed: l.dartSpeed * speedK, dt: dt, surface: id, map: map)
                return true
            }
            l.searchX = nil
        }
        if now >= l.until {
            facingRight.toggle()
            l.until = now.addingTimeInterval(random(0.4...0.9))
            if random(0...1) < 0.3 {
                l.searchX = position.x + (facingRight ? 1 : -1) * CGFloat(random(30...140))
                l.dartSpeed = CGFloat(random(Double(tuning.trotSpeed)...Double(tuning.sprintSpeed * 0.6)))
            }
        }
        laserAnim = "lookaround"
        return false
    }

    /// The surface to chase the dot from, whichever window is active: the one closest to it that she can
    /// leap up at it from, or pounce down onto it from (a window top just above a dot on that window's face).
    func laserPerch(_ dot: CGPoint, map: SurfaceMap) -> Surface? {
        func cost(_ s: Surface) -> CGFloat {
            let dy = dot.y - s.y
            if dy >= 0 { return dy <= tuning.laserReachUp ? dy * 0.3 : dy }          // below it: leap up
            return -dy <= tuning.laserReachDown ? -dy * 0.6 + 20 : -dy * 3           // above it: pounce down
        }
        return map.surfaces.filter { dot.x >= $0.x0 - 20 && dot.x <= $0.x1 + 20 }.min { cost($0) < cost($1) }
    }

    // MARK: - hunting the cursor

    func huntStep(id: Int, map: SurfaceMap, world: WorldSnapshot, now: Date, dt: CGFloat, speedK: CGFloat) -> Bool {
        guard var h = hunt, let r = map.rects[id], let top = map.perchY(id) else { hunt = nil; return false }
        state = .idleAction
        let s = currentSurface(id, map: map)
        func endHunt() { hunt = nil; state = .resting; boredAt = now.addingTimeInterval(random(tuning.boredAfter)) }
        if now.timeIntervalSince(h.started) > tuning.huntMax { endHunt(); return false }
        guard let c = world.cursor else { endHunt(); return false }

        let dx = c.x - position.x
        let adx = abs(dx)
        let above = c.y > top && c.y < top + tuning.pounceReach && adx < tuning.pounceReach
        let tracking = r.contains(c) || above
        if tracking { h.lostSince = nil } else if h.lostSince == nil { h.lostSince = now }
        if let l = h.lostSince, now.timeIntervalSince(l) > tuning.huntGiveUp { endHunt(); return false }

        switch h.mode {
        case .windup:
            h.anim = "wiggle"
            if adx > 24 { facingRight = dx >= 0 }                 // (straight overhead: don't flick back and forth)
            if now >= h.since {
                if above || (c.y > top && adx < tuning.pounceReach + 40) {
                    hunt = nil
                    boredAt = now.addingTimeInterval(random(tuning.boredAfter))
                    startJump(to: CGPoint(x: c.x, y: c.y - 24), cornerX: nil, windowID: 0, allowNearMiss: false)
                    return true
                }
                h.mode = .crouch; h.since = now          // it got away mid-wiggle: freeze again
            }
            hunt = h
            return false

        case .crouch:
            // Hold the pose. Only the head/eyes follow; no chasing until the cursor is properly far.
            // (straight above her and higher than a pounce: she looks up at it instead)
            h.anim = adx < 40 && c.y - top > tuning.pounceReach * 0.8 ? "lookup" : "crouch"
            if adx > 24 { facingRight = dx >= 0 }
            if above && now.timeIntervalSince(h.since) >= tuning.minCrouch {
                h.mode = .windup
                h.since = now.addingTimeInterval(random(tuning.windup))
                h.anim = "wiggle"
            } else if adx > tuning.crouchBreak || c.y < top - tuning.crouchBreak || !tracking {
                if h.farSince == nil { h.farSince = now }
                if let f = h.farSince, now.timeIntervalSince(f) > tuning.crouchBreakTime {
                    h.mode = .watch; h.farSince = nil; h.goalX = nil; h.pending = nil
                }
            } else {
                h.farSince = nil
            }
            hunt = h
            return false

        case .watch:
            // close and level with the top (or above it): drop into the crouch
            if adx < tuning.crouchEnter && (above || (r.contains(c) && top - c.y < tuning.crouchBelow)) {
                h.mode = .crouch; h.since = now; h.anim = "crouch"; h.goalX = nil; h.pending = nil
                facingRight = dx >= 0
                hunt = h
                return false
            }
            // loose following: react late, ignore small moves, stop short of the cursor
            if tracking {
                let side: CGFloat = dx >= 0 ? -1 : 1
                let desired = min(max(c.x + side * tuning.approachGap, s.x0 + 12), s.x1 - 12)
                if h.goalX == nil || abs(desired - h.goalX!) > tuning.followDeadZone {
                    if h.pending == nil { h.pending = (desired, now.addingTimeInterval(random(tuning.reaction))) }
                    else { h.pending!.x = desired }
                } else {
                    h.pending = nil
                }
                if let p = h.pending, now >= p.at { h.goalX = p.x; h.pending = nil }
            }
            if let g = h.goalX, abs(g - position.x) > 4 {
                let dist = abs(g - position.x)
                if dist > tuning.runAbove { h.running = true } else if dist < 120 { h.running = false }
                let speed = h.running ? tuning.nav.runSpeed * 0.85 * speedK : tuning.stalkSpeed * speedK
                step(toward: g, speed: speed, dt: dt, surface: id, map: map)
                h.anim = h.running ? "run" : "stalk"
                hunt = h
                return true
            }
            if adx > 24 { facingRight = dx >= 0 }
            // right above her, out of reach: she looks up at it
            h.anim = adx < 50 && c.y - top > 70 ? "lookup" : "sit"
            hunt = h
            return false
        }
    }

    // MARK: - idle life

    func scheduleIdle(_ now: Date) {
        nextGroomAt = now.addingTimeInterval(random(tuning.idleEvery) / activity())
        nextNapCheckAt = now.addingTimeInterval(random(tuning.napCheckAfter))
    }

    func idleBehaviour(now: Date, perched: Bool, sad: Bool = false) {
        switch state {
        case .sick, .napping, .climbing: return
        case .idleAction:
            if let g = groomUntil, now >= g {
                groomUntil = nil
                state = perched ? .resting : .roaming
                nextGroomAt = now.addingTimeInterval(random(tuning.idleEvery))
            } else if groomUntil == nil {
                state = perched ? .resting : .roaming
            }
            return
        case .roaming, .resting:
            if perched { state = .resting }
        }
        if idleSince == nil { idleSince = now; scheduleIdle(now) }
        if nextGroomAt == nil { scheduleIdle(now) }
        if let n = nextNapCheckAt, now >= n {
            if random(0...1) < min(0.9, tuning.napChance / activity()) {
                if let spot = chooseNapSpot() { life.napSpot = spot; return }     // somewhere nicer first
                state = .napping
                napUntil = now.addingTimeInterval(random(tuning.napDuration))
                return
            }
            nextNapCheckAt = now.addingTimeInterval(random(tuning.napCheckAfter))
        }
        if let g = nextGroomAt, now >= g {
            let pick = pickIdle(sad: sad)
            state = .idleAction
            idleAnim = pick.anim
            lastIdle = pick.anim
            groomUntil = now.addingTimeInterval(pick.seconds)
        }
    }

    func pickIdle(sad: Bool) -> (anim: String, seconds: Double) {
        // a window she's never sat on: a good sniff first (rev 19)
        if mind.isOn("sniff"), case .surface(let sid, _) = place, sid != 0, !quirks.visited.contains(SurfaceMap.window(of: sid)) {
            quirks.visited.insert(SurfaceMap.window(of: sid))
            return ("sniff", 1.6)
        }
        let pool = tuning.idles.filter { (!sad || $0.whenSad) && $0.anim != lastIdle }
        let total = pool.reduce(0) { $0 + $1.weight }
        var roll = random(0...max(total, 0.001)) * 0.999999
        for i in pool {
            if roll < i.weight { return (i.anim, i.seconds) }
            roll -= i.weight
        }
        return (pool.last?.anim ?? "groom", pool.last?.seconds ?? 3)
    }

    func animName(now: Date, metrics: PetMetrics, moving: Bool) -> String {
        switch place {
        case .held: return "dangle"
        case .curled: return "nap"
        case .basket: return "basket"
        case .posed(_, _, let a): return a
        case .vacuum: return spinUntil != nil ? "spin" : "sit"
        case .cardboard: return life.anim ?? "sit"
        case .boxed: return "rest"
        case .air(_, let vy): return vy > 0 ? "leap" : "fall"
        case .jump(_, _, let t, _, _, _, _, _): return t < 0.75 ? "leap" : "fall"
        case .wallLeap: return "leap"
        case .wall: return now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 5) < 0.9 ? "climb" : "climbup"
        case .descend: return "climbdown"                                   // backwards, looking over her shoulder
        case .hang: return "scramble"
        case .surface: break
        }
        if place == .held { return "dangle" }
        if state == .sick {
            if let v = vomitUntil, now < v { return "vomit" }
            if moving { return "mope" }
            if let n = nextVomitAt, now >= n {
                vomitUntil = now.addingTimeInterval(tuning.vomitDuration)
                nextVomitAt = now.addingTimeInterval(tuning.vomitEvery)
                return "vomit"
            }
            if nextVomitAt == nil { nextVomitAt = now.addingTimeInterval(tuning.vomitEvery) }
            return "sick"
        }
        if riding { return quaking ? "cling" : "sit" }
        if case .boxed = place { return "rest" }
        if let h = hide, h.hidden { return h.windowID == Hide.edge ? "stare" : (life.anim == "peekedge" ? "peekedge" : "crouch") }
        if stareUntil != nil && !moving && oneShot == nil { return "stare" }
        if let o = oneShot { return o.anim }
        if let a = laserAnim { return a }
        if let a = life.anim { return a }
        if let h = hunt { return h.anim }
        switch state {
        case .napping:
            if life.m.oneEyeUntil != nil { return "oneeye" }                    // called while asleep: one eye
            if moods.earUntil != nil { return "earswivel" }                     // a sound: her ears go to it
            if life.dreamUntil != nil { return "dream" }
            if moods.pawEyes { return "paweyes" }                               // somewhere bright: a paw over her eyes
            return life.sunbathing ? "sunbathe" : life.hot && mind.isOn("sprawl") ? "sprawl" : "nap"
        case .idleAction: return idleAnim ?? "groom"
        case .climbing: return "climb"
        default: break
        }
        if moving {                                                       // (a tumble takes the wind out of her for a bit)
            let deflated = life.m.deflatedUntil.map { now < $0 } ?? false
            return life.runAnim ?? (deflated && !rushing ? "dragtail" : "run")
        }
        if metrics.isSad { return "sad" }
        return isPerched ? "rest" : "sit"
    }

    func variantName(_ m: PetMetrics) -> String {
        // her age shows first (kitten and senior have one look each); sickness shows at every age
        switch (m.weightStatus == .sick, mind.stage) {
        case (true, .kitten): return "sickkit"
        case (true, .senior): return "sickold"
        case (false, .kitten): return "kitten"
        case (false, .senior): return "senior"
        default: break
        }
        switch m.weightStatus {
        case .frail: return "frail"
        case .overweight: return "overweight"
        case .sick: return "sick"
        case .normal: return "normal"
        }
    }
}
