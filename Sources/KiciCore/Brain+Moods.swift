import Foundation
import CoreGraphics

/// Rev 15: thirteen small behaviours that make her moods readable. Each has its own trigger:
///   tail chase (bored and playful), nodding off (late, or after dinner), the blep, the human sit, a paw over
///   her eyes (napping somewhere bright), the Halloween arch (a fright), lip licks (food), paw shakes
///   (stepping in something), an ear swivel (a sound while she sleeps), a head tilt (something new), the
///   tail lash (annoyed), dust motes (in the sunbeam), and wanting out (bored for a long time).
struct Moods {
    // rare idles
    var nextTailChaseAt: Date?
    var nextBlepAt: Date?
    var nextHumanSitAt: Date?
    var nextDustAt: Date?
    var nodUntil: Date?
    var nodChecked = Date.distantPast
    // naps
    var wasNapping = false
    var pawEyes = false
    var earUntil: Date?
    var lastBanner = false
    // frights
    var arch: (until: Date, dir: CGFloat)?
    var frightPending = false
    var lastPerch: Int?
    var vacuumsSeen: Set<Int> = []
    // food and feet
    var lastAnim = ""
    var lastAteAt: Date?
    var inPuddle = false
    var wasAirborne = false
    // something new
    var knownWindows: Set<Int>?
    var cursorXs: [(x: CGFloat, t: Date)] = []
    var nextTiltAt = Date.distantPast
    // wanting out
    var nextWantOutAt: Date?
    var wantOut: (since: Date, x: CGFloat)?
    var outUntil: Date?
    var giftOnReturn = false
    var wantOutForced = false
}

extension PetBrain {
    /// Play this pose next: after whatever's playing, or now if nothing is.
    func playNext(_ anim: String, _ seconds: Double, now: Date) {
        if oneShot != nil { oneShotQueue.append((anim, seconds)) } else { oneShot = (anim, now.addingTimeInterval(seconds)) }
    }

    // MARK: - what the app tells her

    /// Something tasty: a lick of her chops when she's finished with it.
    public func lickLips(now: Date) {
        guard mind.isOn("liplick"), state != .napping, state != .sick else { return }
        playNext("liplick", 1.0, now: now)
    }

    /// You've annoyed her (too many clicks, too much brushing, a lost game): back to you, tail lashing.
    public func annoyed(now: Date) {
        guard mind.isOn("taillash"), state != .sick else { return }
        if state == .napping { wake(now: now) }
        playNext("taillash", 2.6, now: now)
        events.append(.tailLash)
    }

    /// A sound while she's asleep: her ears turn to it; she doesn't wake.
    public func earTwitch(now: Date) {
        guard mind.isOn("earswivel"), state == .napping else { return }
        moods.earUntil = now.addingTimeInterval(2.4)
    }

    /// She's at the edge of the screen asking to go out, and you clicked her: off she goes, and comes back
    /// in a few minutes with something she found.
    public func letOut(now: Date) {
        guard moods.wantOut != nil else { return }
        moods.wantOut = nil
        moods.outUntil = now.addingTimeInterval(random(120...300))
        moods.giftOnReturn = true
        leaveScreen(now: now)
        events.append(.wentOut)
    }
    public var isWantingOut: Bool { moods.wantOut != nil }

