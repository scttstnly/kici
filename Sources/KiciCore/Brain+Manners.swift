import Foundation
import CoreGraphics

// Rev 11: mannerisms and traits from the book, adapted to a cat who lives on a screen.
// Everything here is small: a reaction, a sulk, a bit of curiosity. State lives in `Manners` (on `life`).

struct Lead {                      // "come with me": fetch you, show the way, wait there
    enum Phase { case fetch, show, go, wait }
    var targetX: CGFloat
    var phase: Phase = .fetch
    var until: Date = .distantPast
}

struct Manners {
    // failing, and what she does about it
    var misses: [Date] = []
    var ignorePreyUntil: Date?
    var deflatedUntil: Date?
    // windows she knows, for being startled by one that jumps and for inspecting new ones
    var lastFrames: [Int: CGRect] = [:]
    var startleReadyAt = Date.distantPast
    var inspect: (id: Int, phase: Int, until: Date)?
    var nextInspectAt: Date?
    var marked: Set<Int> = []
    // sulks
    var grudgeUntil: Date?
    var huffUntil: Date?
    var huffSpot: (id: Int, x: CGFloat)?
    var packingUntil: Date?
    // mischief while you're away
    var upToSomething = false
    var caughtUntil: Date?
    // asking for things
    var lead: Lead?
    var askedFoodAt = Date.distantPast
    // being called while asleep
    var oneEyeUntil: Date?
    var lastNapCall: Date?
    var grumpyArrival = false
    // put down somewhere she didn't choose
    var returnTo: (id: Int, x: CGFloat)?
    // a new place (the screens changed)
    var lapPhase: Int?
    var lapUntil = Date.distantPast
    // catnip, television, the bag
    var catnipUntil: Date?
    var catnipStart = Date.distantPast
    var tv: (windowID: Int, phase: Int, until: Date)?
    var inBag = false
    var bagUntil: Date?
    var nextBagVisitAt: Date?
    var bagSeen = false
    // the trip joke
    var tripReadyAt = Date.distantPast
    var tripUntil: Date?
    // the shop: run down to the kiosk and wait at the counter
    var shopX: CGFloat?
    var atShop = false
    var bowlX: CGFloat?
    // safety net: turning round on the spot over and over
    var windowAsked = false
    var nextShowOffAt: Date?
    var bagPounceAt: Date?
    var flipTimes: [(Date, CGFloat)] = []
    var lastFacing: Bool?
    var lastX: CGFloat?
    var recent: [String] = []          // the last couple of seconds, for the record
    // weather
    var stormHid = false
    var skyWatchUntil: Date?
    var nextSkyWatchAt: Date?
}

public extension PetBrain {
    /// You were away a long time: she sulks with her back turned for a while, then forgives you.
    func grudge(minutes: Double, now: Date) {
        guard state != .sick, minutes > 0.05, mind.isOn("grudge") else { return }
        if state == .napping { wake(now: now) }
        life.m.grudgeUntil = now.addingTimeInterval(minutes * 60)
        hunt = nil; callTarget = nil; life.fetch = nil
        annoyed(now: now)                                     // the tail says it first
    }
    var isSulking: Bool { life.m.grudgeUntil != nil || life.m.huffUntil != nil || life.m.packingUntil != nil }
    func forgive(now: Date) { life.m.grudgeUntil = nil; life.m.huffUntil = nil; life.m.packingUntil = nil }

    /// Offended (you saved the pen, you pestered her): off to another spot, back turned for a bit.
    func huff(now: Date) {
        guard state != .sick, life.m.grudgeUntil == nil, mind.isOn("huff") else { return }
        life.m.huffUntil = now.addingTimeInterval(20 + 50 * mind.trait("pride"))
        life.m.huffSpot = nil
        hunt = nil
        annoyed(now: now)
    }

