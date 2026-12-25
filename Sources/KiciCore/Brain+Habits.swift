import Foundation
import CoreGraphics

/// Rev 14: nine interactions that react to what you're doing at the Mac, and two that build up over time.
///   scrolling (she watches the page go by), sleeping on the cursor, batting what you drag, a pounce at
///   the Dock when an app opens, the battery (flat when it's low, to the warm spot when it's plugged in),
///   bedtime, the mirror, tricks (clicker training), and the moments the photo booth catches.
struct Habits {
    // scrolling
    var scrollSeenAt: Date?
    var nextScrollBatAt: Date?
    var nextFlingPounceAt = Date.distantPast
    var flingAt: (point: CGPoint, at: Date)?
    // the cursor
    var curlCursor: CGPoint?                      // where the cursor was when she settled on it
    var nextCursorNapAt: Date?
    // dragging
    var dragging = false
    var dragInterest: Bool?                       // rolled once per drag
    var scrollInterest: Bool?                     // rolled once per bout of scrolling
    var drop: (point: CGPoint, at: Date)?
    // the Dock
    var dockPounce: (dir: CGFloat, at: Date)?
    var nextDockAt = Date.distantPast
    // the battery
    var warmUntil: Date?
    // bedtime
    var bedSince: Date?
    var bedSnoozeUntil = Date.distantPast
    var nextYawnAt: Date?
    var nextNudgeAt: Date?
    var nudging = false
    // the mirror
    var nextMirrorAt: Date?
    var mirrorVisit: (until: Date, step: Int, stepUntil: Date)?
    var mirrorCooldownUntil = Date.distantPast
    // tricks
    var training: String?
    var trainingUntil = Date.distantPast
    var trainingRewards = 0
    var offering: (trick: String, until: Date)?
    var nextOfferAt = Date.distantPast
    var asked: (trick: String, at: Date, doing: String?)?
    var lastCorrect: Date?
}

/// The tricks she can learn, and the pose each one is.
public enum Tricks {
    public struct Info: Sendable { public let id: String, name: String, anim: String, seconds: Double }
    public static let all: [Info] = [
        .init(id: "sit", name: "Sit", anim: "sit", seconds: 2.2),
        .init(id: "highfive", name: "High five", anim: "highfive", seconds: 1.6),
        .init(id: "spin", name: "Spin", anim: "spin", seconds: 1.2),
        .init(id: "liedown", name: "Lie down", anim: "rest", seconds: 2.4),
    ]
    public static func info(_ id: String) -> Info? { all.first { $0.id == id } }
    /// Not tricks: the other things she offers while she works out what you want.
    static let distractions: [(String, Double)] = [("groom", 1.8), ("lookaround", 1.4), ("yawn", 1.6), ("pawlift", 1.2)]
}

extension PetBrain {
    static let cursorID = -5          // windowID tag for the leap up onto the cursor

    // MARK: - what the app tells her

    /// An app has just opened (its icon is bouncing in the Dock): `side` is where the Dock is.
    public func appLaunched(dock side: DockSide, now: Date) {
        guard mind.isOn("dockpounce"), now >= habits.nextDockAt, state != .sick, side != .hidden else { return }
        habits.nextDockAt = now.addingTimeInterval(25)
        if state == .napping { earTwitch(now: now); return }
        guard case .surface(let id, _) = place, hunt == nil, toy == nil, laser == nil else { return }
        let screen = cachedMap?.screen ?? CGRect(x: 0, y: 0, width: 1000, height: 800)
        let dir: CGFloat = side == .left ? -1 : side == .right ? 1 : (screen.midX >= position.x ? 1 : -1)
        facingRight = dir > 0
        // on the floor, and the Dock's below her: a pounce at it. Otherwise a hard stare in its direction.
        guard random(0...1) < mind.chance("dockpounce") else { return }
        if id == 0 {
            oneShot = ("crouch", now.addingTimeInterval(0.5)); oneShotQueue = [("wiggle", 0.5)]
            habits.dockPounce = (dir, now.addingTimeInterval(1.0))
        } else {
            oneShot = ("stare", now.addingTimeInterval(1.6))
        }
        events.append(.dockPounce)
    }