    /// The Brain window's play buttons.
    public func moodNow(_ id: String, now: Date) {
        switch id {
        case "tailchase": oneShot = ("tailchase", now.addingTimeInterval(2.6)); oneShotQueue = [("tailcaught", 1.2), ("groom", 2.0)]
        case "nodoff": startNodding(now: now)
        case "blep": oneShot = ("blep", now.addingTimeInterval(4)); events.append(.blep)
        case "humansit": oneShot = ("humansit", now.addingTimeInterval(6))
        case "paweyes": moods.pawEyes = true; state = .napping; napUntil = now.addingTimeInterval(120); moods.wasNapping = true
        case "arch": spook(away: random(0...1) < 0.5 ? -1 : 1, now: now)
        case "liplick": oneShot = ("liplick", now.addingTimeInterval(1.0))
        case "pawshake": oneShot = ("pawshake", now.addingTimeInterval(1.4))
        case "earswivel": if state != .napping { state = .napping; napUntil = now.addingTimeInterval(60) }; moods.earUntil = now.addingTimeInterval(2.4)
        case "headtilt": oneShot = ("headtilt", now.addingTimeInterval(1.8))
        case "taillash": playNext("taillash", 2.6, now: now); events.append(.tailLash)
        case "dustmotes": oneShot = ("dustmotes", now.addingTimeInterval(3.2)); events.append(.dustMotes)
        case "wantout": moods.nextWantOutAt = .distantPast; moods.wantOutForced = true
        case "talk": quirks.nextTalkAt = .distantPast
        default: break
        }
    }

    // MARK: - every frame

    /// Watching for the things that set these off (called once a frame, after she's moved).
    func moodsTick(world: WorldSnapshot, map: SurfaceMap, now: Date) {
        // naps: somewhere bright, a paw over her eyes (decided when she drops off)
        if state == .napping && !moods.wasNapping {
            let bright = life.sunbathing || (life.night == false && life.weather == .clear)
            moods.pawEyes = mind.isOn("paweyes") && bright && random(0...1) < 0.6
        }
        moods.wasNapping = state == .napping
        if let e = moods.earUntil, now >= e { moods.earUntil = nil }
        // sounds while she sleeps: a banner arriving, the vacuum going by
        let banner = world.banner != nil
        if banner && !moods.lastBanner { earTwitch(now: now) }
        moods.lastBanner = banner
        // her window vanished from under her: a fright, once she's landed
        let perch: Int? = { if case .surface(let id, _) = place, id != 0 { return SurfaceMap.window(of: id) }; return nil }()
        if case .air = place, let p = moods.lastPerch, map.rects[p] == nil, mind.isOn("arch") { moods.frightPending = true }
        if case .surface = place { moods.lastPerch = perch } else if perch == nil, case .air = place {} else { moods.lastPerch = perch }
        // landings: the fright, and wet feet
        let airborne: Bool = { switch place { case .air, .jump: return true; default: return false } }()
        if moods.wasAirborne && !airborne, case .surface(let id, _) = place {
            if moods.frightPending {
                moods.frightPending = false
                spook(away: random(0...1) < 0.5 ? -1 : 1, now: now)
            } else if id == 0, life.weather == .rain || life.weather == .storm, mind.isOn("pawshake"), random(0...1) < 0.15 {
                playNext("pawshake", 1.4, now: now)
            }
        }
        moods.wasAirborne = airborne
        // stepping in the puddle
        if let p = world.puddle, case .surface(0, _) = place, abs(position.x - p) < 22 {
            if !moods.inPuddle, mind.isOn("pawshake") { moods.inPuddle = true; playNext("pawshake", 1.4, now: now) }
        } else { moods.inPuddle = false }
        // dinner's over: a lick of the chops (and she'll be sleepy for a bit)
        if moods.lastAnim == "eat" && life.anim != "eat" && oneShot?.anim != "eat" {
            moods.lastAteAt = now
            lickLips(now: now)
        }
        // something new: a window opening near her, the cursor wiggling in front of her face
        let ids = Set(world.windows.map(\.id))
        if let known = moods.knownWindows, mind.isOn("headtilt"), state != .napping, oneShot == nil, now >= moods.nextTiltAt {
            for w in world.windows where !known.contains(w.id) && hypot(w.frame.midX - position.x, w.frame.minY - position.y) < 450 {
                oneShot = ("headtilt", now.addingTimeInterval(1.8)); moods.nextTiltAt = now.addingTimeInterval(30)
                facingRight = w.frame.midX >= position.x
                break
            }
        }
        moods.knownWindows = ids
        if let c = world.cursor, hypot(c.x - position.x, c.y - position.y) < 180 {
            moods.cursorXs.append((c.x, now))
            moods.cursorXs.removeAll { now.timeIntervalSince($0.t) > 1.2 }
            var turns = 0, last = 0
            for (a, b) in zip(moods.cursorXs, moods.cursorXs.dropFirst()) {
                let d = b.x - a.x
                guard abs(d) > 2 else { continue }
                let s = d > 0 ? 1 : -1
                if last != 0 && s != last { turns += 1 }
                last = s
            }
            if turns >= 4, mind.isOn("headtilt"), state != .napping, oneShot == nil, now >= moods.nextTiltAt, case .surface = place {
                oneShot = ("headtilt", now.addingTimeInterval(1.8)); moods.nextTiltAt = now.addingTimeInterval(20)
                facingRight = c.x >= position.x
                moods.cursorXs = []
            }
        } else { moods.cursorXs = [] }
        // out and about: back in after a while, with something she found
        if let o = moods.outUntil, now >= o, life.away?.gone == true {
            moods.outUntil = nil
            comeBack(now: now)
        }
        if moods.giftOnReturn && life.away == nil && moods.outUntil == nil {
            moods.giftOnReturn = false
            forceGift(now: now)
            events.append(.cameBackIn)
        }
    }

