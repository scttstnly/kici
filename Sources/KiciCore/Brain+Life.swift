import Foundation
import CoreGraphics

// Rev 7: the things that give her more of a life of her own and more to do with you.
// Zoomies, knocking things off, dreams, the sunbeam, the cardboard box, the feather wand, fetch,
// a daily rhythm (with breakfast begging), the visitor cat, and favourites.

/// A small prop on a window top that she pushes off the edge (pen, mug).
public struct PropOutput: Equatable, Sendable {
    public var kind: String
    public var position: CGPoint
}

struct Knick {
    var kind: String
    var windowID: Int
    var offset: CGFloat
    var pos: CGPoint
    var air: CGVector?
    var pushDir: CGFloat
    var pauseUntil: Date?
    var nextPauseAt: Date?
    var knocked = false
    var removeAt: Date?
    var spawnedAt: Date
}

struct Fetch {
    enum Phase { case chase, carry, wait }
    var phase: Phase
    var waitUntil: Date?
}

enum NapSpot: Equatable { case sun, window(Int), bed(CGFloat), hammock }

/// The ball, for the renderer: its bottom point and how far it has rolled (radians).
public struct BallOutput: Equatable, Sendable {
    public var position: CGPoint
    public var angle: CGFloat
    /// Rolling, flying or being dragged (the app keeps rendering at full rate only while it moves).
    public var moving: Bool
    /// What it is: "ball", "paper", "yarn" or "ice".
    public var kind: String = "ball"
    /// An ice cube melting away: 1 = whole, 0 = gone.
    public var size: CGFloat = 1
}

/// One meeting with a stranger: does it fizzle out, and has it run its course?
struct Encounter {
    var id: Int
    var startedAt: Date
    var defuses: Bool
    var done = false
}

struct Away {
    var side: CGFloat          // -1 left, +1 right
    var gone = false           // she's off the screen
    var returning = false
}

struct Ball {
    var pos: CGPoint
    var vel: CGVector
    var surface: Int?          // the window (0 = floor) it's rolling on; nil while it's in the air
    var offset: CGFloat = 0    // x from that window's left edge
    var angle: CGFloat = 0
    var held = false
    static let radius: CGFloat = 9
    /// Rev 19: paper (light, bouncy, stops quick), yarn, ice (slides, and melts).
    var kind = "ball"
    var meltAt: Date?
    var born = Date()
    var friction: CGFloat { ["paper": 520, "yarn": 380, "ice": 220][kind] ?? 320 }
    /// Rev 20: you threw it (off the screen = put away, not lost); how much yarn has unravelled (pt);
    /// when she last touched it.
    var thrownByYou = false
    var tossedAway = false
    var unravelled: CGFloat = 0
    var touchedAt = Date()
    static let yarnLength: CGFloat = 9000
    var bounce: CGFloat { ["paper": 0.6, "ice": 0.2][kind] ?? 0.4 }
}

/// All of rev 7's state, kept in one place on the brain.
struct Life {
    var zoomiesEnabled = true
    var knickEnabled = true
    // from the world / metrics, for code that doesn't get them passed in
    var hour: Double?
    var sunbeam: ClosedRange<CGFloat>?
    var favouriteWindowID: Int?
    var engagement = 0.5
    var hunger = 0.8
    var sad = false
    var night: Bool?
    var weather: WorldClock.Weather?
    // dinner and the litter tray
    var mealAnnounced = false
    var mealGiveUpAt: Date?
    var mealRetryAt: Date?
    var litter: LitterTrip?
    // zoomies
    var nextZoomAt: Date?
    var zoomUntil: Date?
    var zoomTarget: (id: Int, x: CGFloat)?
    // knocking things off
    var nextKnickAt: Date?
    var forcedKnick = false
    var knick: Knick?
    // dreams and wishes
    var recent: [String] = []
    var nextDreamAt: Date?
    var dreamUntil: Date?
    var nextWishAt: Date?
    // naps somewhere nice
    var napSpot: NapSpot?
    var sunbathing = false
    // the box
    var boxSeen = false
    var nextBoxVisitAt: Date?
    // the feather wand
    var lastFeather: CGPoint?
    var featherStillSince: Date?
    var featherCooldown: Date?
    // fetch
    var fetch: Fetch?
    // breakfast
    var begAfterCall = false
    var begUntil: Date?
    // the visitor
    var visitorGreetedAt: Date?
    var visitorEngaged = false
    var encounter: Encounter?
    var m = Manners()
    var hot = false
    // the ball
    var ball: Ball?
    var ballPlayUntil: Date?
    var nextBallInterestAt: Date?
    var batCooldown: Date?
    var ballLost: (until: Date, x: CGFloat)?
    // the scratching post
    var nextScratchAt: Date?
    var scratchWanted = false
    var scratchUntil: Date?
    var wasNapping = false
    var lastNow: Date?
    // pomodoro: off the side of the screen to come and get you
    var away: Away?
    // this frame's overrides
    var anim: String?
    var runAnim: String?
}

public extension PetBrain {
    static let boxID = -3        // windowID tag for the hop into the cardboard box
    static let heldToy = -4      // toy.windowID while you're dragging it
    static let mouthToy = -5     // toy.windowID while she carries it

    var zoomiesEnabled: Bool { get { life.zoomiesEnabled } set { life.zoomiesEnabled = newValue } }
    var knickEnabled: Bool { get { life.knickEnabled } set { life.knickEnabled = newValue } }

    /// Zoomies, right now.
    func startZoomies(now: Date) {
        guard state != .sick else { return }
        if state == .napping { wake(now: now) }
        life.zoomUntil = now.addingTimeInterval(random(9...14))
        life.zoomTarget = nil
        hunt = nil; oneShot = nil
    }

    /// Put something on her window to knock off, at the next chance.
    func knockSomethingOffSoon(now: Date) { life.nextKnickAt = now; life.forcedKnick = true }

    /// You clicked the prop before it went over the edge.
    func saveKnick(now: Date) {
        guard let k = life.knick, !k.knocked, k.air == nil else { return }
        life.knick = nil
        events.append(.knickSaved)
        if case .surface = place, state != .sick { oneShot = ("glare", now.addingTimeInterval(1.5)) }
    }

    /// The menu's "toy" button: a toy mouse appears at her feet, ready to throw.
    func giveToy(now: Date) {
        guard toy == nil else { return }
        guard case .surface(let id, _) = place else {
            // not standing anywhere just now: drop it in near her, it lands where it lands
            toy = Toy(windowID: 0, offset: 0, air: CGVector(dx: 0, dy: 0),
                      pos: CGPoint(x: position.x, y: position.y + 40), offeredAt: now)
            return
        }
        let x = position.x + (facingRight ? 30 : -30)
        let off = id == 0 ? x : x - (cachedMap?.rects[id]?.minX ?? 0)
        toy = Toy(windowID: id, offset: off, air: nil, pos: CGPoint(x: x, y: position.y), offeredAt: now)
        if state != .sick { oneShot = ("happy", now.addingTimeInterval(1.2)) }
    }