    /// You're not looking: she gets up to something. `caught` when you come back.
    func mischief(now: Date) {
        guard state != .sick, state != .napping, !isSulking, mind.isOn("mischief") else { return }
        life.m.upToSomething = true
        if case .surface(let id, _) = place, id != 0, random(0...1) < 0.6 { knockSomethingOffSoon(now: now) }
        else { startZoomies(now: now) }
    }
    var isUpToSomething: Bool { life.m.upToSomething && (knickPushing || life.zoomUntil != nil) }
    /// Your first input after she's been at it: the picture of innocence.
    func caught(now: Date) {
        guard life.m.upToSomething else { return }
        life.m.upToSomething = false
        guard knickPushing || life.zoomUntil != nil else { return }
        life.zoomUntil = nil; life.zoomTarget = nil
        if life.knick?.knocked == false { life.knick = nil }
        life.m.caughtUntil = now.addingTimeInterval(2.5)
        events.append(.caughtRedHanded)
    }
    /// You clicked her mid-mischief: she's off like a shot (to her, this is the game).
    func bolt(now: Date) {
        life.m.upToSomething = false
        if life.knick?.knocked == false { life.knick = nil }
        life.zoomUntil = now.addingTimeInterval(3)
        life.zoomTarget = nil
    }

    /// The screens changed under her: a wary lap of the new place, sniffing and marking the corners.
    func inspectPlace(now: Date) {
        guard state != .sick, mind.isOn("newplace") else { return }
        if state == .napping { wake(now: now) }
        life.m.lapPhase = 0
    }

    /// What you find when you come back to a bored cat: something on the floor.
    func leaveMess(now: Date) {
        guard life.knick == nil, mind.isOn("mess"), let screen = cachedMap?.screen else { return }
        let x = min(max(position.x + CGFloat(random(-200...200)), screen.minX + 60), screen.maxX - 60)
        life.knick = Knick(kind: random(0...1) < 0.5 ? "pen" : "mug", windowID: 0, offset: x,
                           pos: CGPoint(x: x, y: screen.minY), air: nil, pushDir: 1, knocked: true,
                           removeAt: now.addingTimeInterval(180), spawnedAt: now)
    }

    /// Catnip: `strength` 0...1 (it wears off with use, and it's stronger in the snow).
    func catnip(strength: Double, now: Date) {
        guard state != .sick else { return }
        if state == .napping { wake(now: now) }
        life.m.catnipStart = now
        life.m.catnipUntil = now.addingTimeInterval(3 + 14 * max(0, min(1, strength)))
        hunt = nil; oneShot = nil
    }

    /// A video is playing in this window: she watches, once.
    func watchTV(windowID: Int, now: Date) {
        guard state != .sick, state != .napping, life.m.tv == nil, !isSulking, mind.isOn("tv") else { return }
        life.m.tv = (windowID, 0, now.addingTimeInterval(18))
    }

    /// You look like you're leaving (windows closing, apps quitting): she takes it personally.
    func packing(now: Date) {
        guard state != .sick, !isSulking, mind.isOn("packing") else { return }
        life.m.packingUntil = now.addingTimeInterval(40)
    }

    /// Called while asleep: the first time gets one eye. `true` means she's actually getting up.
    func callWhileNapping(now: Date) -> Bool {
        guard state == .napping, mind.isOn("oneeye") else { return true }
        if let l = life.m.lastNapCall, now.timeIntervalSince(l) < 20 {
            life.m.lastNapCall = nil; life.m.grumpyArrival = true
            return true
        }
        life.m.lastNapCall = now
        life.m.oneEyeUntil = now.addingTimeInterval(2)
        return false
    }

    /// A quick look from her nap (a slow blink, a glare) without waking up.
    func glance(_ anim: String, for seconds: Double, now: Date) {
        guard case .surface = place else { return }
        oneShot = (anim, now.addingTimeInterval(seconds))
    }

    /// Showing off (the Brain window's play button, or a kitten with an audience).
    func showOffNow(now: Date) { if case .surface(let sid, _) = place { showOff(surface: sid, now: now) } }

    internal func showOff(surface sid: Int, now: Date) {
        guard state != .sick, state != .napping else { return }
        oneShot = ("lookaround", now.addingTimeInterval(1.1))
        oneShotQueue = [("leapinplace", 0.01), ("happy", 1.0)]
        events.append(.showedOff)
    }

    /// She's asleep in the sunbeam.
    var isSunbathing: Bool { state == .napping && life.sunbathing }
    /// She's in the box / the paper bag.
    var isInBox: Bool { if case .cardboard = place { return true }; return false }
    var isInBag: Bool { life.m.inBag }