    /// Before she does anything this frame: something appearing out of nowhere.
    func moodsNotice(world: WorldSnapshot, now: Date) {
        if let v = world.vacuum, !moods.vacuumsSeen.contains(v.id) {
            moods.vacuumsSeen.insert(v.id)
            if state == .napping { earTwitch(now: now) }
            else if mind.isOn("arch"), case .surface(0, _) = place, abs(v.x - position.x) < 250, random(0...1) < 0.6 {
                spook(away: v.x < position.x ? 1 : -1, now: now)           // it came out of nowhere!
            }
        }
    }

    /// A fright: arched, puffed up, crab-walking sideways away from it.
    func spook(away dir: CGFloat, now: Date) {
        guard state != .sick else { return }
        if state == .napping { wake(now: now) }
        hunt = nil; plan = nil; oneShot = nil; oneShotQueue = []
        moods.arch = (now.addingTimeInterval(2.4), dir)
        facingRight = dir < 0                                  // she keeps her eyes on it as she sidles away
        events.append(.spooked)
    }

    func startNodding(now: Date) {
        guard state != .sick, state != .napping else { return }
        moods.nodUntil = now.addingTimeInterval(random(6...9))
    }

    /// The fright comes before everything else she might be doing.
    func archStep(id: Int, map: SurfaceMap, now: Date, dt: CGFloat, speedK: CGFloat) -> Bool? {
        guard let a = moods.arch else { return nil }
        guard now < a.until, case .surface = place else { moods.arch = nil; return nil }
        life.runAnim = "arch"
        let s = currentSurface(id, map: map)
        let x = min(max(position.x + a.dir * 30, s.x0 + 30), s.x1 - 30)
        let m = goTo(id, x: x, id: id, map: map, now: now, dt: dt, speedK: speedK, speed: 55) ?? false
        facingRight = a.dir < 0
        if !m { life.anim = "arch" }
        return m
    }