    /// A guest left her a present: the toy mouse, on the floor where he put it.
    func placeToy(at p: CGPoint, now: Date) {
        guard toy == nil else { return }
        toy = Toy(windowID: 0, offset: p.x, air: nil, pos: p, offeredAt: now)
    }

    /// You're dragging the toy.
    func holdToy(at p: CGPoint, now: Date) {
        guard toy != nil else { return }
        // tug of war: it's in her mouth and you're pulling
        if toy?.windowID == Self.mouthToy, mind.isOn("tug") {
            if quirks.tugUntil == nil { quirks.tugUntil = now.addingTimeInterval(2.5) }
            quirks.tugAt = p
            return
        }
        toy?.windowID = Self.heldToy
        toy?.air = nil
        toy?.pos = p
        toy?.offeredAt = now
    }

    /// You let go of the toy (pt/s): it flies, and she fetches it.
    func throwToy(velocity v: CGVector, now: Date) {
        guard toy?.windowID == Self.heldToy else { return }
        toy?.windowID = 0                       // out of your hand (where it lands is set on landing)
        toy?.air = CGVector(dx: max(-1600, min(1600, v.dx)), dy: max(-900, min(1400, v.dy)))
        let at = toy?.pos ?? position
        let away = cachedMap.map { throwsAway(at: at, velocity: v, screen: $0.screen) } ?? false
        toy?.tossedAway = away
        toy?.batted = false
        toy?.removeAt = nil
        toy?.offeredAt = now
        if state != .sick { life.fetch = Fetch(phase: .chase); hunt = nil }
    }

    /// Breakfast: the first time you're around in the morning and she hasn't eaten, she comes and begs.
    func breakfast(at p: CGPoint, now: Date) {
        guard state != .sick else { return }
        if state == .napping { wake(now: now) }
        callTarget = (p, now.addingTimeInterval(30), true); callStartsAt = nil
        life.begAfterCall = true
    }

    /// She was fed: stop begging.
    func fedNow() { life.begUntil = nil; life.begAfterCall = false }

    /// Things she's met recently, newest first (dreams pick from these).
    var recentThings: [String] { life.recent }
}

extension PetBrain {
    // MARK: - every frame

    /// How lively she is: the world (night and bad weather are for sleeping), her age, and her nature.
    func activity() -> Double {
        var a = 1.0
        if life.night == true { a *= 0.65 }
        switch life.weather {
        case .rain?: a *= 0.7
        case .storm?: a *= 0.6
        case .snow?: a *= 0.75
        case .heat?: a *= 0.7
        default: break
        }
        switch mind.stage { case .kitten: a *= 1.4; case .senior: a *= 0.7; case .adult: break }
        return a * (0.6 + 0.8 * mind.trait("playfulness"))
    }

    /// Zoomies are a night thing, and a young cat's thing.
    func zoomRate() -> Double {
        var r = (life.night == true ? 2.2 : 1.0) * (0.5 + mind.trait("playfulness"))
        switch mind.stage { case .kitten: r *= 1.5; case .senior: r *= 0.5; case .adult: break }
        return r
    }

    func remember(_ thing: String) {
        if life.recent.first == thing { return }
        life.recent.removeAll { $0 == thing }
        life.recent.insert(thing, at: 0)
        if life.recent.count > 6 { life.recent.removeLast() }
    }

    /// Runs every update, whatever she's doing: dreams, falling props, and what she's been up to.
    func lifeTick(world: WorldSnapshot, map: SurfaceMap, now: Date, dt: CGFloat) {
        // dreams while she naps
        if state == .napping {
            if life.nextDreamAt == nil { life.nextDreamAt = now.addingTimeInterval(random(5...10)) }
            if let d = life.dreamUntil, now >= d { life.dreamUntil = nil }
            if let n = life.nextDreamAt, now >= n {
                life.nextDreamAt = now.addingTimeInterval(random(9...18))
                life.dreamUntil = now.addingTimeInterval(3)
                let pool = life.recent.isEmpty ? ["mouse"] : life.recent
                let pick = pool[min(pool.count - 1, Int(random(0...Double(pool.count) - 0.001)))]
                events.append(.dream(pick))
            }
        } else {
            life.nextDreamAt = nil; life.dreamUntil = nil; life.sunbathing = false
        }
        // the prop she's pushing / knocked off
        if var k = life.knick {
            if let r = k.removeAt, now >= r { life.knick = nil }
            else if now.timeIntervalSince(k.spawnedAt) > 300 && !k.knocked { life.knick = nil }
            else if var v = k.air {
                v.dy -= tuning.gravity * dt
                let ny = k.pos.y + v.dy * dt, nx = k.pos.x + v.dx * dt
                if v.dy <= 0, let s = map.landing(x: nx, from: k.pos.y, to: ny) {
                    k.pos = CGPoint(x: nx, y: s.y); k.air = nil
                    k.windowID = s.windowID; k.offset = s.isFloor ? nx : nx - (map.rects[s.windowID]?.minX ?? 0)
                    k.removeAt = now.addingTimeInterval(5)
                } else if ny < map.screen.minY - 120 || nx < map.screen.minX - 80 || nx > map.screen.maxX + 80 {
                    life.knick = nil; return
                } else {
                    k.pos = CGPoint(x: nx, y: ny); k.air = v
                }
                life.knick = k
            } else if k.windowID != 0 {
                if let r = map.rects[k.windowID], let top = map.perchY(k.windowID) {
                    k.pos = CGPoint(x: r.minX + k.offset, y: top)
                } else {
                    k.air = CGVector(dx: 0, dy: 0)
                }
                life.knick = k
            }
        }
        // what she's been up to (for dreams)
        if events.contains(.laserSpotted) { remember("laser") }
        if chasingMouse { remember("mouse") }
        if chasingBird { remember("bird") }
        if case .vacuum = place { remember("vacuum") }
        if case .cardboard = place { remember("box") }
        if life.fetch != nil { remember("toy") }
        if world.feather != nil { remember("feather") }
        if life.visitorEngaged { remember("visitor") }
        if life.ballPlayUntil.map({ now < $0 }) == true { remember("ball") }
        if life.scratchUntil != nil { remember("post") }
        ballTick(map: map, now: now, dt: dt)
        // just woke up: a good stretch and scratch is likely
        if life.wasNapping && state != .napping && world.post != nil && random(0...1) < 0.6 { life.scratchWanted = true }
        life.wasNapping = state == .napping
    }

    var lifeEngaged: Bool {
        if case .cardboard = place { return true }
        return life.zoomUntil != nil || life.fetch != nil || life.begUntil != nil || life.visitorEngaged
            || knickPushing || life.litter != nil || life.scratchUntil != nil || life.m.catnipUntil != nil
            || life.m.tv != nil || life.m.inBag || life.m.lead != nil || life.m.inspect != nil || life.ballPlayUntil.map { $0 > (life.lastNow ?? .distantPast) } == true
    }