    /// The Mac has just been plugged in: she perks up and goes to the warm spot by the charger.
    public func pluggedIn(now: Date) {
        guard mind.isOn("battery") else { return }
        if state != .napping, case .surface = place { oneShot = ("happy", now.addingTimeInterval(1.2)) }
        habits.warmUntil = now.addingTimeInterval(600)
        events.append(.warmSpot)
    }

    /// You let go of something you were dragging, there.
    public func dragEnded(at p: CGPoint, now: Date) {
        guard habits.dragging else { return }
        habits.dragging = false
        guard mind.isOn("dragbat"), state != .napping, state != .sick, case .surface = place else { return }
        if hypot(p.x - position.x, p.y - position.y) < 600 { habits.drop = (p, now.addingTimeInterval(0.45)) }
    }

    /// Teach a trick: she comes over and starts offering things; click her when she does the right one.
    public func startTraining(_ trick: String, now: Date) {
        guard Tricks.info(trick) != nil, state != .sick else { return }
        if state == .napping { wake(now: now) }
        habits.training = trick
        habits.trainingRewards = 0
        habits.trainingUntil = now.addingTimeInterval(120)
        habits.nextOfferAt = now.addingTimeInterval(2)
        habits.offering = nil
        hunt = nil; plan = nil
    }

    /// The Brain window's play buttons.
    public func cursorNapSoon(now: Date) { habits.nextCursorNapAt = .distantPast; cursorStillSince = now.addingTimeInterval(-600) }
    public func mirrorSoon() { habits.nextMirrorAt = .distantPast; habits.mirrorCooldownUntil = .distantPast }

    public func stopTraining() { habits.training = nil; habits.offering = nil }
    public var trainingTrick: String? { habits.training }

    /// You clicked her during a lesson: right (she was doing it, or just did) or wrong.
    @discardableResult
    public func trainingClick(now: Date) -> Bool {
        guard let t = habits.training else { return false }
        let right = habits.offering.map { $0.trick == t } == true
            || habits.lastCorrect.map { now.timeIntervalSince($0) < 1.2 } == true
        if right {
            habits.trainingRewards += 1
            let gain = 0.11 + 0.08 * mind.trait("obedience")
            let p = min(1, trickProgress(t) + gain)
            setProgress("trick_" + t, p)
            habits.lastCorrect = nil
            events.append(.trickRewarded(t))
            if p >= 1 && !mind.knows("trick_" + t) {
                mind.learn("trick_" + t)
                events.append(.trickLearned(t))
            }
            // patience: a few in a row and she's had enough for now
            if habits.trainingRewards >= 4 + Int(mind.trait("patience") * 6) {
                habits.training = nil; habits.offering = nil
                oneShot = ("groom", now.addingTimeInterval(2.5))
            }
        } else {
            setProgress("trick_" + t, max(0, trickProgress(t) - 0.03))
            oneShot = ("lookaround", now.addingTimeInterval(1.0))
            events.append(.trickMissed)
        }
        return right
    }

    /// Ask for a trick (once she knows it she mostly obliges; before then, she might).
    public func askTrick(_ trick: String, now: Date) {
        guard let info = Tricks.info(trick), state != .sick else { return }
        if state == .napping { wake(now: now) }
        let p = trickProgress(trick)
        let does = mind.knows("trick_" + trick) ? random(0...1) < 0.75 + 0.25 * mind.trait("obedience") : random(0...1) < p * 0.5
        habits.asked = (trick, now, does ? info.anim : nil)
    }

    public func trickProgress(_ t: String) -> Double { mind.progress?["trick_" + t] ?? 0 }
    func setProgress(_ key: String, _ v: Double) {
        var p = mind.progress ?? [:]; p[key] = v; mind.progress = p
    }