    /// Her own small moments (from pastimeStep, when nothing else is on).
    func moodsStep(id: Int, map: SurfaceMap, world: WorldSnapshot, now: Date, dt: CGFloat, speedK: CGFloat) -> Bool? {
        // nodding off, then asleep
        if let n = moods.nodUntil {
            if now >= n {
                moods.nodUntil = nil
                state = .napping
                napUntil = now.addingTimeInterval(random(tuning.napDuration))
                return false
            }
            life.anim = "nodoff"
            return false
        }
        if let m = wantOutStep(id: id, map: map, world: world, now: now, dt: dt, speedK: speedK) { return m }
        guard oneShot == nil, hunt == nil, case .surface(let sid, _) = place else { return nil }
        let late = life.hour.map { $0 >= 23 || $0 < 5 } ?? false
        let fed = moods.lastAteAt.map { now.timeIntervalSince($0) < 180 } ?? false
        if (late || fed), mind.isOn("nodoff"), now >= moods.nodChecked {
            moods.nodChecked = now.addingTimeInterval(random(60...150))
            if random(0...1) < (fed ? 0.5 : 0.3) { startNodding(now: now); return false }
        }
        // dust motes in the sunbeam
        if mind.isOn("dustmotes"), sid == 0, let b = life.sunbeam, b.contains(position.x) {
            if moods.nextDustAt == nil { moods.nextDustAt = now.addingTimeInterval(random(40...120)) }
            if now >= moods.nextDustAt! {
                moods.nextDustAt = now.addingTimeInterval(random(60...180))
                oneShot = ("dustmotes", now.addingTimeInterval(3.2))
                events.append(.dustMotes)
                return false
            }
        }
        // tail chase: bored and playful (a kitten, twice as often)
        if mind.isOn("tailchase"), life.engagement < 0.6 {
            let k = (mind.stage == .kitten ? 0.5 : 1.0) * (1.4 - mind.trait("playfulness"))
            if moods.nextTailChaseAt == nil { moods.nextTailChaseAt = now.addingTimeInterval(random(360...900) * k) }
            if now >= moods.nextTailChaseAt! {
                moods.nextTailChaseAt = now.addingTimeInterval(random(360...900) * k)
                oneShot = ("tailchase", now.addingTimeInterval(random(2.0...3.4)))
                oneShotQueue = [("tailcaught", 1.2), ("groom", 2.0)]       // she meant to do that
                events.append(.tailChase)
                return false
            }
        }
        // the blep
        if mind.isOn("blep") {
            if moods.nextBlepAt == nil { moods.nextBlepAt = now.addingTimeInterval(random(600...1500)) }
            if now >= moods.nextBlepAt! {
                moods.nextBlepAt = now.addingTimeInterval(random(600...1500))
                oneShot = ("blep", now.addingTimeInterval(4))
                events.append(.blep)
                return false
            }
        }
        // the human sit (more often when it's hot)
        if mind.isOn("humansit") {
            let k = life.hot ? 0.5 : 1.0
            if moods.nextHumanSitAt == nil { moods.nextHumanSitAt = now.addingTimeInterval(random(900...1800) * k) }
            if now >= moods.nextHumanSitAt! {
                moods.nextHumanSitAt = now.addingTimeInterval(random(900...1800) * k)
                oneShot = ("humansit", now.addingTimeInterval(6))
                events.append(.humanSit)
                return false
            }
        }
        return nil
    }

    /// Bored for a long time: she goes to the edge of the screen and asks to be let out.
    func wantOutStep(id: Int, map: SurfaceMap, world: WorldSnapshot, now: Date, dt: CGFloat, speedK: CGFloat) -> Bool? {
        if let w = moods.wantOut {
            if now.timeIntervalSince(w.since) > 90 { moods.wantOut = nil; return nil }          // never mind
            if let m = goTo(0, x: w.x, id: id, map: map, now: now, dt: dt, speedK: speedK) { return m }
            facingRight = w.x > map.screen.midX                                               // facing the edge
            life.anim = "wantout"
            habitsEngaged = true
            return false
        }
        guard mind.isOn("wantout"), life.away == nil, moods.outUntil == nil else { return nil }
        let bored = life.engagement < 0.3 || moods.wantOutForced
        guard bored else { moods.nextWantOutAt = nil; return nil }
        if moods.nextWantOutAt == nil { moods.nextWantOutAt = now.addingTimeInterval(random(1200...2400)) }
        guard now >= moods.nextWantOutAt! else { return nil }
        moods.nextWantOutAt = nil
        moods.wantOutForced = false
        let left = position.x < map.screen.midX
        moods.wantOut = (now, left ? map.screen.minX + 30 : map.screen.maxX - 30)
        events.append(.wantsOut)
        return false
    }
}