    // MARK: - toys you're playing with (before prey)

    func playStep(id: Int, map: SurfaceMap, world: WorldSnapshot, now: Date, dt: CGFloat, speedK: CGFloat) -> Bool? {
        if let m = featherStep(id: id, map: map, world: world, now: now, dt: dt, speedK: speedK) { return m }
        if let m = fetchStep(id: id, map: map, world: world, now: now, dt: dt, speedK: speedK) { return m }
        return ballStep(id: id, map: map, world: world, now: now, dt: dt, speedK: speedK)
    }

    /// Feather wand: chase it, stand up and swat when it dangles over her, grab it if it's held still.
    func featherStep(id: Int, map: SurfaceMap, world: WorldSnapshot, now: Date, dt: CGFloat,
                     speedK: CGFloat) -> Bool? {
        guard let f = world.feather else { life.lastFeather = nil; life.featherStillSince = nil; return nil }
        hunt = nil; rubTarget = nil
        let speed = life.lastFeather.map { hypot(f.x - $0.x, f.y - $0.y) / max(dt, 0.001) } ?? 0
        life.lastFeather = f
        if speed > 60 { life.featherStillSince = nil } else if life.featherStillSince == nil { life.featherStillSince = now }
        let dx = f.x - position.x, dy = f.y - position.y
        if let cd = life.featherCooldown, now < cd {           // she's got it: hold on, look pleased
            life.anim = "crouch"; return false
        }
        guard let s = laserPerch(f, map: map) else { life.anim = "sit"; return false }
        if s.windowID != id || abs(dx) > 110 {
            if speed > 500 || abs(dx) > 420 { rushUntil = now.addingTimeInterval(0.3); rushing = true }
            let side: CGFloat = dx > 0 ? -1 : 1
            return goTo(s.windowID, x: f.x + side * 30, id: id, map: map, now: now, dt: dt, speedK: speedK,
                        speed: (rushing ? tuning.sprintSpeed * 0.8 : tuning.nav.runSpeed) * speedK) ?? false
        }
        if abs(dx) > 8 { facingRight = dx >= 0 }
        // held still within reach: grab it
        if let st = life.featherStillSince, now.timeIntervalSince(st) > 1.2, dy > -40, dy < 170, abs(dx) < 90 {
            life.featherStillSince = nil
            life.featherCooldown = now.addingTimeInterval(1.8)
            startJump(to: CGPoint(x: f.x, y: max(position.y, min(f.y - 24, position.y + 150))), cornerX: nil,
                      windowID: 0, allowNearMiss: false)
            events.append(.featherCaught)
            return true
        }
        if dy > 25 && dy < 200 { life.anim = "swat"; return false }      // up on her hind legs, batting
        if dy <= 25 { life.anim = "bat"; return false }                    // on the ground: bat it
        life.anim = "sit"                                                  // too high: watch it
        return false
    }

    /// Fetch: chase the thrown toy, carry it back to you, drop it, and wait for the next throw.
    func fetchStep(id: Int, map: SurfaceMap, world: WorldSnapshot, now: Date, dt: CGFloat, speedK: CGFloat) -> Bool? {
        guard var f = life.fetch else { return nil }
        guard let t = toy else { life.fetch = nil; return nil }
        hunt = nil; rubTarget = nil
        var done = false
        defer { life.fetch = done ? nil : f }
        switch f.phase {
        case .chase:
            if t.windowID == Self.heldToy { life.anim = "crouch"; facingRight = t.pos.x >= position.x; return false }
            rushUntil = now.addingTimeInterval(0.3); rushing = true
            let s = surfaceUnder(t.pos, map: map) ?? map.surfaces[0]
            if t.air == nil, s.windowID == id, abs(t.pos.x - position.x) < 16 {
                toy?.windowID = Self.mouthToy                      // got it
                f.phase = .carry
                return false
            }
            return goTo(s.windowID, x: t.pos.x, id: id, map: map, now: now, dt: dt, speedK: speedK,
                        speed: tuning.sprintSpeed * speedK) ?? false
        case .carry:
            toy?.pos = position
            if let tu = quirks.tugUntil {
                if now < tu {
                    // she's not letting go: braced, pulling back, inching toward your pointer
                    let c = quirks.tugAt ?? position
                    facingRight = c.x < position.x
                    life.anim = "tug"
                    if abs(c.x - position.x) > 40 { position.x += (c.x > position.x ? 1 : -1) * 12 * dt }
                    return false
                }
                quirks.tugUntil = nil
                if random(0...1) < 0.65 {                                   // you win
                    toy?.windowID = Self.heldToy; toy?.pos = quirks.tugAt ?? position
                    f.phase = .chase; events.append(.tugLost)
                    return false
                }
                events.append(.tugWon)                                       // she wins (and trots off with it)
            }
            life.runAnim = "carry"
            guard let c = world.cursor, let s = laserPerch(c, map: map) else { return false }
            let stop = c.x + (c.x >= position.x ? -26 : 26)
            if let m = goTo(s.windowID, x: stop, id: id, map: map, now: now, dt: dt, speedK: speedK,
                            speed: tuning.nav.runSpeed * 1.1 * speedK) { return m }
            // drop it at your feet
            let dir: CGFloat = c.x >= position.x ? 1 : -1
            let x = position.x + dir * 22
            toy?.windowID = id
            toy?.offset = id == 0 ? x : x - (map.rects[id]?.minX ?? 0)
            toy?.pos = CGPoint(x: x, y: position.y)
            toy?.offeredAt = now
            facingRight = dir > 0
            f.phase = .wait
            f.waitUntil = now.addingTimeInterval(25)
            events.append(.fetched)
            return false
        case .wait:
            if t.windowID == Self.heldToy { life.anim = "wiggle"; facingRight = t.pos.x >= position.x; return false }
            if let w = f.waitUntil, now >= w { done = true; return nil }      // you stopped playing
            if let c = world.cursor { facingRight = c.x >= position.x }
            life.anim = "sit"
            return false
        }
    }

    // MARK: - her own life (after everything else)