    /// The bag game with a friend: it's her turn to hide (she'll be in the bag in a moment).
    func bagTurn(now: Date) { life.m.nextBagVisitAt = now; life.m.bagSeen = true }

    /// You clicked the shopkeeper: she runs down to the kiosk (an `.arrivedAtShop` event follows).
    func visitShop(x: CGFloat, now: Date) {
        guard state != .sick else { return }
        if state == .napping { wake(now: now) }
        life.m.shopX = x; life.m.atShop = false
        hunt = nil; oneShot = nil; callTarget = nil
    }
    func leaveShop() { life.m.shopX = nil; life.m.atShop = false }
    var isAtShop: Bool { life.m.atShop }

    // "do it now" (the Brain window's play buttons)
    func startleNow(now: Date) {
        guard case .surface = place, state != .sick else { return }
        if state == .napping { wake(now: now) }
        oneShot = ("crouch", now.addingTimeInterval(1.0)); oneShotQueue = [("flehmen", 1.4), ("groom", 2.0)]
        events.append(.startled)
    }
    func embarrassNow(now: Date) {
        guard case .surface = place, state != .sick else { return }
        oneShot = (random(0...1) < 0.5 ? "groom" : "lookaway", now.addingTimeInterval(2.2)); events.append(.embarrassed)
    }
    func askForFoodNow(now: Date) {
        guard let b = cachedBowlX else { return }
        if state == .napping { wake(now: now) }
        life.m.askedFoodAt = now; life.m.lead = Lead(targetX: b); events.append(.askedForFood)
    }
    func inspectNow(windowID: Int, now: Date) { life.m.marked.remove(windowID); life.m.inspect = (windowID, 0, now) }
    func tripNow(now: Date) { life.m.tripUntil = now.addingTimeInterval(6) }
    func skyWatchNow(now: Date) { life.m.skyWatchUntil = now.addingTimeInterval(18); life.m.windowAsked = false }
    /// She's at (or on her way to) the window looking out.
    var isSkyWatching: Bool { life.m.skyWatchUntil != nil }
    func show(_ anim: String, for seconds: Double, then: [(String, Double)] = [], now: Date) {
        guard case .surface = place, state != .sick else { return }
        if state == .napping { wake(now: now) }
        oneShot = (anim, now.addingTimeInterval(seconds)); oneShotQueue = then
    }
    func deflateNow(now: Date) { life.m.deflatedUntil = now.addingTimeInterval(8) }

    /// Hidden from view (inside the paper bag).
    var isHidden: Bool { life.m.inBag }
    var markedWindows: Int { life.m.marked.count }
    internal var cachedBowlX: CGFloat? { life.m.bowlX }
}