    /// Bedtime: you clicked her while she was nudging you. Fine, half an hour more.
    public func snoozeBedtime(now: Date) {
        habits.bedSnoozeUntil = now.addingTimeInterval(1800)
        habits.nudging = false; habits.nextNudgeAt = nil
    }
    public var isNudgingBedtime: Bool { habits.nudging }

    /// Curled up on the cursor.
    public var isCurledOnCursor: Bool { if case .curled = place { return true }; return false }
    public var isLowBattery: Bool { lowBattery }

    func oneShotGlance(_ anim: String, _ s: Double, now: Date) { oneShot = (anim, now.addingTimeInterval(s)) }

    // MARK: - every frame (before anything else she might do)

    /// What she does about scrolling, dragging, the Dock and tricks: you're doing something, so these come
    /// before her own pastimes. Nil = nothing to do.
    func habitsStep(id: Int, map: SurfaceMap, world: WorldSnapshot, now: Date, dt: CGFloat, speedK: CGFloat) -> Bool? {
        guard state != .sick else { return nil }
        if let m = archStep(id: id, map: map, now: now, dt: dt, speedK: speedK) { return m }       // a fright first
        if let m = socialStep(id: id, map: map, world: world, now: now, dt: dt, speedK: speedK) { return m }
        if let m = quirksStep(id: id, map: map, world: world, now: now, dt: dt, speedK: speedK) { return m }
        if let m = homeGames(id: id, map: map, world: world, now: now, dt: dt, speedK: speedK) { return m }
        // a pounce at the Dock (after the crouch and wiggle)
        if let d = habits.dockPounce {
            if now < d.at { return false }
            habits.dockPounce = nil
            let s = currentSurface(id, map: map)
            let x = min(max(position.x + d.dir * 140, s.x0 + 30), s.x1 - 30)
            startJump(to: CGPoint(x: x, y: s.y), cornerX: nil, windowID: id, allowNearMiss: false)
            return true
        }
        // a trick on request
        if let a = habits.asked {
            if let tgt = world.cursor, now.timeIntervalSince(a.at) < 8 {
                if let m = comeToCursor(tgt, id: id, map: map, now: now, dt: dt, speedK: speedK) { return m }
            }
            habits.asked = nil
            facingRight = (world.cursor?.x ?? position.x + 1) >= position.x
            if let anim = a.doing, let info = Tricks.all.first(where: { $0.anim == anim }) {
                oneShot = (anim, now.addingTimeInterval(info.seconds))
                oneShotQueue = [("happy", 0.8)]
                events.append(.trickDone(info.id))
            } else {
                oneShot = ("groom", now.addingTimeInterval(2.2))           // she's a cat
                events.append(.trickRefused)
            }
            return false
        }
        // a lesson
        if let t = habits.training {
            if now >= habits.trainingUntil { habits.training = nil; habits.offering = nil; return nil }
            habitsEngaged = true
            if let c = world.cursor, let m = comeToCursor(c, id: id, map: map, now: now, dt: dt, speedK: speedK) { return m }
            if let c = world.cursor { facingRight = c.x >= position.x }
            if let o = habits.offering, now < o.until {
                if o.trick == t { habits.lastCorrect = now }
                life.anim = Tricks.info(o.trick)?.anim ?? o.trick
                return false
            }
            habits.offering = nil
            if now < habits.nextOfferAt { life.anim = "sit"; return false }
            // what she offers: the more she's learned it, the likelier the right thing
            let p = 0.25 + 0.55 * trickProgress(t)
            if random(0...1) < p, let info = Tricks.info(t) {
                habits.offering = (t, now.addingTimeInterval(info.seconds))
            } else if random(0...1) < 0.5, let other = Tricks.all.filter({ $0.id != t }).randomElement() {
                habits.offering = (other.id, now.addingTimeInterval(other.seconds))
            } else {
                let d = Tricks.distractions[Int(random(0...Double(Tricks.distractions.count) - 0.001))]
                habits.offering = (d.0, now.addingTimeInterval(d.1))
            }
            habits.nextOfferAt = now.addingTimeInterval(random(2.4...4.0))
            return false
        }
        guard state != .napping else { habits.dragging = false; return nil }
        // something being dragged: stalk along underneath it and bat at it; pounce where it's let go
        if let p = habits.drop {
            if now < p.at { life.anim = "crouch"; return false }
            habits.drop = nil
            let s = map.landing(x: p.point.x, from: p.point.y + 30, to: map.screen.minY) ?? map.surfaces[0]
            let x = min(max(p.point.x, s.x0 + 20), s.x1 - 20)
            startJump(to: CGPoint(x: x, y: s.y), cornerX: nil, windowID: s.windowID, allowNearMiss: false)
            events.append(.pouncedDrop)
            return true
        }
        if world.drag == nil { habits.dragInterest = nil }
        else if habits.dragInterest == nil { habits.dragInterest = random(0...1) < mind.chance("dragbat") }
        if mind.isOn("dragbat"), habits.dragInterest == true, let d = world.drag, !world.perchTracked, case .surface = place {
            habits.dragging = true
            habitsEngaged = true
            hunt = nil
            let s = currentSurface(id, map: map)
            let above = d.y - s.y
            if above > -10 && above < 420 && d.x > s.x0 - 40 && d.x < s.x1 + 40 {
                let dx = d.x - position.x
                if abs(dx) > 24 {
                    life.runAnim = abs(dx) > 160 ? nil : "stalk"
                    return goTo(id, x: d.x, id: id, map: map, now: now, dt: dt, speedK: speedK,
                                speed: abs(dx) > 160 ? tuning.nav.runSpeed * speedK : tuning.stalkSpeed * 1.6 * speedK) ?? false
                }
                facingRight = dx >= 0
                life.anim = above > 90 ? "swat" : "bat"
                return false
            }
            facingRight = d.x >= position.x
            life.anim = "stare"
            return false
        }
        if world.drag == nil, habits.dragging, habits.drop == nil { habits.dragging = false }
        // a fast fling of the page: crouch, wiggle, and pounce at it
        if let f = habits.flingAt {
            if now < f.at { life.anim = now < f.at.addingTimeInterval(-0.5) ? "crouch" : "wiggle"; return false }
            habits.flingAt = nil
            startJump(to: CGPoint(x: f.point.x, y: f.point.y), cornerX: nil, windowID: id, allowNearMiss: false)
            events.append(.pouncedScroll)
            return true
        }
        // the page scrolling by
        if world.scrollPoint == nil && habits.scrollSeenAt == nil { habits.scrollInterest = nil }
        else if world.scrollPoint != nil && habits.scrollInterest == nil { habits.scrollInterest = random(0...1) < mind.chance("scrollwatch") }
        if mind.isOn("scrollwatch"), habits.scrollInterest == true, let sp = world.scrollPoint, case .surface = place, hunt == nil {
            let s = currentSurface(id, map: map)
            let below = s.y - sp.y, beside = abs(sp.x - position.x)
            let inView = (below > 20 && below < 520 && sp.x > s.x0 - 60 && sp.x < s.x1 + 60) || (beside < 420 && abs(below) < 520)
            if inView {
                if habits.scrollSeenAt == nil { oneShot = nil; oneShotQueue = [] }     // whatever she was doing can wait
                habits.scrollSeenAt = now
                habitsEngaged = true
                facingRight = sp.x >= position.x
                if abs(world.scrollSpeed) > 2600 && now >= habits.nextFlingPounceAt && beside < 320 && random(0...1) < 0.5 {
                    habits.nextFlingPounceAt = now.addingTimeInterval(random(60...150))
                    habits.flingAt = (sp, now.addingTimeInterval(1.1))
                    return false
                }
                // now and then, a paw at it
                if habits.nextScrollBatAt == nil { habits.nextScrollBatAt = now.addingTimeInterval(random(4...9)) }
                if now >= habits.nextScrollBatAt!, oneShot == nil {
                    habits.nextScrollBatAt = now.addingTimeInterval(random(4...9))
                    oneShot = ("bat", now.addingTimeInterval(0.7))
                }
                life.anim = "scrollwatch"
                return false
            }
        }
        if let s = habits.scrollSeenAt {
            if now.timeIntervalSince(s) < 2.0 { life.anim = "scrollwatch"; return false }
            habits.scrollSeenAt = nil
        }
        return nil
    }