    func lifeStep(id: Int, map: SurfaceMap, world: WorldSnapshot, now: Date, dt: CGFloat, speedK: CGFloat) -> Bool? {
        // breakfast: sit in front of you and beg until fed
        if let b = life.begUntil {
            if now >= b { life.begUntil = nil } else {
                if let c = world.cursor { facingRight = c.x >= position.x }
                life.anim = "beg"
                return false
            }
        }
        if let m = mannersStep(id: id, map: map, world: world, now: now, dt: dt, speedK: speedK) { return m }
        if let m = pastimeStep(id: id, map: map, world: world, now: now, dt: dt, speedK: speedK) { return m }
        if let m = visitorStep(id: id, map: map, world: world, now: now, dt: dt, speedK: speedK) { return m }
        if let m = zoomStep(id: id, map: map, now: now, dt: dt, speedK: speedK) { return m }
        if let m = postStep(id: id, map: map, world: world, now: now, dt: dt, speedK: speedK) { return m }
        if let m = boxStep(id: id, map: map, world: world, now: now, dt: dt, speedK: speedK) { return m }
        if let m = napSpotStep(id: id, map: map, world: world, now: now, dt: dt, speedK: speedK) { return m }
        if let m = knickStep(id: id, map: map, world: world, now: now, dt: dt, speedK: speedK) { return m }
        mannersIdle(id: id, map: map, world: world, now: now)
        // the wall stare she learned from Sidney: fix on a spot, then let it have it
        if mind.knows("habit_Sidney"), mind.isOn("wallstare"), state == .resting, hunt == nil, oneShot == nil, random(0...1) < 0.0012 {
            oneShot = ("stare", now.addingTimeInterval(3.5)); oneShotQueue = [("bat", 0.6)]
        }
        // wishes: a bit bored, she thinks about her favourite toy
        if let fav = world.favouriteToy, life.engagement < 0.5, state == .resting || state == .roaming, hunt == nil {
            if life.nextWishAt == nil { life.nextWishAt = now.addingTimeInterval(random(600...1200)) }
            if let w = life.nextWishAt, now >= w {
                life.nextWishAt = now.addingTimeInterval(random(600...1200))
                events.append(.wish(fav))
            }
        }
        return nil
    }

    // MARK: zoomies

    func zoomStep(id: Int, map: SurfaceMap, now: Date, dt: CGFloat, speedK: CGFloat) -> Bool? {
        if life.zoomUntil == nil {
            guard life.zoomiesEnabled, !life.sad, life.engagement >= 0.25, state != .napping else { return nil }
            if life.nextZoomAt == nil { life.nextZoomAt = now.addingTimeInterval(random(1500...4000) / zoomRate()) }
            guard let n = life.nextZoomAt, now >= n else { return nil }
            life.nextZoomAt = nil
            startZoomies(now: now)
        }
        guard let until = life.zoomUntil else { return nil }
        if now >= until {
            life.zoomUntil = nil; life.zoomTarget = nil; plan = nil
            oneShot = ("groom", now.addingTimeInterval(3))           // as if nothing happened
            events.append(.zoomiesOver)
            return false
        }
        rushUntil = now.addingTimeInterval(0.3); rushing = true
        life.runAnim = "zoom"
        if life.zoomTarget == nil {
            // somewhere else to tear off to. Never where she already is: arriving at once and turning round
            // to "bounce", frame after frame, was the turning-on-the-spot bug (stuck.log, 2026-12-20)
            let cands = map.surfaces.filter { $0.width >= 90 }
            var pick: (Int, CGFloat)?
            for _ in 0..<8 {
                let s = cands.isEmpty ? map.surfaces[0] : cands[min(cands.count - 1, Int(random(0...Double(cands.count) - 0.001)))]
                var x = CGFloat(random(Double(s.x0 + 20)...Double(max(s.x0 + 21, s.x1 - 20))))
                if s.isFloor && random(0...1) < 0.5 { x = random(0...1) < 0.5 ? s.x0 + 34 : s.x1 - 34 }   // off the walls
                pick = (s.windowID, x)
                if s.windowID != id || abs(x - position.x) > 120 { break }
            }
            if let p = pick, p.0 == id, abs(p.1 - position.x) <= 120 {
                // (nowhere far enough: run to the other end of wherever she is)
                let s = currentSurface(id, map: map)
                pick = (id, position.x - s.x0 < s.x1 - position.x ? s.x1 - 40 : s.x0 + 40)
            }
            life.zoomTarget = pick
        }
        let t = life.zoomTarget!
        if let m = goTo(t.id, x: t.x, id: id, map: map, now: now, dt: dt, speedK: speedK,
                        speed: tuning.sprintSpeed * 1.05 * speedK) { return m }
        life.zoomTarget = nil
        facingRight.toggle()                                         // bounce
        return false
    }

    // MARK: knocking things off

    var knickPushing: Bool { (life.knick.map { !$0.knocked && $0.air == nil } ?? false) }

    func knickStep(id: Int, map: SurfaceMap, world: WorldSnapshot, now: Date, dt: CGFloat, speedK: CGFloat) -> Bool? {
        let onActive = world.active.map { $0.id == SurfaceMap.window(of: id) } ?? true
        if life.knick == nil {
            guard id != 0, life.knickEnabled || life.forcedKnick, onActive, state == .resting || state == .idleAction,
                  hunt == nil, let r = map.rects[id] else { return nil }
            if life.nextKnickAt == nil { life.nextKnickAt = now.addingTimeInterval(random(900...2400) / activity()) }
            guard let n = life.nextKnickAt, now >= n else { return nil }
            life.nextKnickAt = nil; life.forcedKnick = false
            let s = currentSurface(id, map: map)
            guard s.width >= 120 else { return nil }
            // it's near the end of the window nearer her; she goes over and pushes it the last bit
            let dir: CGFloat = position.x - s.x0 < s.x1 - position.x ? -1 : 1
            let inset = CGFloat(random(35...60))
            let x = dir < 0 ? s.x0 + inset : s.x1 - inset
            let kind = random(0...1) < 0.5 ? "pen" : "mug"
            life.knick = Knick(kind: kind, windowID: id, offset: x - r.minX, pos: CGPoint(x: x, y: s.y), air: nil,
                               pushDir: dir, spawnedAt: now)
            state = .idleAction
        }
        // Once she's started, switching windows doesn't pull her away (mice, birds and calls come first,
        // earlier in specialBehaviour; if she comes back to this window she picks up where she left off).
        guard var k = life.knick, !k.knocked, k.air == nil, k.windowID == id else { return nil }
        guard let r = map.rects[id] else { return nil }
        defer { life.knick = k }
        state = .idleAction
        let stand = k.pos.x - k.pushDir * 22
        if abs(stand - position.x) > 3 && k.nextPauseAt == nil {
            step(toward: stand, speed: tuning.walkSpeed * speedK, dt: dt, surface: id, map: map)
            return true
        }
        facingRight = k.pushDir > 0
        if k.nextPauseAt == nil { k.nextPauseAt = now.addingTimeInterval(random(1.0...2.0)) }
        life.anim = "pushpaw"
        // every so often: stop and look at you. Then carry on.
        if let p = k.pauseUntil {
            if now < p { return false }
            k.pauseUntil = nil
            k.nextPauseAt = now.addingTimeInterval(random(1.0...2.2))
        } else if let n = k.nextPauseAt, now >= n {
            k.pauseUntil = now.addingTimeInterval(random(0.6...1.2))
            return false
        }
        k.pos.x += k.pushDir * 20 * dt
        k.offset = k.pos.x - r.minX
        position.x = k.pos.x - k.pushDir * 22
        place = .surface(windowID: id, offset: position.x - r.minX)
        if k.pos.x < r.minX + 2 || k.pos.x > r.maxX - 2 {
            // over it goes: start the fall just clear of the edge, so it can't land back on this top
            k.pos.x = k.pushDir < 0 ? r.minX - 14 : r.maxX + 14
            k.air = CGVector(dx: k.pushDir * 70, dy: 60)
            k.knocked = true
            events.append(.knockedOff)
            oneShot = ("stare", now.addingTimeInterval(1.8))        // and look you dead in the eye
        }
        return false
    }