extension PetBrain {
    /// Runs every update, after the frame's events are known.
    func mannersTick(world: WorldSnapshot, map: SurfaceMap, now: Date) {
        var m = life.m
        defer { life.m = m }
        m.bowlX = world.bowl?.x
        // she missed (they always get away), or took a tumble: embarrassment
        let missed = events.contains(.mouseMissed) || events.contains(.birdMissed)
        var tumbled = false
        for e in events {
            if case .dropped(let h) = e, h > 300 { tumbled = true }
            if case .flung = e { tumbled = true }
        }
        if missed {
            m.misses = m.misses.filter { now.timeIntervalSince($0) < 60 } + [now]
            // two misses running and she's had enough of that game for a while
            if m.misses.count >= 2, mind.isOn("giveup") { m.ignorePreyUntil = now.addingTimeInterval(45); m.misses = [] }
        }
        if (missed || tumbled), mind.isOn("embarrass"), case .surface = place, state != .sick, state != .napping {
            // sit down and wash, or find something across the room very interesting
            let cover: (String, Double) = (random(0...1) < 0.5 ? "groom" : "lookaway", 2.2)
            if oneShot == nil { oneShot = (cover.0, now.addingTimeInterval(cover.1)) }
            else if oneShotQueue.isEmpty { oneShotQueue = [cover] }             // after the look-around
            events.append(.embarrassed)
        }
        if tumbled, mind.isOn("deflate") { m.deflatedUntil = now.addingTimeInterval(4) }
        if let c = m.caughtUntil, now >= c { m.caughtUntil = nil }
        if let o = m.oneEyeUntil, now >= o { m.oneEyeUntil = nil }

        // startled by a window that jumped (one she isn't sitting on), then a sniff and a wash
        var frames: [Int: CGRect] = [:]
        for w in world.windows { frames[w.id] = w.frame }
        if !m.lastFrames.isEmpty, mind.isOn("startle"), now >= m.startleReadyAt, case .surface(let sid, _) = place,
           state == .resting || state == .roaming, oneShot == nil, hunt == nil, !isSulking {
            let mine = SurfaceMap.window(of: sid)
            for (id, f) in frames where id != mine {
                guard let old = m.lastFrames[id] else { continue }
                let jumped = hypot(f.midX - old.midX, f.midY - old.midY) > 220
                let nearHer = abs(f.midX - position.x) < 500 && abs(f.midY - position.y) < 500
                if jumped && nearHer && NSEventFree.mouseUp {
                    m.startleReadyAt = now.addingTimeInterval(90)
                    facingRight = f.midX >= position.x
                    oneShot = ("crouch", now.addingTimeInterval(1.0))
                    oneShotQueue = [("flehmen", 1.4), ("groom", 2.0)]
                    events.append(.startled)
                    break
                }
            }
        }
        m.lastFrames = frames
        // the safety net: if she keeps turning round without getting anywhere (standing, hopping or
        // falling), whatever she's trying isn't working. Drop it, sit for a moment, and say what it was.
        let placeName: String = {
            switch place {
            case .surface(let id, _): return SurfaceMap.isLedge(id) ? "ledge\(SurfaceMap.window(of: id))" : "top\(id)"
            case .jump(_, _, _, _, _, _, _, let wid): return "jump\(wid)"
            case .air: return "air"
            case .wall(let w): return "wall\(w.windowID)"
            case .wallLeap: return "wallleap"
            case .hang: return "hang"
            case .descend: return "descend"
            default: return "\(place)".prefix(12).description
            }
        }()
        m.recent.append("\(placeName):\(facingRight ? ">" : "<")\(Int(position.x)),\(Int(position.y))")
        if m.recent.count > 90 { m.recent.removeFirst(m.recent.count - 90) }
        if let lf = m.lastFacing, lf != facingRight, place != .held {
            m.flipTimes = m.flipTimes.filter { now.timeIntervalSince($0.0) < 1.5 } + [(now, position.x)]
            let xs = m.flipTimes.map(\.1)
            if m.flipTimes.count >= 6, (xs.max() ?? 0) - (xs.min() ?? 0) < 60 {
                m.flipTimes = []
                let what = "pos \(Int(position.x)),\(Int(position.y)) place \(place) state \(state) plan \(String(describing: plan)) "
                    + "hunt \(hunt != nil) rub \(rubTarget.map { Int($0) } ?? -1) wander \(wanderTarget.map { Int($0) } ?? -1) "
                    + "zoom \(life.zoomUntil != nil) huff \(m.huffSpot.map { "\($0.id)@\(Int($0.x))" } ?? "-") trip \(m.tripUntil != nil) "
                    + "inspect \(m.inspect.map { "\($0.id)/\($0.phase)" } ?? "-") lead \(m.lead != nil) fetch \(life.fetch != nil) "
                    + "ball \(life.ball != nil) visitor \(world.visitor?.name ?? "-") cursor \(world.cursor.map { "\(Int($0.x)),\(Int($0.y))" } ?? "-") "
                    + "active \(world.active?.id ?? 0) recent [\(m.recent.suffix(60).joined(separator: " "))]"
                plan = nil; hunt = nil; rubTarget = nil; wanderTarget = nil
                life.zoomTarget = nil; m.huffSpot = nil; m.tripUntil = nil; m.inspect = nil; m.lead = nil
                if case .surface = place { oneShot = ("sit", now.addingTimeInterval(1.5)) }
                events.append(.unstuck(what))
            }
        }
        m.lastFacing = facingRight; m.lastX = position.x
        // a storm: a timid cat goes and hides
        if world.weather == .storm {
            if !m.stormHid && mind.isOn("stormhide") && mind.trait("boldness") < 0.5 && state != .sick { m.stormHid = true; startHiding(now: now) }
        } else { m.stormHid = false }
    }