    /// Walk over to below the cursor on whatever she can stand on; nil once she's there.
    func comeToCursor(_ c: CGPoint, id: Int, map: SurfaceMap, now: Date, dt: CGFloat, speedK: CGFloat) -> Bool? {
        let s = map.landing(x: c.x, from: c.y, to: map.screen.minY) ?? map.surfaces[0]
        let want = c.x + (position.x <= c.x ? -50 : 50)
        if s.windowID != id {
            return goTo(s.windowID, x: want, id: id, map: map, now: now, dt: dt, speedK: speedK)
        }
        if abs(want - position.x) > 40 {
            return goTo(id, x: want, id: id, map: map, now: now, dt: dt, speedK: speedK, speed: tuning.trotSpeed * speedK)
        }
        return nil
    }

    // MARK: - her own pastimes (from lifeStep, when nothing else is on)

    func pastimeStep(id: Int, map: SurfaceMap, world: WorldSnapshot, now: Date, dt: CGFloat, speedK: CGFloat) -> Bool? {
        guard state != .sick, state != .napping else { return nil }
        if let m = bedtimeStep(id: id, map: map, world: world, now: now, dt: dt, speedK: speedK) { return m }
        if let m = mirrorStep(id: id, map: map, world: world, now: now, dt: dt, speedK: speedK) { return m }
        if let m = warmSpotStep(id: id, map: map, now: now, dt: dt, speedK: speedK) { return m }
        if let m = cursorNapStep(id: id, map: map, world: world, now: now, dt: dt, speedK: speedK) { return m }
        if let m = homeVisits(id: id, map: map, world: world, now: now, dt: dt, speedK: speedK) { return m }
        if let m = socialVisits(id: id, map: map, world: world, now: now, dt: dt, speedK: speedK) { return m }
        if let m = quirksIdle(id: id, map: map, world: world, now: now, dt: dt, speedK: speedK) { return m }
        if let m = moodsStep(id: id, map: map, world: world, now: now, dt: dt, speedK: speedK) { return m }
        return nil
    }

