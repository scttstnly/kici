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

enum NapSpot: Equatable { case sun, window(Int) }

/// All of rev 7's state, kept in one place on the brain.
struct Life {
    var zoomiesEnabled = true
    var knickEnabled = true
    // from the world / metrics, for code that doesn't get them passed in
    var hour: Double?
    var sunbeam: ClosedRange<CGFloat>?
    var favouriteWindowID: Int?
    var engagement = 0.5
    var sad = false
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
        guard toy == nil, case .surface(let id, _) = place else { return }
        let x = position.x + (facingRight ? 30 : -30)
        let off = id == 0 ? x : x - (cachedMap?.rects[id]?.minX ?? 0)
        toy = Toy(windowID: id, offset: off, air: nil, pos: CGPoint(x: x, y: position.y), offeredAt: now)
        if state != .sick { oneShot = ("happy", now.addingTimeInterval(1.2)) }
    }

    /// You're dragging the toy.
    func holdToy(at p: CGPoint, now: Date) {
        guard toy != nil else { return }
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
        toy?.batted = false
        toy?.removeAt = nil
        toy?.offeredAt = now
        if state != .sick { life.fetch = Fetch(phase: .chase); hunt = nil }
    }

    /// Breakfast: the first time you're around in the morning and she hasn't eaten, she comes and begs.
    func breakfast(at p: CGPoint, now: Date) {
        guard state != .sick else { return }
        if state == .napping { wake(now: now) }
        callTarget = (p, now.addingTimeInterval(30), true)
        life.begAfterCall = true
    }

    /// She was fed: stop begging.
    func fedNow() { life.begUntil = nil; life.begAfterCall = false }

    /// Things she's met recently, newest first (dreams pick from these).
    var recentThings: [String] { life.recent }
}

extension PetBrain {
    // MARK: - every frame

    /// Daily rhythm: dawn and dusk are lively, late night and early afternoon sleepy.
    func activity() -> Double {
        guard let h = life.hour else { return 1 }
        switch h {
        case 5..<8, 17..<21: return 1.6
        case 12..<15: return 0.7
        case 23..<24, 0..<5: return 0.5
        default: return 1
        }
    }

    /// Zoomies are an evening thing.
    func zoomRate() -> Double {
        guard let h = life.hour else { return 1 }
        switch h {
        case 18..<23: return 2.5
        case 5..<8: return 1.6
        case 0..<5: return 0.5
        default: return 1
        }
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
    }

    var lifeEngaged: Bool {
        if case .cardboard = place { return true }
        return life.zoomUntil != nil || life.fetch != nil || life.begUntil != nil || life.visitorEngaged
            || knickPushing
    }

    // MARK: - toys you're playing with (before prey)

    func playStep(id: Int, map: SurfaceMap, world: WorldSnapshot, now: Date, dt: CGFloat, speedK: CGFloat) -> Bool? {
        if let m = featherStep(id: id, map: map, world: world, now: now, dt: dt, speedK: speedK) { return m }
        return fetchStep(id: id, map: map, world: world, now: now, dt: dt, speedK: speedK)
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
        if let m = visitorStep(id: id, map: map, world: world, now: now, dt: dt, speedK: speedK) { return m }
        if let m = zoomStep(id: id, map: map, now: now, dt: dt, speedK: speedK) { return m }
        if let m = boxStep(id: id, map: map, world: world, now: now, dt: dt, speedK: speedK) { return m }
        if let m = napSpotStep(id: id, map: map, now: now, dt: dt, speedK: speedK) { return m }
        if let m = knickStep(id: id, map: map, world: world, now: now, dt: dt, speedK: speedK) { return m }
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
            let cands = map.surfaces.filter { $0.width >= 90 }
            let s = cands.isEmpty ? map.surfaces[0] : cands[min(cands.count - 1, Int(random(0...Double(cands.count) - 0.001)))]
            var x = CGFloat(random(Double(s.x0 + 20)...Double(max(s.x0 + 21, s.x1 - 20))))
            if s.isFloor && random(0...1) < 0.5 { x = random(0...1) < 0.5 ? s.x0 + 24 : s.x1 - 24 }   // off the walls
            life.zoomTarget = (s.windowID, x)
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
        let onActive = world.active.map { $0.id == id } ?? true
        if life.knick == nil {
            guard id != 0, life.knickEnabled || life.forcedKnick, onActive, state == .resting || state == .idleAction,
                  hunt == nil, let r = map.rects[id] else { return nil }
            if life.nextKnickAt == nil { life.nextKnickAt = now.addingTimeInterval(random(900...2400) / activity()) }
            guard let n = life.nextKnickAt, now >= n else { return nil }
            life.nextKnickAt = nil; life.forcedKnick = false
            let s = currentSurface(id, map: map)
            guard s.width >= 160 else { return nil }
            let dir: CGFloat = position.x - s.x0 < s.x1 - position.x ? -1 : 1          // toward the nearer end
            let x = min(max(position.x + dir * 40, s.x0 + 90), s.x1 - 90)       // a proper push to go
            let kind = random(0...1) < 0.5 ? "pen" : "mug"
            life.knick = Knick(kind: kind, windowID: id, offset: x - r.minX, pos: CGPoint(x: x, y: s.y), air: nil,
                               pushDir: dir, spawnedAt: now)
            state = .idleAction
        }
        guard var k = life.knick, !k.knocked, k.air == nil, k.windowID == id, onActive else { return nil }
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
        if life.sunbeam != nil && random(0...1) < 0.7 { return .sun }
        if let w = life.favouriteWindowID, random(0...1) < 0.4 { return .window(w) }
        return nil
    }