    /// Her manners, in order of how much they override everything else. Returns nil when none applies.
    func mannersStep(id: Int, map: SurfaceMap, world: WorldSnapshot, now: Date, dt: CGFloat, speedK: CGFloat) -> Bool? {
        // 0. the shop: down to the counter, and wait there while you browse
        if let sx = life.m.shopX {
            rushUntil = now.addingTimeInterval(0.3); rushing = true
            if let m = goTo(0, x: sx, id: id, map: map, now: now, dt: dt, speedK: speedK,
                            speed: tuning.sprintSpeed * 0.8 * speedK) { return m }
            if !life.m.atShop { life.m.atShop = true; events.append(.arrivedAtShop) }
            facingRight = true
            life.anim = "sit"
            return false
        }
        // 1. the grudge: back turned, hears nothing
        if let g = life.m.grudgeUntil {
            if now >= g {
                life.m.grudgeUntil = nil
                oneShot = ("groom", now.addingTimeInterval(4))                   // a long wash, and you're forgiven
                oneShotQueue = [("slowblink", 2.0)]
                events.append(.forgave)
                return false
            }
            if let c = world.cursor { facingRight = c.x < position.x }           // away from you
            life.anim = "sitback"
            return false
        }
        // 2. caught in the act: who, me?
        if life.m.caughtUntil != nil {
            if let c = world.cursor { facingRight = c.x >= position.x }
            life.anim = "wrapsit"
            return false
        }
        // 3. you're packing up: a sulk (in the box if there is one)
        if let p = life.m.packingUntil {
            if now >= p { life.m.packingUntil = nil; return nil }
            if mind.knows("habit_Monty") { life.runAnim = "dragtail" }           // the limp she learned from Monty
            if let c = world.cursor { facingRight = c.x < position.x }
            life.anim = "sitback"
            return false
        }
        // 4. catnip
        if let c = life.m.catnipUntil {
            if now >= c { life.m.catnipUntil = nil; oneShot = ("sploot", now.addingTimeInterval(4)); return false }
            let t = now.timeIntervalSince(life.m.catnipStart), total = c.timeIntervalSince(life.m.catnipStart)
            if t < 1.4 { life.anim = "flehmen"; return false }
            if t < total * 0.55 { life.anim = "roll"; return false }
            if life.zoomUntil == nil { life.zoomUntil = c; life.zoomTarget = nil }
            return nil                                                            // (the zoomies take it from here)
        }
        // 5. "come with me" (hungry, and the bowl is empty)
        if let m = leadStep(id: id, map: map, world: world, now: now, dt: dt, speedK: speedK) { return m }
        if life.m.lead == nil, mind.isOn("askfood"), world.bowl != nil, !world.bowlFull, life.hunger < 0.35, state != .sick,
           now.timeIntervalSince(life.m.askedFoodAt) > 20 * 60, let b = world.bowl, world.cursor != nil {
            life.m.askedFoodAt = now
            life.m.lead = Lead(targetX: b.x)
            events.append(.askedForFood)
        }
        // 6. television
        if var tv = life.m.tv {
            defer { if life.m.tv != nil { life.m.tv = tv } }
            let home = map.home(of: tv.windowID)
            guard let r = map.rects[tv.windowID], map.perchY(home) != nil || home == 0 else { life.m.tv = nil; return nil }
            switch tv.phase {
            case 0:                                                               // settle in front of it
                if let m = goTo(home, x: r.midX, id: id, map: map, now: now, dt: dt, speedK: speedK) { return m }
                tv.phase = 1; tv.until = now.addingTimeInterval(16)
                return false
            case 1:                                                               // absorbed: only her eyes move
                life.anim = "wrapsit"
                if now >= tv.until { tv.phase = 2 }
                return false
            case 2:                                                               // where did they go? look behind it
                let edge = position.x < r.midX ? r.minX + 30 : r.maxX - 30
                if let m = goTo(home, x: edge, id: id, map: map, now: now, dt: dt, speedK: speedK) { return m }
                tv.phase = 3; tv.until = now.addingTimeInterval(2.5)
                return false
            default:
                life.anim = "lookaround"
                if now >= tv.until {
                    life.m.tv = nil
                    oneShot = ("lookaway", now.addingTimeInterval(2.5))           // unimpressed. Never again.
                    events.append(.watchedTV)
                }
                return false
            }
        }
        // 7. the paper bag
        if let m = bagStep(id: id, map: map, world: world, now: now, dt: dt, speedK: speedK) { return m }
        // 8. a huff: somewhere else, back turned
        if let h = life.m.huffUntil {
            if now >= h { life.m.huffUntil = nil; life.m.huffSpot = nil; return nil }
            if life.m.huffSpot == nil {
                let others = map.surfaces.filter { $0.windowID != id && $0.width >= 90 }
                if let s = others.max(by: { abs($0.x0 - position.x) < abs($1.x0 - position.x) }) {
                    life.m.huffSpot = (s.windowID, (s.x0 + s.x1) / 2)
                } else {
                    life.m.huffSpot = (id, position.x + (position.x < map.screen.midX ? 300 : -300))
                }
            }
            let spot = life.m.huffSpot!
            life.runAnim = "dragtail"
            if let m = goTo(spot.id, x: spot.x, id: id, map: map, now: now, dt: dt, speedK: speedK,
                            speed: tuning.trotSpeed * speedK) { return m }
            if let c = world.cursor { facingRight = c.x < position.x }
            life.anim = "sitback"
            return false
        }
        // 9. a new place: sniff and mark the corners
        if let phase = life.m.lapPhase {
            let s = map.screen
            let corners = [s.minX + 50, s.maxX - 50]
            guard phase < corners.count * 2 else { life.m.lapPhase = nil; return nil }
            if phase % 2 == 0 {
                if let m = goTo(0, x: corners[phase / 2], id: id, map: map, now: now, dt: dt, speedK: speedK,
                                speed: tuning.stalkSpeed * 1.6 * speedK) { return m }
                life.m.lapPhase = phase + 1; life.m.lapUntil = now.addingTimeInterval(2.6)
                return false
            }
            life.anim = now < life.m.lapUntil.addingTimeInterval(-1.3) ? "flehmen" : "headbump"
            if now >= life.m.lapUntil { life.m.lapPhase = phase + 1 }
            return false
        }
        // 10. put down somewhere she didn't choose: straight back
        if let r = life.m.returnTo {
            if map.rects[r.id] == nil && r.id != 0 { life.m.returnTo = nil; return nil }
            if let m = goTo(r.id, x: r.x, id: id, map: map, now: now, dt: dt, speedK: speedK) { return m }
            life.m.returnTo = nil
            oneShot = ("lookaway", now.addingTimeInterval(1.5))
            return false
        }
        // 11. curiosity: a new window gets a sniff and a cheek rub, and then it's hers
        if var ins = life.m.inspect {
            defer { if life.m.inspect != nil { life.m.inspect = ins } }
            let home = map.home(of: ins.id)
            guard let r = map.rects[ins.id], home != ins.id || map.perchY(ins.id) != nil,
                  map.surfaces.contains(where: { $0.windowID == home }) else { life.m.inspect = nil; return nil }
            if ins.phase == 0 {
                let corner = position.x < r.midX ? r.minX + 40 : r.maxX - 40
                if let m = goTo(home, x: corner, id: id, map: map, now: now, dt: dt, speedK: speedK) { return m }
                ins.phase = 1; ins.until = now.addingTimeInterval(3.0)
                return false
            }
            life.anim = now < ins.until.addingTimeInterval(-1.6) ? "flehmen" : "headbump"
            if now >= ins.until {
                life.m.marked.insert(ins.id)
                events.append(.markedWindow(ins.id))
                life.m.inspect = nil
            }
            return false
        }
        // 12. the trip joke: she sits exactly where your cursor has just stopped
        if let t = life.m.tripUntil {
            if now >= t { life.m.tripUntil = nil; return nil }
            if let c = world.cursor { let s = currentSurface(id, map: map)
                if s.contains(c.x), abs(c.y - position.y) < 160 {
                    if let m = goTo(id, x: c.x, id: id, map: map, now: now, dt: dt, speedK: speedK,
                                    speed: tuning.sprintSpeed * 0.7 * speedK) { return m }
                    life.anim = "wrapsit"
                    return false
                }
            }
            life.m.tripUntil = nil
            return nil
        }
        // 13. rain: now and then she goes and looks out at it
        let wet = world.weather == .rain || world.weather == .storm || world.weather == .snow
        if mind.isOn("skywatch") || life.m.skyWatchUntil != nil, wet || life.m.skyWatchUntil != nil {
            if let u = life.m.skyWatchUntil {
                // (the window only comes up when it's wanted: ask for it, and wait a moment for it)
                guard let wx = world.skyWindow else {
                    if now >= u { life.m.skyWatchUntil = nil; return nil }
                    if !life.m.windowAsked { life.m.windowAsked = true; events.append(.wantsWindow) }
                    return nil
                }
                life.m.windowAsked = false
                if now >= u { life.m.skyWatchUntil = nil; life.m.nextSkyWatchAt = now.addingTimeInterval(random(120...300)); return nil }
                if let m = goTo(0, x: wx + (position.x <= wx ? -46 : 46), id: id, map: map, now: now, dt: dt, speedK: speedK,
                                speed: tuning.trotSpeed * speedK) { return m }
                facingRight = wx >= position.x
                life.anim = "wrapsit"
                return false
            }
            if state == .resting || state == .roaming, hunt == nil {
                if life.m.nextSkyWatchAt == nil { life.m.nextSkyWatchAt = now.addingTimeInterval(random(30...120)) }
                if now >= life.m.nextSkyWatchAt! { life.m.skyWatchUntil = now.addingTimeInterval(random(14...22)) }
            }
        } else { life.m.skyWatchUntil = nil; life.m.nextSkyWatchAt = nil }
        return nil
    }