    /// The cursor hasn't moved for a few minutes: she climbs up and curls round it.
    func cursorNapStep(id: Int, map: SurfaceMap, world: WorldSnapshot, now: Date, dt: CGFloat, speedK: CGFloat) -> Bool? {
        guard mind.isOn("cursornap"), let c = world.cursor, let still = cursorStillSince, hunt == nil else {
            habits.nextCursorNapAt = nil; return nil
        }
        let idle = now.timeIntervalSince(still)
        if habits.nextCursorNapAt == nil { habits.nextCursorNapAt = still.addingTimeInterval(random(150...300)) }
        guard idle > 0, now >= habits.nextCursorNapAt!, c.y < map.screen.maxY - 40, c.y > map.screen.minY + 30 else { return nil }
        // somewhere below the cursor to leap up from (it may end just short of it): where she is if she
        // can make it from here, otherwise the highest such thing
        func reaches(_ s: Surface) -> Bool { s.y <= c.y - 20 && c.y - s.y < 520 && c.x >= s.x0 - 70 && c.x <= s.x1 + 70 }
        let here = currentSurface(id, map: map)
        let under = reaches(here) ? here : map.surfaces.filter(reaches).max { $0.y < $1.y }
        guard let s = under else { habits.nextCursorNapAt = now.addingTimeInterval(120); return nil }
        habitsEngaged = true
        if s.windowID != id {
            if let m = goTo(s.windowID, x: c.x, id: id, map: map, now: now, dt: dt, speedK: speedK) { return m }
            habits.nextCursorNapAt = now.addingTimeInterval(120)                 // can't get up there
            return nil
        }
        // as close as she can get (the cursor may be just past the end of what she's standing on)
        if abs(c.x - position.x) > 6, let m = goTo(id, x: c.x, id: id, map: map, now: now, dt: dt, speedK: speedK) { return m }
        guard abs(c.x - position.x) < 70 else { habits.nextCursorNapAt = now.addingTimeInterval(120); return nil }
        habits.curlCursor = c
        habits.nextCursorNapAt = nil
        startJump(to: CGPoint(x: c.x, y: c.y - 18), cornerX: nil, windowID: Self.cursorID, allowNearMiss: false)
        return true
    }