    // MARK: naps somewhere nice

    /// Called when she decides to nap: maybe somewhere better than here.
    func chooseNapSpot() -> NapSpot? {
        // her own bed (especially when it's snowing), or the hammock
        if let x = home.props["bed"], mind.isOn("home_bed"), random(0...1) < (life.weather == .snow ? 0.9 : 0.5) { return .bed(x) }
        if home.hammock != nil, mind.isOn("home_hammock"), random(0...1) < 0.35 { return .hammock }
        if life.sunbeam != nil && random(0...1) < 0.7 { return .sun }
        if let w = life.favouriteWindowID, random(0...1) < 0.4 { return .window(w) }
        return nil
    }

    func napSpotStep(id: Int, map: SurfaceMap, world: WorldSnapshot, now: Date, dt: CGFloat, speedK: CGFloat) -> Bool? {
        guard let spot = life.napSpot else { return nil }
        func napHere(sun: Bool) -> Bool {
            life.napSpot = nil
            state = .napping
            napUntil = now.addingTimeInterval(random(tuning.napDuration))
            life.sunbathing = sun
            return false
        }
        switch spot {
        case .sun:
            guard let b = life.sunbeam, world.visitor?.inSunbeam != true else { return napHere(sun: false) }
            let mid = (b.lowerBound + b.upperBound) / 2
            if let m = goTo(0, x: mid, id: id, map: map, now: now, dt: dt, speedK: speedK,
                            speed: tuning.trotSpeed * speedK) { return m }
            return napHere(sun: true)
        case .window(let w):
            guard map.rects[w] != nil, id != w else { return napHere(sun: false) }
            if let m = goTo(w, x: nil, id: id, map: map, now: now, dt: dt, speedK: speedK) { return m }
            return napHere(sun: false)
        case .bed(let x):
            if let m = goTo(0, x: x, id: id, map: map, now: now, dt: dt, speedK: speedK) { return m }
            let r = napHere(sun: false)
            position.y = map.screen.minY + 8                                 // (in it, not on the floor beside it)
            return r
        case .hammock:
            // up from whatever's below it, and in
            guard let h = home.hammock, map.rects[h.window] != nil else { life.napSpot = nil; return nil }
            let below = map.landing(x: h.seat.x, from: h.seat.y - 10, to: map.screen.minY) ?? map.surfaces[0]
            guard h.seat.y - below.y <= tuning.nav.maxJumpUp + 40 else { life.napSpot = nil; return nil }
            if let m = goTo(below.windowID, x: h.seat.x, id: id, map: map, now: now, dt: dt, speedK: speedK) { return m }
            life.napSpot = nil
            startJump(to: h.seat, cornerX: nil, windowID: Self.hammockID, allowNearMiss: false)
            return true
        }
    }

    // MARK: where a toy is standing

    /// The surface a toy stands on (a window top or ledge, or the floor) and its height.
    func propSurface(_ key: String, _ world: WorldSnapshot, _ map: SurfaceMap) -> (id: Int, y: CGFloat) {
        if let sid = world.surfaceOf[key], sid != 0, let s = map.surfaces.first(where: { $0.windowID == sid }) { return (sid, s.y) }
        return (0, map.screen.minY)
    }
    /// Standing on surface `sid` at screen x.
    func surfacePlace(_ sid: Int, x: CGFloat, map: SurfaceMap) -> Place {
        .surface(windowID: sid, offset: sid == 0 ? x : x - (map.rects[sid]?.minX ?? 0))
    }

    // MARK: the cardboard box

    func boxStep(id: Int, map: SurfaceMap, world: WorldSnapshot, now: Date, dt: CGFloat, speedK: CGFloat) -> Bool? {
        guard let bx = world.box else { life.boxSeen = false; life.nextBoxVisitAt = nil; return nil }
        if world.visitor?.inBox == true { return nil }                     // a guest has it: she leaves it to them
        if !life.boxSeen { life.boxSeen = true; life.nextBoxVisitAt = now }       // a box! go and look
        guard let n = life.nextBoxVisitAt, now >= n, state != .napping else { return nil }
        let bs = propSurface("box", world, map)
        if let m = goTo(bs.id, x: bx, id: id, map: map, now: now, dt: dt, speedK: speedK) { return m }
        life.nextBoxVisitAt = now.addingTimeInterval(random(150...400))
        startJump(to: CGPoint(x: bx, y: bs.y), cornerX: nil, windowID: Self.boxID, allowNearMiss: false)
        return true
    }

    /// In the box: peek out, ambush anything that comes past, then hop out.
    func cardboardTick(until: Date, world: WorldSnapshot, map: SurfaceMap, now: Date) {
        let bs = propSurface("box", world, map)
        guard let bx = world.box else { place = surfacePlace(bs.id, x: position.x, map: map); return }
        // sitting up inside it: ears and eyes (~42 pt of her) over the front rim
        position = CGPoint(x: bx, y: bs.y + max(0, world.boxRim - 42))
        let floorMouse = world.mice.first { $0.visible && $0.windowID == 0 && abs($0.position.x - bx) < 300 }
        if let m = floorMouse {
            facingRight = m.position.x > bx
            startJump(to: m.position, cornerX: nil, windowID: 0, allowNearMiss: false)
            return
        }
        if let v = world.vacuum, abs(v.x - bx) < 260, (v.x < bx) == v.facingRight, !v.turning {
            facingRight = v.x > bx
            startJump(to: CGPoint(x: v.x + (v.facingRight ? 1 : -1) * v.speed * 0.5, y: v.seatY), cornerX: nil,
                      windowID: Self.vacuumID, allowNearMiss: false)
            return
        }
        if now >= until {
            let dir: CGFloat = bx < map.screen.midX ? 1 : -1
            let s = map.surfaces.first { $0.windowID == bs.id } ?? map.surfaces[0]
            let ox = min(max(bx + dir * 80, s.x0 + 20), s.x1 - 20)
            startJump(to: CGPoint(x: ox, y: bs.y), cornerX: nil, windowID: bs.id, allowNearMiss: false)
            return
        }
        // peek about now and then
        let phase = Int(now.timeIntervalSinceReferenceDate / 2.5) % 4
        if phase == 3 { facingRight.toggle(); life.anim = "lookaround" }
    }

    // MARK: the visitor cat