    /// Start the idle bits that need an opening: curiosity about a new window, and the trip joke.
    func mannersIdle(id: Int, map: SurfaceMap, world: WorldSnapshot, now: Date) {
        guard state == .resting || state == .roaming, hunt == nil, oneShot == nil else { return }
        // a window she hasn't marked, and she's the curious sort
        if life.m.nextInspectAt == nil { life.m.nextInspectAt = now.addingTimeInterval(random(40...140) / (0.4 + 1.2 * mind.trait("curiosity"))) }
        if life.m.inspect == nil, mind.isOn("curiosity"), mind.trait("curiosity") >= 0.35, now >= life.m.nextInspectAt! {
            life.m.nextInspectAt = nil
            let reachable = Set(map.surfaces.map { SurfaceMap.window(of: $0.windowID) })
            if let w = world.windows.first(where: { w in !life.m.marked.contains(w.id) && reachable.contains(w.id) }) {
                life.m.inspect = (w.id, 0, now)
            }
        }
        // a kitten shows off when someone's watching: "oops, where did I put it?", a leap of pretended
        // astonishment, and a pleased look round
        if mind.stage == .kitten, mind.isOn("showoff"), case .surface(let sid, _) = place, let c = world.cursor,
           abs(c.x - position.x) < 500, abs(c.y - position.y) < 360 {
            if life.m.nextShowOffAt == nil { life.m.nextShowOffAt = now.addingTimeInterval(random(35...90)) }
            if now >= life.m.nextShowOffAt! {
                life.m.nextShowOffAt = nil
                showOff(surface: sid, now: now)
                return
            }
        }
        // your cursor has just stopped on her surface: go and sit on that exact spot
        if now >= life.m.tripReadyAt, mind.isOn("trip"), mind.trait("mischief") >= 0.6, let c = world.cursor, let still = cursorStillSince,
           now.timeIntervalSince(still) > 0.4, now.timeIntervalSince(still) < 1.2 {
            let s = currentSurface(id, map: map)
            if s.contains(c.x), abs(c.y - position.y) < 160, abs(c.x - position.x) > 120, random(0...1) < 0.25 {
                life.m.tripReadyAt = now.addingTimeInterval(600)
                life.m.tripUntil = now.addingTimeInterval(5)
            } else { life.m.tripReadyAt = now.addingTimeInterval(8) }
        }
    }