    /// Asleep on the cursor: move it and she rolls off, and gives you a look when she's landed.
    func curledTick(at p: CGPoint, world: WorldSnapshot, now: Date) {
        position = p
        let moved = world.cursor.map { c in habits.curlCursor.map { hypot(c.x - $0.x, c.y - $0.y) > 5 } ?? true } ?? true
        if moved || state != .napping {
            let dir: CGFloat = random(0...1) < 0.5 ? -1 : 1
            place = .air(vx: dir * 70, vy: 160)
            if moved { events.append(.rolledOff); oneShotQueue = [("glare", 2.2)] }
            state = .roaming; napUntil = nil
            habits.curlCursor = nil
        }
    }

    /// Plugged in: down to the warm spot by the charger for a while.
    func warmSpotStep(id: Int, map: SurfaceMap, now: Date, dt: CGFloat, speedK: CGFloat) -> Bool? {
        guard let u = habits.warmUntil else { return nil }
        if now >= u { habits.warmUntil = nil; return nil }
        let x = chargerSide < 0 ? map.screen.minX + 50 : map.screen.maxX - 50
        if let m = goTo(0, x: x, id: id, map: map, now: now, dt: dt, speedK: speedK) { return m }
        habits.warmUntil = nil
        state = .napping
        napUntil = now.addingTimeInterval(random(240...420))
        return false
    }

    /// Past your bedtime and you're still up: yawns, then lying across your window, then coming to get you.
    func bedtimeStep(id: Int, map: SurfaceMap, world: WorldSnapshot, now: Date, dt: CGFloat, speedK: CGFloat) -> Bool? {
        let youreUp = cursorStillSince.map { now.timeIntervalSince($0) < 90 } ?? false
        guard mind.isOn("bedtime"), world.pastBedtime, youreUp, now >= habits.bedSnoozeUntil else {
            if !world.pastBedtime { habits.bedSince = nil; habits.bedSnoozeUntil = .distantPast }
            habits.nudging = false
            return nil
        }
        if habits.bedSince == nil { habits.bedSince = now }
        let late = now.timeIntervalSince(habits.bedSince!) / 60
        // yawning, more and more
        if habits.nextYawnAt == nil { habits.nextYawnAt = now.addingTimeInterval(random(60...180)) }
        if now >= habits.nextYawnAt!, oneShot == nil, case .surface = place {
            habits.nextYawnAt = now.addingTimeInterval(random(late > 20 ? 45...90 : 90...200))
            oneShot = ("yawn", now.addingTimeInterval(1.6))
        }
        guard late >= 20, let a = world.active else { habits.nudging = false; return nil }
        habitsEngaged = true
        if late < 40 {
            // lying across the bottom of what you're working on
            let home = map.home(of: a.id)
            let s = map.surfaces.first { $0.windowID == home } ?? map.surfaces[0]
            let x = min(max(a.frame.midX, s.x0 + 30), s.x1 - 30)
            if let m = goTo(home, x: x, id: id, map: map, now: now, dt: dt, speedK: speedK) { return m }
            if oneShot == nil { life.anim = "sprawl" }
            return false
        }
        // then she comes to get you: under the cursor, a look up at you, a look toward the menu bar
        habits.nudging = true
        if habits.nextNudgeAt == nil { habits.nextNudgeAt = now }
        if now >= habits.nextNudgeAt!, let c = world.cursor {
            if let m = comeToCursor(c, id: id, map: map, now: now, dt: dt, speedK: speedK) { return m }
            habits.nextNudgeAt = now.addingTimeInterval(random(150...240))
            facingRight = c.x >= position.x
            oneShot = ("beg", now.addingTimeInterval(2.0)); oneShotQueue = [("lookback", 1.6), ("yawn", 1.6)]
            events.append(.bedtimeNudge)
        }
        return nil
    }