    func visitorStep(id: Int, map: SurfaceMap, world: WorldSnapshot, now: Date, dt: CGFloat, speedK: CGFloat) -> Bool? {
        life.visitorEngaged = false
        guard let v = world.visitor, !v.leaving, v.x > map.screen.minX - 10, v.x < map.screen.maxX + 10 else {
            life.visitorGreetedAt = nil
            if world.visitor == nil { life.encounter = nil }
            return nil
        }
        let f = world.friendship
        let dx = v.x - position.x
        // the bag game: a friend is hiding in the bag. Creep up, wiggle, pounce.
        if v.inBag, let bag = world.bag, id == 0 {
            life.visitorEngaged = true
            hunt = nil
            let stand = bag + (position.x <= bag ? -70 : 70)
            if abs(stand - position.x) > 4 {
                life.runAnim = "stalk"
                return goTo(0, x: stand, id: id, map: map, now: now, dt: dt, speedK: speedK, speed: tuning.stalkSpeed * speedK) ?? false
            }
            facingRight = bag >= position.x
            if life.m.bagPounceAt == nil { life.m.bagPounceAt = now.addingTimeInterval(1.6) }
            if now < life.m.bagPounceAt! { life.anim = now < life.m.bagPounceAt!.addingTimeInterval(-0.7) ? "crouch" : "wiggle"; return false }
            life.m.bagPounceAt = nil
            startJump(to: CGPoint(x: bag, y: map.screen.minY), cornerX: nil, windowID: 0, allowNearMiss: false)
            return true
        }
        // a guest lying in the sunbeam with her, or in the box: nothing to do about it
        if v.inSunbeam || v.inBox { return nil }
        func approach(_ keep: CGFloat, speed: CGFloat) -> Bool? {
            goTo(0, x: v.x - (dx >= 0 ? 1 : -1) * keep, id: id, map: map, now: now, dt: dt, speedK: speedK,
                 speed: speed * speedK)
        }
        switch v.demeanour {
        case .aloof:
            return nil                                              // it isn't here for her
        case .bully:
            // he's coming for her: get up high and glare down
            life.visitorEngaged = true
            hunt = nil; rubTarget = nil
            if id == 0 {
                rushUntil = now.addingTimeInterval(0.3); rushing = true
                if let high = map.surfaces.filter({ !$0.isFloor }).max(by: { $0.y < $1.y }) {
                    return goTo(high.windowID, x: nil, id: id, map: map, now: now, dt: dt, speedK: speedK) ?? false
                }
                // nowhere to climb: keep running from him
                let away = position.x + (dx >= 0 ? -1 : 1) * 300
                return goTo(0, x: away, id: id, map: map, now: now, dt: dt, speedK: speedK,
                            speed: tuning.sprintSpeed * 0.8 * speedK) ?? false
            }
            facingRight = dx >= 0; life.anim = "glare"
            return false
        case .hostile:
            // she holds her ground and hisses: kici keeps her distance
            guard id == 0, abs(dx) < 200 else { return nil }
            life.visitorEngaged = true
            hunt = nil
            life.runAnim = "dragtail"
            return goTo(0, x: position.x + (dx >= 0 ? -1 : 1) * 160, id: id, map: map, now: now, dt: dt, speedK: speedK,
                        speed: tuning.walkSpeed * speedK) ?? false
        case .staring:
            // the sultan's stare. A bold cat stares back; anyone else gives up her spot.
            life.visitorEngaged = true
            hunt = nil
            if mind.trait("boldness") >= 0.7 { facingRight = dx >= 0; life.anim = "stare"; return false }
            life.runAnim = "dragtail"
            if id == 0 {
                return goTo(0, x: position.x + (dx >= 0 ? -1 : 1) * 260, id: id, map: map, now: now, dt: dt,
                            speedK: speedK, speed: tuning.walkSpeed * 1.2 * speedK) ?? false
            }
            facingRight = dx >= 0; life.anim = "lookaway"         // up on her window: pretends not to notice
            return false
        case .bluster:
            // all noise: she watches from where she is, unimpressed
            guard id == 0, abs(dx) < 320 else { return nil }
            life.visitorEngaged = true
            facingRight = dx >= 0; life.anim = "sit"
            return false
        case .neutral:
            break
        }
        // a stranger she has already had it out with this visit: she leaves it alone
        if f < 0.3, let e = life.encounter, e.id == v.id, e.done { return nil }
        life.visitorEngaged = true
        hunt = nil; rubTarget = nil
        if id != 0 {
            // a stranger: glare down at it from up here. Anyone she knows: get down there.
            if f < 0.3 { facingRight = dx >= 0; life.anim = "glare"; return false }
            return goTo(0, x: v.x - (dx >= 0 ? 1 : -1) * 90, id: id, map: map, now: now, dt: dt, speedK: speedK) ?? false
        }
        // while it's still walking in she just watches from a distance; once it settles she goes over
        let keep: CGFloat = !v.settled ? max(160, f >= 0.7 ? 44 : f >= 0.3 ? 100 : 230)
            : f >= 0.7 ? 44 : f >= 0.3 ? 100 : 230
        if !v.settled && abs(dx) <= keep + 120 && f >= 0.3 {
            facingRight = dx >= 0; life.anim = "sit"; life.visitorGreetedAt = nil
            return false
        }
        if abs(dx) > keep + 12 {
            if let m = approach(keep, speed: f < 0.3 ? tuning.stalkSpeed * 1.6 : tuning.trotSpeed) { return m }
        }
        facingRight = dx >= 0
        if f < 0.3 && !v.settled { life.anim = "sit"; return false }      // watching it come in
        if f < 0.3 {
            // a stranger. Most quarrels fizzle out: a stare, a pointed look away, a wash, and each goes
            // its own way. Now and then it's the puffed-up hiss.
            var e = life.encounter?.id == v.id ? life.encounter! : Encounter(id: v.id, startedAt: now,
                defuses: mind.isOn("defuse") && random(0...1) < 0.75 + 0.3 * mind.trait("sociability"))
            defer { life.encounter = e }
            if !e.defuses { life.anim = "hiss"; return false }
            let t = now.timeIntervalSince(e.startedAt)
            if t < 1.3 { life.anim = "sit" }
            else if t < 3.9 { life.anim = "lookaway" }
            else if t < 6.0 { life.anim = "groom" }
            else { e.done = true; return nil }
            return false
        }
        if f < 0.7 {
            life.anim = Int(now.timeIntervalSinceReferenceDate / 2) % 3 == 0 ? "slowblink" : "sit"
            return false
        }
        if life.visitorGreetedAt == nil { life.visitorGreetedAt = now }
        life.anim = now.timeIntervalSince(life.visitorGreetedAt!) < 2.2 ? "headbump" : "groom"
        return false
    }
}

// MARK: - the ball and the scratching post (rev 8)

public extension PetBrain {
    /// The menu's "ball" button: a ball at her feet, and she starts playing.
    func giveBall(now: Date, kind: String = "ball") {
        defer { life.ball?.kind = kind; life.ball?.born = now; if kind == "ice" { life.ball?.meltAt = now.addingTimeInterval(150) } }
        let x = position.x + (facingRight ? 34 : -34)
        if case .surface(let id, _) = place {
            life.ball = Ball(pos: CGPoint(x: x, y: position.y), vel: .zero, surface: id,
                             offset: id == 0 ? x : x - (cachedMap?.rects[id]?.minX ?? 0))
        } else {
            // she's mid-climb or mid-jump: it drops in from just above her and lands where it lands
            life.ball = Ball(pos: CGPoint(x: x, y: position.y + 40), vel: .zero, surface: nil)
        }
        life.ballPlayUntil = now.addingTimeInterval(random(60...120))
        life.ballLost = nil
    }

