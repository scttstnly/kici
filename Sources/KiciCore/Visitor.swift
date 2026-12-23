import Foundation
import CoreGraphics

/// What the renderer draws for a guest cat (kici's own strips in the "visitor" variant, recoloured to
/// the guest's coat).
public struct VisitorOutput: Equatable, Sendable {
    public var position: CGPoint
    public var facingRight: Bool
    public var anim: String
    public var animRate: Double
    public var name: String
    /// Hidden from view (in the paper bag), or cut off below a line (sitting in the box).
    public var hidden = false
    public var clipBelow: CGFloat?
}

/// What kici knows about the guest.
public struct VisitorInfo: Equatable, Sendable {
    /// How the guest is carrying itself toward her right now.
    public enum Demeanour: String, Sendable {
        case neutral       // the usual: how she reacts depends on how well they know each other
        case aloof         // not here for her (studying you, afraid of you, waiting at the edge)
        case staring       // the sultan's stare: give up your spot
        case bully         // coming for her: get up high
        case hostile       // holds her ground and hisses: keep away
        case bluster       // all noise, no danger
    }
    public var id: Int
    public var name: String
    public var x: CGFloat
    public var facingRight: Bool
    /// Stopped (sitting, grooming, greeting) rather than walking.
    public var settled: Bool
    public var leaving: Bool
    public var demeanour: Demeanour
    /// Where it has settled: the box, the sunbeam, the paper bag (hiding, for the bag game).
    public var inBox = false
    public var inSunbeam = false
    public var inBag = false
    public init(id: Int, name: String = "Stray", x: CGFloat, facingRight: Bool, settled: Bool, leaving: Bool,
                demeanour: Demeanour = .neutral) {
        self.id = id; self.name = name; self.x = x; self.facingRight = facingRight; self.settled = settled
        self.leaving = leaving; self.demeanour = demeanour
    }
}

public enum VisitorEvent: Equatable, Sendable {
    case arrived(id: Int)
    case left(id: Int, metKici: Bool, hissedAt: Bool)
    case ateBowl                         // the wolfer finished what was in kici's bowl
    case vomited(at: CGPoint)            // ... and brought it back up
    case tattled                         // pointed out the dirty litter tray
    case broughtFish(Int)
    case leftGift(at: CGPoint)
    case birdTagsAlong
    case mouseTagsAlong
    case caughtFaking                    // you clicked the limper
    case letIn                           // you clicked the cat waiting at the edge
    case petted
    case askedToShare                    // a nose touch: may it join her in the sunbeam?
    case bagTurn                         // the bag game: her turn to hide
    case bagGameOver
    // rev 19
    case playFight(at: CGFloat)          // a friend wants a tussle
    case stareStart(at: CGFloat)         // a rival: who'll blink first?
    case stareDown(kiciWins: Bool)
    case marked(at: CGFloat)             // it rubbed its scent on her things
    case droppedToy(at: CGPoint)         // a friend brought a toy
    case sleepover
}

/// What the guest can see of the world.
public struct GuestWorld: Sendable {
    public var screen: CGRect
    public var kici: CGPoint = .zero
    public var kiciOnFloor = true
    public var kiciAnim = ""
    public var cursor: CGPoint?
    public var bowl: CGFloat?
    public var bowlFull = false
    public var tray: CGFloat?
    public var trayDirty = false
    public var friendship: Double = 0
    // the places it might use, and whether kici is already in them
    public var box: CGFloat?
    public var boxRim: CGFloat = 40
    public var sunbeam: ClosedRange<CGFloat>?
    public var bag: CGFloat?
    public var kiciInBox = false
    public var kiciSunbathing = false
    public var kiciInBag = false
    /// Her answer to a request to share the sunbeam (nil: not answered yet).
    public var shareAllowed: Bool?
    /// Rev 19: whether it's night in her world, and her things on the floor a guest might mark.
    public var night = false
    public var marks: [CGFloat] = []
    public init(screen: CGRect) { self.screen = screen }
}