    /// The mirror on the floor: there's another cat in there! (Every so often she goes for a look.)
    func mirrorStep(id: Int, map: SurfaceMap, world: WorldSnapshot, now: Date, dt: CGFloat, speedK: CGFloat) -> Bool? {
        guard let mx = world.mirror, mind.isOn("mirror") else { habits.mirrorVisit = nil; habits.nextMirrorAt = nil; return nil }
        if habits.nextMirrorAt == nil { habits.nextMirrorAt = now.addingTimeInterval(random(40...120)) }
        let ms = propSurface("mirror", world, map)
        let near = id == ms.id && abs(position.x - mx) < 110
        if habits.mirrorVisit == nil {
            let passing = near && now >= habits.mirrorCooldownUntil
            guard passing || now >= habits.nextMirrorAt! else { return nil }
            habits.nextMirrorAt = now.addingTimeInterval(random(600...1100))
            habits.mirrorVisit = (now.addingTimeInterval(40), 0, now)
        }
        guard var v = habits.mirrorVisit, now < v.until else { habits.mirrorVisit = nil; return nil }
        habitsEngaged = true
        let side: CGFloat = position.x <= mx ? -1 : 1
        let stand = mx + side * 46
        if v.step == 0 {
            if let m = goTo(ms.id, x: stand, id: id, map: map, now: now, dt: dt, speedK: speedK) { return m }
            facingRight = mx >= position.x
            let n = mind.progress?["mirror"] ?? 0
            setProgress("mirror", n + 1)
            if n < 3 {                                       // a strange cat! puff up, hiss, back off
                oneShot = ("hiss", now.addingTimeInterval(1.6)); oneShotQueue = [("stare", 1.0)]
                v.step = 1; v.stepUntil = now.addingTimeInterval(2.8)
                events.append(.mirrorHiss)
            } else if n < 8 {                                // curious: look, a paw at it, a nose to it
                oneShot = ("stare", now.addingTimeInterval(1.8)); oneShotQueue = [("pawlift", 1.0), ("headbump", 1.4)]
                v.step = 2; v.stepUntil = now.addingTimeInterval(4.4)
                events.append(.mirrorCurious)
            } else {                                         // seen it: a glance (and now and then, a groom)
                if !mind.knows("mirror") { mind.learn("mirror"); events.append(.mirrorKnown) }
                oneShot = random(0...1) < 0.2 ? ("groom", now.addingTimeInterval(2.4)) : ("lookaway", now.addingTimeInterval(1.0))
                v.step = 2; v.stepUntil = now.addingTimeInterval(2.6)
            }
            habits.mirrorVisit = v
            return false
        }
        if now < v.stepUntil { facingRight = mx >= position.x; return false }
        if v.step == 1 {                                     // backing off from the stranger
            let away = mx + side * 190
            if let m = goTo(ms.id, x: away, id: id, map: map, now: now, dt: dt, speedK: speedK, speed: tuning.nav.runSpeed * speedK) { return m }
        }
        habits.mirrorVisit = nil
        habits.mirrorCooldownUntil = now.addingTimeInterval(240)
        return nil
    }
}

/// Where the Dock is (for the pounce when an app opens).
public enum DockSide: Sendable { case bottom, left, right, hidden }