    func holdBall(at p: CGPoint) {
        guard life.ball != nil else { return }
        life.ball?.held = true; life.ball?.pos = p; life.ball?.vel = .zero; life.ball?.surface = nil
    }

    func throwBall(velocity v: CGVector, now: Date) {
        guard life.ball?.held == true else { return }
        life.ball?.held = false
        life.ball?.vel = CGVector(dx: max(-1800, min(1800, v.dx)), dy: max(-1000, min(1400, v.dy)))
        life.ball?.thrownByYou = true
        let at = life.ball?.pos ?? position
        let away = cachedMap.map { throwsAway(at: at, velocity: v, screen: $0.screen) } ?? false
        life.ball?.tossedAway = away
        life.ball?.touchedAt = now
        life.ballPlayUntil = now.addingTimeInterval(random(60...120))
    }

    /// You clicked the scratching post: she comes over for a scratch.
    func scratchPost(now: Date) { life.scratchWanted = true }
}

extension PetBrain {
    /// Ball physics: it rolls (with friction), drops off window ends, bounces a little, and is lost for
    /// good if it leaves the screen.
    func ballTick(map: SurfaceMap, now: Date, dt: CGFloat) {
        life.lastNow = now
        guard var b = life.ball, !b.held else { return }
        let r = Ball.radius
        if let sid = b.surface {
            // rolling: friction slows it; the surface carries it (windows move)
            let f: CGFloat = b.friction * dt         // rolling friction (pt/s²)
            b.vel.dx = abs(b.vel.dx) <= f ? 0 : b.vel.dx - (b.vel.dx > 0 ? f : -f)
            if sid == 0 {
                b.pos.x += b.vel.dx * dt; b.pos.y = map.screen.minY; b.offset = b.pos.x
            } else if let rect = map.rects[sid], let top = map.perchY(sid) {
                b.offset += b.vel.dx * dt
                b.pos = CGPoint(x: rect.minX + b.offset, y: top)
                if b.pos.x < rect.minX - 2 || b.pos.x > rect.maxX + 2 { b.surface = nil }          // off the end
            } else {
                b.surface = nil                                                                  // window gone
            }
            b.angle -= b.vel.dx * dt / r
        } else {
            b.vel.dy -= tuning.gravity * dt
            let ny = b.pos.y + b.vel.dy * dt, nx = b.pos.x + b.vel.dx * dt
            b.angle -= b.vel.dx * dt / r
            if b.vel.dy <= 0, let s = map.landing(x: nx, from: b.pos.y, to: ny) {
                b.pos = CGPoint(x: nx, y: s.y)
                b.vel.dx *= 0.85
                if b.vel.dy < -160 { b.vel.dy = -b.vel.dy * b.bounce }                          // boing
                else { b.vel.dy = 0; b.surface = s.windowID
                       b.offset = s.isFloor ? nx : nx - (map.rects[s.windowID]?.minX ?? 0) }
            } else {
                b.pos = CGPoint(x: nx, y: ny)
            }
        }
        if let m = b.meltAt, now >= m {                                                          // the ice is gone
            life.ball = nil; life.ballPlayUntil = nil; events.append(.ballMelted); return
        }
        if b.thrownByYou && !b.tossedAway {
            // you threw it, but not off the screen: the edges are walls, and it lands
            if b.pos.x < map.screen.minX + r { b.pos.x = map.screen.minX + r; b.vel.dx = abs(b.vel.dx) * 0.5 }
            if b.pos.x > map.screen.maxX - r { b.pos.x = map.screen.maxX - r; b.vel.dx = -abs(b.vel.dx) * 0.5 }
            if b.surface == 0 { b.offset = b.pos.x }
        }
        if b.kind == "yarn" {
            // it unravels as it goes; all unravelled (or left alone a while), it's done
            b.unravelled += abs(b.vel.dx * dt) + abs(b.vel.dy * dt) * 0.5
            if b.unravelled >= Ball.yarnLength || (!b.held && now.timeIntervalSince(b.touchedAt) > 180) {
                life.ball = nil; life.ballPlayUntil = nil; events.append(.yarnDone); return
            }
            // and it doesn't escape: the screen edges are walls
            if !b.thrownByYou {
                if b.pos.x < map.screen.minX + r { b.pos.x = map.screen.minX + r; b.vel.dx = abs(b.vel.dx) * 0.6 }
                if b.pos.x > map.screen.maxX - r { b.pos.x = map.screen.maxX - r; b.vel.dx = -abs(b.vel.dx) * 0.6 }
                if b.surface == 0 { b.offset = b.pos.x }
            }
        }
        if b.pos.x < map.screen.minX - r - 2 || b.pos.x > map.screen.maxX + r + 2 || b.pos.y < map.screen.minY - 200 {
            if b.tossedAway {                                                                    // you threw it off: put away
                life.ball = nil; life.ballPlayUntil = nil; events.append(.ballPutAway); return
            }
            // gone: off the edge of the screen
            life.ball = nil
            life.ballPlayUntil = nil
            life.ballLost = (now.addingTimeInterval(4), b.pos.x < map.screen.midX ? map.screen.minX + 30 : map.screen.maxX - 30)
            events.append(.ballLost)
            return
        }
        life.ball = b
    }