    /// Fetch you, look back ("follow me"), lead you to the spot, and wait there with a paw up.
    func leadStep(id: Int, map: SurfaceMap, world: WorldSnapshot, now: Date, dt: CGFloat, speedK: CGFloat) -> Bool? {
        guard var l = life.m.lead else { return nil }
        hunt = nil; rubTarget = nil
        defer { if life.m.lead != nil { life.m.lead = l } }
        switch l.phase {
        case .fetch:
            guard let c = world.cursor, let s = laserPerch(c, map: map) else { l.phase = .go; return false }
            if let m = goTo(s.windowID, x: c.x + (c.x >= position.x ? -40 : 40), id: id, map: map, now: now, dt: dt,
                            speedK: speedK) { return m }
            facingRight = c.x >= position.x
            l.phase = .show; l.until = now.addingTimeInterval(2.4)
            life.anim = "pawlift"                                                 // the silent mew
            return false
        case .show:
            let t = l.until.timeIntervalSince(now)
            if t > 1.2 { life.anim = "pawlift" } else { facingRight = l.targetX >= position.x; life.anim = "lookback" }
            if now >= l.until { l.phase = .go }
            return false
        case .go:
            if let m = goTo(0, x: l.targetX + (position.x <= l.targetX ? -60 : 60), id: id, map: map, now: now, dt: dt,
                            speedK: speedK) { return m }
            facingRight = l.targetX >= position.x
            l.phase = .wait; l.until = now.addingTimeInterval(10)
            return false
        case .wait:
            life.anim = "pawlift"
            if now >= l.until || world.bowlFull { life.m.lead = nil }
            return false
        }
    }