/// A guest cat wanders in along the bottom of the screen, stops, does what that cat does, and carries on
/// out the far side. How it treats kici depends on their friendship (0...1, kept by the app) and on who
/// it is (see GuestCat).
public final class VisitorDirector {
    public struct Tuning: Sendable {
        public var spawnEvery: ClosedRange<Double> = 1800...5400
        public var walkSpeed: CGFloat = 85
        public var fleeSpeed: CGFloat = 520
        public var stay: ClosedRange<Double> = 18...35
        public init() {}
    }

    enum Phase: Equatable { case walkIn, settle, walkOut, flee }

    struct Cat {
        let id: Int
        let guest: GuestCat
        var x: CGFloat
        var dir: CGFloat
        var stopX: CGFloat
        let exitX: CGFloat
        let entryX: CGFloat
        var phase: Phase = .walkIn
        var settleUntil = Date.distantFuture
        var settledAt = Date.distantPast
        var anim = "run"
        var poseUntil = Date.distantPast
        var met = false
        var hissedAt = false
        // quirk state
        var step = 0
        var stepUntil = Date.distantPast
        var announced = false
        var clicked = false
        var limpUntil: Date?
        var ignoredSince: Date?
        // places and games
        var wantsSpot: Bool?
        var spot: Int = 0                 // 0 none, 1 box, 2 sunbeam, 3 sharing her sunbeam
        var share = 0                     // 0 not asked, 1 going to ask, 2 asked, 3 refused
        var bag = 0                       // the bag game's step (0 = not playing, 9 = done)
        var bagUntil = Date.distantPast
        var hidden = false
        // rev 19: socialising
        var nextSocialAt: Date?
        var social = 0                    // 1 play-fight, 2 stare-down, 3 marking, 4 toy
        var socialUntil = Date.distantPast
        var socialX: CGFloat = 0
        var done: Set<Int> = []
        var sleepover = false
    }

    public var tuning = Tuning()
    private var cat: Cat?
    private var nextID = 1
    private var nextSpawnAt: Date?
    private var pending: GuestCat?
    private var pendingFriendship: Double?      // how well she knows whoever is about to come in
    private var clickPending = false
    private let random: (ClosedRange<Double>) -> Double

    public static let stray = GuestCat(name: "Stray", coat: ["#CDD2DC", "#9EA6B6"], blurb: "", quirk: .plain,
                                       dominance: 0.5, warmth: 1, starter: true, price: 0)

    public init(random: @escaping (ClosedRange<Double>) -> Double = { Double.random(in: $0) }) {
        self.random = random
    }

    /// Bring this guest in now (or a plain stray).
    public func spawnSoon(_ guest: GuestCat? = nil, friendship: Double? = nil) {
        pending = guest ?? VisitorDirector.stray
        pendingFriendship = friendship
    }
    public var isOut: Bool { cat != nil }
    public var currentGuest: GuestCat? { cat?.guest }
    /// Time for the next one on the schedule? The app answers by calling spawnSoon with whoever it picks.
    public func due(now: Date, enabled: Bool) -> Bool {
        if nextSpawnAt == nil { nextSpawnAt = now.addingTimeInterval(random(tuning.spawnEvery)) }
        guard enabled, cat == nil, pending == nil, now >= nextSpawnAt! else { return false }
        nextSpawnAt = now.addingTimeInterval(random(tuning.spawnEvery))
        return true
    }
    /// You clicked the guest.
    public func clicked() { clickPending = true }

    /// The original single-visitor call (kept for the simple cases and the tests).
    public func update(dt rawDT: Double, now: Date, screen: CGRect, kici: CGPoint, kiciOnFloor: Bool,
                       kiciAnim: String, friendship: Double, enabled: Bool = true)
        -> (draw: VisitorOutput?, info: VisitorInfo?, events: [VisitorEvent]) {
        if due(now: now, enabled: enabled) { spawnSoon() }
        var w = GuestWorld(screen: screen)
        w.kici = kici; w.kiciOnFloor = kiciOnFloor; w.kiciAnim = kiciAnim; w.friendship = friendship
        return update(dt: rawDT, now: now, world: w)
    }