    func napSpotStep(id: Int, map: SurfaceMap, now: Date, dt: CGFloat, speedK: CGFloat) -> Bool? {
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
            guard let b = life.sunbeam else { return napHere(sun: false) }
            let mid = (b.lowerBound + b.upperBound) / 2
            if let m = goTo(0, x: mid, id: id, map: map, now: now, dt: dt, speedK: speedK,
                            speed: tuning.trotSpeed * speedK) { return m }
            return napHere(sun: true)
        case .window(let w):
            guard map.rects[w] != nil, id != w else { return napHere(sun: false) }
            if let m = goTo(w, x: nil, id: id, map: map, now: now, dt: dt, speedK: speedK) { return m }
            return napHere(sun: false)
        }
    }

    // MARK: the cardboard box

    func boxStep(id: Int, map: SurfaceMap, world: WorldSnapshot, now: Date, dt: CGFloat, speedK: CGFloat) -> Bool? {
        guard let bx = world.box else { life.boxSeen = false; life.nextBoxVisitAt = nil; return nil }
        if !life.boxSeen { life.boxSeen = true; life.nextBoxVisitAt = now }       // a box! go and look
        guard let n = life.nextBoxVisitAt, now >= n, state != .napping else { return nil }
        if let m = goTo(0, x: bx, id: id, map: map, now: now, dt: dt, speedK: speedK) { return m }
        life.nextBoxVisitAt = now.addingTimeInterval(random(150...400))
        startJump(to: CGPoint(x: bx, y: map.screen.minY), cornerX: nil, windowID: Self.boxID, allowNearMiss: false)
        return true
    }

    /// In the box: peek out, ambush anything that comes past, then hop out.
    func cardboardTick(until: Date, world: WorldSnapshot, map: SurfaceMap, now: Date) {
        guard let bx = world.box else { place = .surface(windowID: 0, offset: position.x); return }
        // sitting up inside it: ears and eyes (~42 pt of her) over the front rim
        position = CGPoint(x: bx, y: map.screen.minY + max(0, world.boxRim - 42))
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
            startJump(to: CGPoint(x: bx + dir * 80, y: map.screen.minY), cornerX: nil, windowID: 0, allowNearMiss: false)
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
            return nil
        }
        let f = world.friendship
        life.visitorEngaged = true
        hunt = nil; rubTarget = nil
        let dx = v.x - position.x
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
            let speed = f < 0.3 ? tuning.stalkSpeed * 1.6 : tuning.trotSpeed
            return goTo(0, x: v.x - (dx >= 0 ? 1 : -1) * keep, id: id, map: map, now: now, dt: dt, speedK: speedK,
                        speed: speed * speedK) ?? false
        }
        facingRight = dx >= 0
        if f < 0.3 { life.anim = "hiss"; return false }                         // puffed up, standing her ground
        if f < 0.7 {
            life.anim = Int(now.timeIntervalSinceReferenceDate / 2) % 3 == 0 ? "slowblink" : "sit"
            return false
        }
        if life.visitorGreetedAt == nil { life.visitorGreetedAt = now }
        life.anim = now.timeIntervalSince(life.visitorGreetedAt!) < 2.2 ? "headbump" : "groom"
        return false
    }
}