    /// The paper bag: she gets in, goes quiet, and ambushes whatever comes close. It ends with a wash.
    func bagStep(id: Int, map: SurfaceMap, world: WorldSnapshot, now: Date, dt: CGFloat, speedK: CGFloat) -> Bool? {
        guard let bag = world.bag else {
            if life.m.inBag { life.m.inBag = false }
            life.m.bagSeen = false; life.m.nextBagVisitAt = nil; life.m.bagUntil = nil
            return nil
        }
        if life.m.inBag {
            position = CGPoint(x: bag, y: map.screen.minY)
            place = .surface(windowID: 0, offset: bag)
            var target: CGPoint?
            if let c = world.cursor, abs(c.x - bag) < 140, c.y < map.screen.minY + 160 { target = CGPoint(x: c.x, y: max(c.y - 20, map.screen.minY)) }
            if let v = world.visitor, abs(v.x - bag) < 130 { target = CGPoint(x: v.x, y: map.screen.minY) }
            if let m = world.mice.first(where: { $0.visible && $0.windowID == 0 && abs($0.position.x - bag) < 200 }) { target = m.position }
            let timeUp = life.m.bagUntil.map { now >= $0 } ?? true
            if target != nil || timeUp {
                life.m.inBag = false
                life.m.nextBagVisitAt = now.addingTimeInterval(random(120...360))
                let to = target ?? CGPoint(x: bag + (bag < map.screen.midX ? 90 : -90), y: map.screen.minY)
                facingRight = to.x >= bag
                startJump(to: to, cornerX: nil, windowID: 0, allowNearMiss: false)
                oneShotQueue = [("groom", 2.0)]                                   // and a wash, as if nothing happened
                if target != nil { events.append(.bagPounce) }
                return true
            }
            return false
        }
        if !life.m.bagSeen { life.m.bagSeen = true; life.m.nextBagVisitAt = now }
        guard let n = life.m.nextBagVisitAt, now >= n, state != .napping else { return nil }
        if let m = goTo(propSurface("bag", world, map).id, x: bag, id: id, map: map, now: now, dt: dt, speedK: speedK) { return m }
        life.m.inBag = true
        life.m.bagUntil = now.addingTimeInterval(random(15...40))
        return false
    }
}

/// (The brain is pure logic: it can't ask AppKit whether the mouse button is down. A window that jumps
/// while being dragged is the user's doing; the app tells us through `world.perchTracked` for her own
/// window, and for others we simply accept the occasional startle.)
enum NSEventFree { static let mouseUp = true }