    public func update(dt rawDT: Double, now: Date, world w: GuestWorld)
        -> (draw: VisitorOutput?, info: VisitorInfo?, events: [VisitorEvent]) {
        let dt = CGFloat(rawDT < 0 ? 0 : min(rawDT, 0.1))
        let screen = w.screen
        var events: [VisitorEvent] = []
        if cat == nil, let g = pending {
            pending = nil
            let fromLeft = random(0...1) < 0.5
            let entry = fromLeft ? screen.minX - 60 : screen.maxX + 60
            let exit = fromLeft ? screen.maxX + 60 : screen.minX - 60
            func inward(_ pt: CGFloat) -> CGFloat { fromLeft ? screen.minX + pt : screen.maxX - pt }
            var stop = inward(screen.width * CGFloat(random(0.3...0.7)))
            // a first visit (or a humble cat) only gets as far as the edge; a waiter waits there
            let known = pendingFriendship ?? w.friendship
            pendingFriendship = nil
            let shy = known <= 0 && g.dominance < 0.8 && g.quirk != .plain
            if g.quirk == .humble { stop = inward(90 + 320 * CGFloat(known)) }
            else if g.quirk == .waiter || shy { stop = inward(90) }
            cat = Cat(id: nextID, guest: g, x: entry, dir: fromLeft ? 1 : -1, stopX: stop, exitX: exit, entryX: entry)
            nextID += 1
        }
        guard var c = cat else { clickPending = false; return (nil, nil, events) }
        let g = c.guest
        let f = w.friendship
        let dk = w.kici.x - c.x
        let near = w.kiciOnFloor && abs(dk) < 320
        if near { c.met = true }
        var rate = 1.0
        var demeanour = VisitorInfo.Demeanour.neutral

        // a click on the guest
        if clickPending {
            clickPending = false
            c.clicked = true
            switch g.quirk {
            case .fakeLimp where c.limpUntil != nil: c.limpUntil = nil; events.append(.caughtFaking)
            case .waiter where c.step == 0:
                c.step = 1; c.phase = .walkIn
                c.stopX = screen.minX + screen.width * CGFloat(random(0.35...0.65))
                events.append(.letIn)
            default: events.append(.petted)
            }
        }

        // she hissed at it: a stranger hisses back, then bolts the way it came (the bold ones don't)
        if near && w.kiciAnim == "hiss" && f < 0.3 && c.phase != .flee && g.dominance < 0.8 {
            c.hissedAt = true
            c.phase = .flee
            c.dir = dk > 0 ? -1 : 1
            c.anim = "hiss"; c.poseUntil = now.addingTimeInterval(1.2)
        }
        // the feral one is afraid of YOU
        if g.quirk == .feral, c.phase != .flee, let cur = w.cursor, abs(cur.x - c.x) < 200, cur.y < screen.minY + 260 {
            c.phase = .flee
            c.dir = cur.x > c.x ? -1 : 1
            c.poseUntil = now
        }

        switch c.phase {
        case .walkIn:
            c.anim = "run"; rate = 0.35
            step(&c, to: c.stopX, speed: tuning.walkSpeed, dt: dt)
            if abs(c.x - c.stopX) < 1 {
                c.phase = .settle
                c.settledAt = now
                c.settleUntil = now.addingTimeInterval(random(tuning.stay) * (g.quirk == .feral ? 0.4 : 1))
                if !c.announced {
                    c.announced = true
                    events.append(.arrived(id: c.id))
                    switch g.quirk {
                    case .bringer: events.append(.broughtFish(3 + Int(5 * f)))
                    case .birdFather: events.append(.birdTagsAlong)
                    case .mouseFriend: events.append(.mouseTagsAlong)
                    case .giftBringer: events.append(.leftGift(at: CGPoint(x: c.x + c.dir * 34, y: screen.minY)))
                    default: break
                    }
                }
            }
        case .settle:
            if near { c.dir = dk > 0 ? 1 : -1 }
            demeanour = quirk(&c, w: w, now: now, dt: dt, events: &events)
            if now >= c.settleUntil && demeanour != .staring {
                c.phase = .walkOut
                c.dir = c.exitX > c.x ? 1 : -1
                if g.quirk == .fakeLimp && !c.clicked { c.limpUntil = now.addingTimeInterval(12) }
            }
        case .walkOut:
            if let l = c.limpUntil, now < l {
                c.anim = "dragtail"; rate = 0.6                      // oh, my leg
                step(&c, to: c.exitX, speed: 24, dt: dt)
            } else {
                c.limpUntil = nil
                c.anim = "run"; rate = 0.35
                step(&c, to: c.exitX, speed: tuning.walkSpeed, dt: dt)
            }
        case .flee:
            if now >= c.poseUntil {
                c.anim = "run"; rate = 1.6
                let out = c.dir > 0 ? screen.maxX + 60 : screen.minX - 60
                step(&c, to: out, speed: tuning.fleeSpeed, dt: dt)
            }
        }
        let out = c.phase == .walkOut || c.phase == .flee
        if out && (c.x <= screen.minX - 55 || c.x >= screen.maxX + 55) {
            events.append(.left(id: c.id, metKici: c.met, hissedAt: c.hissedAt))
            cat = nil
            return (nil, nil, events)
        }
        if c.phase != .settle { c.spot = 0; c.hidden = false }
        cat = c
        var draw = VisitorOutput(position: CGPoint(x: c.x, y: screen.minY), facingRight: c.dir > 0, anim: c.anim,
                                 animRate: rate, name: g.name)
        draw.hidden = c.hidden
        draw.clipBelow = c.spot == 1 ? screen.minY + w.boxRim : nil
        var info = VisitorInfo(id: c.id, name: g.name, x: c.x, facingRight: c.dir > 0, settled: c.phase == .settle,
                               leaving: out, demeanour: demeanour)
        info.inBox = c.spot == 1; info.inSunbeam = c.spot == 2 || c.spot == 3; info.inBag = c.hidden
        return (draw, info, events)
    }