    /// Playing with the ball: run up, bat it, chase it, bat it again. A minute or two, then she's done
    /// (until she's bored again and it's still lying about).
    func ballStep(id: Int, map: SurfaceMap, world: WorldSnapshot, now: Date, dt: CGFloat, speedK: CGFloat) -> Bool? {
        if let lost = life.ballLost {
            // it went off the screen: run to where it went and look for it
            guard now < lost.until else { life.ballLost = nil; return nil }
            hunt = nil
            if id == 0, abs(lost.x - position.x) > 20 {
                return goTo(0, x: lost.x, id: id, map: map, now: now, dt: dt, speedK: speedK,
                            speed: tuning.nav.runSpeed * speedK) ?? false
            }
            facingRight = lost.x > map.screen.midX
            life.anim = "lookaround"
            return false
        }
        guard let b = life.ball else { return nil }
        if b.held { hunt = nil; life.anim = "crouch"; facingRight = b.pos.x >= position.x; return false }
        if life.ballPlayUntil.map({ now >= $0 }) ?? true {
            life.ballPlayUntil = nil
            // bored, and it's lying about: go and play again, now and then
            guard state == .resting || state == .roaming, hunt == nil, life.engagement < 0.8 else { return nil }
            if life.nextBallInterestAt == nil { life.nextBallInterestAt = now.addingTimeInterval(random(180...480) / activity()) }
            guard let n = life.nextBallInterestAt, now >= n else { return nil }
            life.nextBallInterestAt = nil
            life.ballPlayUntil = now.addingTimeInterval(random(40...90))
        }
        hunt = nil; rubTarget = nil
        let s = b.surface.flatMap { sid in map.surfaces.first { $0.windowID == sid } } ?? surfaceUnder(b.pos, map: map)
            ?? map.surfaces[0]
        let dx = b.pos.x - position.x
        if b.surface == id, abs(dx) < 26, abs(b.vel.dx) < 160, now >= (life.batCooldown ?? .distantPast) {
            // whack: mostly onward, sometimes back past her, now and then a big swat
            let away: CGFloat = dx == 0 ? (facingRight ? 1 : -1) : (dx > 0 ? 1 : -1)
            var dir = random(0...1) < 0.25 ? -away : away
            // practice: the better she gets, the more she keeps it in play (toward the middle, less wild)
            let skill = CGFloat(mind.progress?["ballSkill"] ?? 0)
            if random(0...1) < Double(skill) * 0.8 { dir = b.pos.x < map.screen.midX ? 1 : -1 }
            var speed = CGFloat(random(0...1) < 0.15 * Double(1 - skill) ? random(650...850) : random(200...520)) * (1 - 0.35 * skill)
            var up: CGFloat = random(0...1) < 0.3 ? CGFloat(random(140...320)) : 0
            if b.kind == "yarn" { speed *= 0.55; up = CGFloat(random(560...820)) }          // yarn: up it goes
            life.ball?.vel = CGVector(dx: dir * speed, dy: up)
            life.ball?.touchedAt = now
            life.ball?.thrownByYou = false
            setProgress("ballSkill", min(1, Double(skill) + 0.008))
            if (life.ball?.vel.dy ?? 0) > 0 { life.ball?.surface = nil }
            facingRight = dir > 0
            life.batCooldown = now.addingTimeInterval(0.6)
            oneShot = ("bat", now.addingTimeInterval(0.35))
            events.append(.ballBatted)
            return false
        }
        if abs(dx) > 280 || abs(b.vel.dx) > 400 { rushUntil = now.addingTimeInterval(0.3); rushing = true }
        let side: CGFloat = dx >= 0 ? -1 : 1
        return goTo(s.windowID, x: b.pos.x + side * 12, id: id, map: map, now: now, dt: dt, speedK: speedK,
                    speed: (rushing ? tuning.sprintSpeed * 0.85 : tuning.nav.runSpeed * 1.1) * speedK) ?? false
    }

    /// The scratching post: after a nap, now and then, or when you click it. Up on her hind legs,
    /// claws in, a few long rakes.
    func postStep(id: Int, map: SurfaceMap, world: WorldSnapshot, now: Date, dt: CGFloat, speedK: CGFloat) -> Bool? {
        guard let px = world.post else { life.scratchWanted = false; life.scratchUntil = nil; return nil }
        if let u = life.scratchUntil {
            if now >= u {
                life.scratchUntil = nil
                events.append(.scratched)
                oneShot = ("stretch", now.addingTimeInterval(2.0))
                return false
            }
            facingRight = px >= position.x
            life.anim = "scratchpost"
            return false
        }
        if !life.scratchWanted {
            guard state == .resting || state == .roaming, hunt == nil else { return nil }
            if life.nextScratchAt == nil { life.nextScratchAt = now.addingTimeInterval(random(900...2400) / activity()) }
            guard let n = life.nextScratchAt, now >= n else { return nil }
            life.nextScratchAt = nil
            life.scratchWanted = true
        }
        hunt = nil; rubTarget = nil
        // stand just in front of it, on whichever side she's coming from
        let side: CGFloat = position.x <= px ? -1 : 1
        let spot = px + side * PetBrain.postGap
        if let m = goTo(propSurface("post", world, map).id, x: spot, id: id, map: map, now: now, dt: dt, speedK: speedK) { return m }
        life.scratchWanted = false
        life.scratchUntil = now.addingTimeInterval(random(4...7))
        facingRight = px >= position.x
        life.anim = "scratchpost"
        return false
    }

    /// Her anchor to the post's centre while scratching (art/kici_render.py a_scratchpost).
    static var postGap: CGFloat = 29
}

// MARK: - pomodoro: off the side of the screen and back (rev 9)

public extension PetBrain {
    /// Break time: she runs off the nearer side of the screen (the app then shows her big head).
    func leaveScreen(now: Date) {
        let mid = cachedMap?.screen.midX ?? position.x
        life.away = Away(side: position.x < mid ? -1 : 1)
        if state == .napping { wake(now: now) }
        oneShot = nil; oneShotQueue = []; hunt = nil; rubTarget = nil; hide = nil; boxTarget = nil
        callTarget = nil; life.fetch = nil; life.zoomUntil = nil; life.scratchUntil = nil
        switch place {
        case .vacuum, .cardboard, .boxed: place = .air(vx: 0, vy: 0)
        default: break
        }
    }

    /// She trots back in from the side she left by.
    func comeBack(now: Date) {
        guard life.away != nil else { return }
        life.away?.returning = true
    }

    /// Off the screen right now.
    var isAway: Bool { life.away?.gone == true && life.away?.returning == false }
    var isLeavingOrAway: Bool { life.away != nil }
}

extension PetBrain {
    func awayStep(id: Int, map: SurfaceMap, now: Date, dt: CGFloat, speedK: CGFloat) -> Bool? {
        guard var a = life.away else { return nil }
        hunt = nil; rubTarget = nil
        let s = map.screen
        let offX = a.side < 0 ? s.minX - 90 : s.maxX + 90
        if a.returning {
            if a.gone {                                     // step back onto the floor, just off screen
                a.gone = false
                position = CGPoint(x: offX, y: s.minY); place = .surface(windowID: 0, offset: offX)
                life.away = a
            }
            let inX = a.side < 0 ? s.minX + 140 : s.maxX - 140
            if id == 0, abs(inX - position.x) > 3 {
                step(toward: inX, speed: tuning.nav.runSpeed * 1.2 * speedK, dt: dt, surface: 0, map: map)
                return true
            }
            life.away = nil
            facingRight = a.side < 0
            oneShot = ("greet", now.addingTimeInterval(1.5))
            return false
        }
        if a.gone {
            position = CGPoint(x: offX, y: s.minY); place = .surface(windowID: 0, offset: offX)
            return false
        }
        rushUntil = now.addingTimeInterval(0.3); rushing = true
        if id != 0 {
            return goTo(0, x: a.side < 0 ? s.minX + 20 : s.maxX - 20, id: id, map: map, now: now, dt: dt,
                        speedK: speedK, speed: tuning.sprintSpeed * 0.8 * speedK) ?? false
        }
        step(toward: offX, speed: tuning.sprintSpeed * 0.8 * speedK, dt: dt, surface: 0, map: map)
        if position.x <= s.minX - 80 || position.x >= s.maxX + 80 { a.gone = true }
        life.away = a
        return true
    }
}