    /// What this particular cat does while it's here. Returns how it's carrying itself toward kici.
    private func quirk(_ c: inout Cat, w: GuestWorld, now: Date, dt: CGFloat, events: inout [VisitorEvent])
        -> VisitorInfo.Demeanour {
        let g = c.guest, f = w.friendship, screen = w.screen
        let dk = w.kici.x - c.x
        let near = w.kiciOnFloor && abs(dk) < 320
        func hold(_ anim: String, _ seconds: Double) { c.anim = anim; c.poseUntil = now.addingTimeInterval(seconds) }
        func walk(to x: CGFloat, speed: CGFloat? = nil) -> Bool {             // true once there
            let tx = min(max(x, screen.minX + 40), screen.maxX - 40)
            if abs(tx - c.x) < 2 { return true }
            c.anim = "run"
            step(&c, to: tx, speed: speed ?? tuning.walkSpeed, dt: dt)
            return false
        }
        switch g.quirk {
        case .wolfer:
            // straight to her bowl; if there's dinner in it, it's gone, and then it's back
            if let b = w.bowl, c.step < 4 {
                switch c.step {
                case 0: if walk(to: b - 38 * (c.x <= b ? 1 : -1) * 1, speed: 150) { c.dir = b >= c.x ? 1 : -1; c.step = w.bowlFull ? 1 : 4
                                                                                   c.stepUntil = now.addingTimeInterval(3) }
                case 1: c.anim = "eat"; if now >= c.stepUntil { events.append(.ateBowl); c.step = 2 }
                case 2: if walk(to: b + (b < screen.midX ? 90 : -90), speed: 60) { c.step = 3; c.stepUntil = now.addingTimeInterval(1.4) }
                default:
                    c.anim = "hiss"                                             // the retch
                    if now >= c.stepUntil {
                        events.append(.vomited(at: CGPoint(x: c.x + c.dir * 30, y: screen.minY)))
                        c.step = 4
                    }
                }
                return .aloof
            }
        case .secretary:
            // dinner is waiting and she hasn't eaten: go and stand by the bowl looking at her
            if w.bowlFull, let b = w.bowl {
                if walk(to: b + (b < screen.midX ? 70 : -70)) { c.dir = dk > 0 ? 1 : -1; c.anim = "stare" }
                return .neutral
            }
        case .supervisor:
            if let b = w.bowl {
                if walk(to: b + (b < screen.midX ? 80 : -80)) {
                    c.dir = b >= c.x ? 1 : -1
                    // a meal that sits there too long gets you a look
                    if w.bowlFull && now.timeIntervalSince(c.settledAt) > 8, let cur = w.cursor { c.dir = cur.x >= c.x ? 1 : -1; c.anim = "glare" }
                    else { c.anim = "wrapsit" }
                }
                return .neutral
            }
        case .tattler:
            if w.trayDirty, let t = w.tray {
                if walk(to: t + (t < screen.midX ? 60 : -60)) {
                    if let cur = w.cursor { c.dir = cur.x >= c.x ? 1 : -1 }
                    c.anim = "pawlift"
                    if c.step == 0 { c.step = 1; events.append(.tattled) }
                }
                return .aloof
            }
        case .sultan:
            // walks up and looks at her until she gives up her spot (or outstares him)
            if c.step == 0 {
                if walk(to: w.kici.x + (c.x < w.kici.x ? -70 : 70)) { c.step = 1; c.stepUntil = now.addingTimeInterval(6) }
                return .neutral
            }
            if c.step == 1 {
                c.dir = dk > 0 ? 1 : -1; c.anim = "stare"
                if abs(dk) > 220 || now >= c.stepUntil { c.step = 2 }
                return .staring
            }
        case .windowWatcher:
            if let cur = w.cursor {
                if walk(to: cur.x + (c.x < cur.x ? -80 : 80)) { c.dir = cur.x >= c.x ? 1 : -1; c.anim = "wrapsit" }
                return f >= 0.7 ? .neutral : .aloof
            }
        case .nightVisitor:
            // ignored for twenty seconds: turns his back
            if near { c.ignoredSince = nil } else if c.ignoredSince == nil { c.ignoredSince = now }
            if let i = c.ignoredSince, now.timeIntervalSince(i) > 20 { c.anim = "sitback"; return .aloof }
        case .wallStarer:
            // stares at one spot ... and then lets it have it
            if now >= c.poseUntil {
                if c.step % 2 == 0 { hold("stare", 4) } else { hold("bat", 0.7) }
                c.step += 1
            }
            if f < 0.7 || !near { return .neutral }
        case .hugger:
            if f < 0.3 { if near { c.dir = dk > 0 ? 1 : -1; c.anim = "hiss" } else { c.anim = "sit" }; return .bluster }
            if f >= 0.7, w.kiciOnFloor {
                if walk(to: w.kici.x + (c.x < w.kici.x ? -40 : 40), speed: 160) { c.dir = dk > 0 ? 1 : -1; c.anim = "headbump" }
                return .neutral
            }
        case .reformed:
            // until she knows him, he comes for her
            if f < 0.3 {
                if w.kiciOnFloor { _ = walk(to: w.kici.x, speed: 170) } else { c.dir = dk > 0 ? 1 : -1; c.anim = "glare" }
                return .bully
            }
        case .queen:
            if f < 0.7 {
                if near && abs(dk) < 190 { c.dir = dk > 0 ? 1 : -1; c.anim = "hiss" } else if now >= c.poseUntil { hold("wrapsit", 3) }
                return .hostile
            }
        case .waiter:
            if c.step == 0 { c.dir = screen.midX > c.x ? 1 : -1; c.anim = "sit"; return .aloof }      // waiting to be let in
        case .feral:
            if now >= c.poseUntil { hold(random(0...1) < 0.5 ? "lookaround" : "crouch", 2) }
            return .aloof
        default: break
        }

        // the bag game, with a friend: hide, be pounced on, swap, pounce on her, and a wash to end it
        if f >= 0.7, let bag = w.bag, c.bag < 9 {
            if c.bag == 0 { c.bag = 1 }
            switch c.bag {
            case 1:                                                    // go and get in
                if walk(to: bag) { c.bag = 2; c.hidden = true; c.bagUntil = now.addingTimeInterval(12) }
                return .neutral
            case 2:                                                    // hidden, rustling; waiting to be pounced on
                c.anim = "crouch"
                if (w.kiciAnim == "leap" && abs(w.kici.x - bag) < 90) || now >= c.bagUntil {
                    c.hidden = false; c.bag = 3; hold("happy", 1.2); c.bagUntil = now.addingTimeInterval(1.2)
                }
                return .neutral
            case 3:                                                    // out it springs, all surprise
                if now >= c.bagUntil {
                    c.bag = 4; events.append(.bagTurn); c.bagUntil = now.addingTimeInterval(14)
                }
                return .neutral
            case 4:                                                    // her turn: wait a little way off
                let off = bag + (c.x <= bag ? -170 : 170)
                if walk(to: off) { c.dir = bag >= c.x ? 1 : -1; c.anim = "sit" }
                if w.kiciInBag { c.bag = 5 }
                if now >= c.bagUntil { c.bag = 7 }
                return .neutral
            case 5:                                                    // creep up on the bag
                c.anim = "stalk"
                if walk(to: bag + (c.x <= bag ? -100 : 100), speed: 40) { c.anim = "crouch" }
                if !w.kiciInBag && w.kiciAnim == "leap" { c.bag = 6; hold("happy", 1.4); c.bagUntil = now.addingTimeInterval(1.4) }
                if now >= c.bagUntil.addingTimeInterval(20) { c.bag = 7 }
                return .neutral
            case 6:
                if now >= c.bagUntil { c.bag = 7 }
                return .neutral
            default:                                                   // and a wash, by mutual consent
                hold("groom", 3.0); c.bag = 9
                events.append(.bagGameOver)
                return .neutral
            }
        }
        // she's asleep in the sunbeam: a friend asks (a nose touch) before lying down next to her
        if f >= 0.7, w.kiciSunbathing, w.sunbeam != nil, c.share < 3 {
            switch c.share {
            case 0:
                if walk(to: w.kici.x + (c.x <= w.kici.x ? -1 : 1) * (f >= 0.95 ? 18 : 40)) {     // (a real friend: a cat pile)
                    c.dir = w.kici.x >= c.x ? 1 : -1; hold("headbump", 1.6); c.share = 2
                    events.append(.askedToShare)
                }
                return .neutral
            default:
                guard let ok = w.shareAllowed else { return .neutral }
                if ok {
                    if c.spot != 3 { c.spot = 3; hold("sprawl", 999) }
                    c.anim = "sprawl"
                } else {
                    c.share = 3; hold("lookaway", 1.6)
                    c.stopX = c.x + (c.x <= w.kici.x ? -220 : 220)
                }
                return .neutral
            }
        }
        if c.spot == 3 { c.anim = "sprawl"; return .neutral }
        // places: whoever notices the box or the sunbeam empty, has it
        if c.wantsSpot == nil { c.wantsSpot = random(0...1) < 0.45 }
        if c.wantsSpot == true {
            if c.spot == 0 {
                if let b = w.box, !w.kiciInBox, abs(w.kici.x - b) > 60 { if walk(to: b) { c.spot = 1 } ; return .neutral }
                if let s = w.sunbeam, !w.kiciSunbathing {
                    let mid = (s.lowerBound + s.upperBound) / 2
                    if walk(to: mid) { c.spot = 2 }
                    return .neutral
                }
            }
            if c.spot == 1 {
                if w.box == nil || w.kiciInBox { c.spot = 0; c.wantsSpot = false } else {
                    if now >= c.poseUntil { hold(random(0...1) < 0.5 ? "sit" : "lookaround", 3) }
                    return .neutral
                }
            }
            if c.spot == 2 {
                if w.sunbeam == nil { c.spot = 0; c.wantsSpot = false } else { c.anim = "sprawl"; return .neutral }
            }
        }
        // a step back to where it stopped, if it wandered off for any of that
        if abs(c.x - c.stopX) > 3 && c.share == 3 { _ = walk(to: c.stopX); return .neutral }

        // rev 19: a best friend stays the night
        if f >= 0.99, w.night, !c.sleepover { c.sleepover = true; events.append(.sleepover) }
        if c.sleepover {
            if !w.night { c.sleepover = false; c.settleUntil = now.addingTimeInterval(20) }
            else {
                c.settleUntil = max(c.settleUntil, now.addingTimeInterval(120))
                if w.kiciOnFloor, walk(to: w.kici.x + (c.x <= w.kici.x ? -34 : 34)) { c.anim = w.kiciAnim == "nap" || w.kiciAnim == "paweyes" ? "nap" : "rest" }
                return .neutral
            }
        }
        // rev 19: socialising (a tussle, a stare-down, marking her things, a present)
        if c.social != 0 {
            switch c.social {
            case 1:
                if c.socialUntil == .distantPast {
                    if walk(to: w.kici.x + (c.x <= w.kici.x ? -36 : 36)) {
                        c.socialUntil = now.addingTimeInterval(6); events.append(.playFight(at: c.x))
                    }
                    return .neutral
                }
                if now < c.socialUntil { c.anim = "wrestle"; return .neutral }
                c.social = 0; hold("groom", 2.5)
            case 2:
                if c.socialUntil == .distantPast {
                    if walk(to: w.kici.x + (c.x <= w.kici.x ? -130 : 130)) {
                        c.dir = w.kici.x >= c.x ? 1 : -1
                        c.socialUntil = now.addingTimeInterval(random(6...10)); events.append(.stareStart(at: c.x))
                    }
                    return .neutral
                }
                if now < c.socialUntil { c.anim = "stare"; return .neutral }
                let kiciWins = random(0...1) < 0.5
                events.append(.stareDown(kiciWins: kiciWins))
                c.social = 0
                if kiciWins { hold("lookaway", 1.6); c.settleUntil = now.addingTimeInterval(1.6) }   // it blinked: off it goes
                else { hold("slowblink", 1.4) }
            case 3:
                if c.socialUntil == .distantPast {
                    if walk(to: c.socialX) { c.socialUntil = now.addingTimeInterval(2.2); events.append(.marked(at: c.socialX)) }
                    return .neutral
                }
                if now < c.socialUntil { c.anim = "headbump"; return .neutral }
                c.social = 0
            case 4:
                events.append(.droppedToy(at: CGPoint(x: c.x + c.dir * 30, y: w.screen.minY)))
                c.social = 0; hold("sit", 1.5)
            default: c.social = 0
            }
            return .neutral
        }
        if c.nextSocialAt == nil { c.nextSocialAt = now.addingTimeInterval(random(6...16)) }
        if now >= c.nextSocialAt! {
            c.nextSocialAt = now.addingTimeInterval(random(20...40))
            if f >= 0.85, w.kiciOnFloor, abs(dk) < 320, !c.done.contains(1) { c.social = 1; c.done.insert(1); c.socialUntil = .distantPast; return .neutral }
            if f < 0.3, w.kiciOnFloor, abs(dk) < 450, !c.done.contains(2), random(0...1) < 0.6 { c.social = 2; c.done.insert(2); c.socialUntil = .distantPast; return .neutral }
            if f < 0.6, let x = w.marks.randomElement(), !c.done.contains(3), random(0...1) < 0.5 {
                c.social = 3; c.done.insert(3); c.socialX = x; c.socialUntil = .distantPast; return .neutral
            }
            if f >= 0.7, !c.done.contains(4), random(0...1) < 0.35 { c.social = 4; c.done.insert(4); return .neutral }
        }
        // the usual: what it does while it hangs about depends on how well they know each other
        let close = near && abs(dk) < 70
        if close && f >= 0.7 && w.kiciAnim == "headbump" && c.anim != "headbump" { c.poseUntil = now }
        // a quarrel fizzling out: she looked away, so does it
        if near && f < 0.3 && w.kiciAnim == "lookaway" && c.anim != "lookaway" { hold("lookaway", 2.4); return .neutral }
        if now >= c.poseUntil {
            if close && f >= 0.7 && w.kiciAnim == "headbump" { hold("headbump", 2.0) }
            else if close && f >= 0.7 { hold("groom", 3.0) }
            else if near && f >= 0.3 && abs(dk) < 200 { hold(random(0...1) < 0.5 ? "slowblink" : "sit", 2.0) }
            else if near && f < 0.3 { hold("sit", 1.0) }                         // wary
            else {
                let r = random(0...1)
                hold(r < 0.45 ? "groom" : r < 0.8 ? "sit" : "rest", random(2.5...5))
            }
        }
        return .neutral
    }

    private func step(_ c: inout Cat, to x: CGFloat, speed: CGFloat, dt: CGFloat) {
        let dx = x - c.x
        let d = min(abs(dx), speed * dt)
        c.x += dx >= 0 ? d : -d
        if abs(dx) > 0.5 { c.dir = dx > 0 ? 1 : -1 }
    }
}
