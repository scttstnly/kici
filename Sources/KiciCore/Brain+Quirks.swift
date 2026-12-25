import Foundation
import CoreGraphics

/// Rev 19: the 80-item list's mannerisms, and what she does about what you're doing (talking, grooming
/// your pointer, shadowing it, the close button, the moon, hiccups, flops, toe beans, the 3 am yowl,
/// clock watching, the keyboard walk, the video-call photobomb, music, the notch, the Dock, the fly,
/// parkour, the window bridge, sniffing, baths and claws, chin scratches, boops, lap time, dizziness,
/// the wake-up greeting).
struct Quirks {
    var nextTalkAt: Date?
    var talkUntil: Date?
    var talkCount = 0
    var nextLickAt = Date.distantPast
    var cursorNearSince: Date?
    var nextShadowAt: Date?
    var shadowUntil: Date?
    var lastCursor: CGPoint?
    var nextCloseSitAt: Date?
    var closeSit: Int?
    var nextMoonAt: Date?
    var moonUntil: Date?
    var nextHiccupAt: Date?
    var nextFlopAt: Date?
    var nextToeAt: Date?
    var yowlDay: Int?
    var clockUntil: Date?
    var nextClockAt = Date.distantPast
    var photobomb: (window: Int, until: Date)?
    var nextBobAt: Date?
    var keyboardWalk: (toX: CGFloat, until: Date)?
    var poseUntil: Date?
    var poseClickable = false
    var nextFlyJumpAt = Date.distantPast
    var flyClap = false
    var parkour: (until: Date, flipping: Bool)?
    var visited: Set<Int> = []
    var wetUntil: Date?
    var chinUntil: Date?
    var lapWindow: Int?
    var dizzyAt = Date.distantPast
    var landedAt = Date.distantPast
    var wasAirborne = false
    var nextSnagAt = Date.distantPast
    var nextBridgeAt: Date?
    var dreamOf: String?
    var remarkX: CGFloat?
    var tugUntil: Date?
    var cursor: CGPoint?
    var tugAt: CGPoint?
    var treatSniffUntil: Date?
    var nextPeekabooAt: Date?
    var now = Date.distantPast
}

extension PetBrain {
    static let notchID = -40           // posed: hanging from the notch
    static let poseFloat = -41         // posed: fixed to the screen

    // MARK: - what the app tells her

    /// You clicked her while she was chatting: she answers. True if it was a reply.
    @discardableResult
    public func talkBack(now: Date) -> Bool {
        guard let u = quirks.talkUntil, now < u else { return false }
        quirks.talkCount += 1
        oneShot = ("mrrp", now.addingTimeInterval(0.7))
        events.append(.chirped(quirks.talkCount))
        // the conversation goes on (less and less likely)
        if random(0...1) < 0.85 - Double(quirks.talkCount) * 0.12 {
            quirks.talkUntil = now.addingTimeInterval(random(1.6...2.6) + 2.0)
            quirks.nextTalkAt = now.addingTimeInterval(random(1.2...2.0))
        } else { quirks.talkUntil = nil; quirks.talkCount = 0 }
        return true
    }
    public var isTalking: Bool { quirks.talkUntil.map { quirks.now < $0 } ?? false }

    /// The pointer is just under her chin, scratching.
    public func chinScratch(now: Date) {
        guard state != .sick, state != .napping, case .surface = place, mind.isOn("chinscratch") else { return }
        quirks.chinUntil = now.addingTimeInterval(0.4)
    }
    /// A click right on her nose.
    public func boop(now: Date) {
        guard state != .sick, mind.isOn("boop") else { return }
        if state == .napping { wake(now: now) }
        oneShot = ("crosseyed", now.addingTimeInterval(1.3))
        events.append(.booped)
    }
    /// You've switched apps over and over: her head's spinning.
    public func dizzy(now: Date) {
        guard mind.isOn("dizzy"), state != .napping, state != .sick, now >= quirks.dizzyAt, case .surface = place else { return }
        quirks.dizzyAt = now.addingTimeInterval(120)
        oneShot = ("dizzy", now.addingTimeInterval(2.6))
    }
    /// A friend wants a tussle: down she goes, batting and bunny-kicking, then a wash.
    public func playFight(at x: CGFloat, now: Date) {
        guard mind.isOn("playfight"), state != .sick else { return }
        if state == .napping { wake(now: now) }
        facingRight = x >= position.x
        oneShot = ("wrestle", now.addingTimeInterval(6)); oneShotQueue = [("groom", 2.5)]
    }
    /// A rival squares up: she holds the stare.
    public func stareStart(at x: CGFloat, now: Date) {
        guard mind.isOn("staredown"), state != .sick, case .surface = place else { return }
        if state == .napping { wake(now: now) }
        facingRight = x >= position.x
        oneShot = ("stare", now.addingTimeInterval(10))
    }
    /// ...and who blinked first.
    public func stareResult(kiciWins: Bool, now: Date) {
        guard oneShot?.anim == "stare" else { return }
        oneShot = kiciWins ? ("happy", now.addingTimeInterval(1.2)) : ("lookaway", now.addingTimeInterval(2.0))
        if !kiciWins { mind.nudge("boldness", by: -0.01) } else { mind.nudge("boldness", by: 0.01) }
    }
    /// A guest rubbed its scent on her things: once it's gone, she puts hers back.
    public func remark(at x: CGFloat) { if mind.isOn("scentwar") { quirks.remarkX = x } }

    /// Peekaboo: hide behind a window's edge, peeking out when you're not near.
    public func peekaboo(now: Date) {
        startHiding(now: now)
        hide?.peekaboo = true
    }

    /// The Mac has just woken: she's in a heap, and stretches out.
    public func wakeGreeting(now: Date) {
        guard mind.isOn("wakegreet"), state != .sick else { return }
        state = .napping; napUntil = now.addingTimeInterval(2.5)
        oneShotQueue = [("stretch", 1.8), ("yawn", 1.4), ("happy", 1.0)]
    }
    /// A click on the Dock right under her as she sleeps on it: up she leaps.
    public func dockStartle(now: Date) {
        guard state == .napping, case .surface(0, _) = place else { return }
        wake(now: now)
        startJump(to: CGPoint(x: position.x + (random(0...1) < 0.5 ? -60 : 60), y: position.y), cornerX: nil, windowID: 0, allowNearMiss: false)
        oneShotQueue = [("glare", 1.6)]
        events.append(.spooked)
    }
    /// Your microphone's on (a call): she walks in front of your window and sits in the middle of it.
    public func photobomb(window: Int, now: Date) {
        guard mind.isOn("photobomb"), state != .sick else { return }
        if state == .napping { wake(now: now) }
        quirks.photobomb = (window, now.addingTimeInterval(random(25...45)))
    }
    /// A long stretch of typing: a stroll along the bottom of the screen (where the keys are).
    public func keyboardWalk(now: Date) {
        guard mind.isOn("keywalk"), state != .sick, state != .napping, let s = cachedMap?.screen else { return }
        let toRight = position.x < s.midX
        quirks.keyboardWalk = (toRight ? s.maxX - 60 : s.minX + 60, now.addingTimeInterval(30))
    }
    public var isKeyboardWalking: Bool { quirks.keyboardWalk != nil && { if case .surface(0, _) = place { return true }; return false }() }
    /// Up in the notch, peeking down (she got there the way cats get anywhere).
    public func visitNotch(_ notch: CGRect, now: Date) {
        guard mind.isOn("notch"), state != .sick else { return }
        if state == .napping { wake(now: now) }
        hunt = nil; plan = nil; oneShot = nil; oneShotQueue = []
        let p = CGPoint(x: notch.midX, y: notch.minY - 2)
        place = .posed(at: p, anchor: Self.notchID, anim: "hangpeek")
        position = p
        quirks.poseUntil = now.addingTimeInterval(random(20...35))
        quirks.poseClickable = true
        events.append(.inNotch)
    }
    /// Clicked while she's posed somewhere odd (the notch, the close button): she drops down.
    @discardableResult
    public func dropFromPose(now: Date) -> Bool {
        switch place {
        case .posed(_, let anchor, _):
            // (off a bridge: step back onto the window it hangs from, not into the gap)
            if anchor > 0, let r = cachedMap?.rects[anchor] { position.x = min(position.x, r.maxX - 16) }
            place = .air(vx: 0, vy: 40); state = .roaming; quirks.poseUntil = nil
            return true
        default:
            if quirks.closeSit != nil { quirks.closeSit = nil; quirks.nextCloseSitAt = now.addingTimeInterval(random(1500...3000)); return true }
            return false
        }
    }
    public var isPosed: Bool { if case .posed = place { return true }; return quirks.closeSit != nil }
    /// A bath: wet, sulky, shaking herself off.
    public func bath(now: Date) {
        guard state != .sick else { return }
        if state == .napping { wake(now: now) }
        quirks.wetUntil = now.addingTimeInterval(600)
        oneShot = ("shakeoff", now.addingTimeInterval(1.4)); oneShotQueue = [("wetsulk", 3.0), ("shakeoff", 1.4)]
        events.append(.bathed)
    }
    public var isWet: Bool { quirks.wetUntil.map { Date() < $0 } ?? false }
    /// You're typing in a window: she comes and settles on it (if she's the lap-cat sort).
    public func lapTime(window: Int, now: Date) {
        guard mind.isOn("laptime"), state != .sick, state != .napping, life.napSpot == nil else { return }
        quirks.lapWindow = window
        life.napSpot = .window(window)
    }

    // MARK: - before she does anything (frights, poses, the photobomb, the keyboard walk, chats)

    func quirksStep(id: Int, map: SurfaceMap, world: WorldSnapshot, now: Date, dt: CGFloat, speedK: CGFloat) -> Bool? {
        guard state != .sick else { return nil }
        if let c = quirks.chinUntil {
            if now < c { life.anim = "chinlift"; habitsEngaged = true; return false }
            quirks.chinUntil = nil
        }
        // the photobomb: walk to the middle of the window you're on a call in, and sit there
        if let pb = quirks.photobomb {
            guard now < pb.until, map.rects[pb.window] != nil else { quirks.photobomb = nil; return nil }
            let home = map.home(of: pb.window)
            let r = map.rects[pb.window]!
            if let m = goTo(home, x: r.midX, id: id, map: map, now: now, dt: dt, speedK: speedK, speed: tuning.nav.runSpeed * 0.35 * speedK) {
                life.runAnim = "qtailrun"; return m
            }
            facingRight = true
            life.anim = "sit"
            habitsEngaged = true
            return false
        }
        // the keyboard walk: along the bottom, slowly, from one side to the other
        if let kw = quirks.keyboardWalk {
            guard now < kw.until else { quirks.keyboardWalk = nil; return nil }
            if id != 0 { if let m = goTo(0, x: nil, id: id, map: map, now: now, dt: dt, speedK: speedK) { return m }; return false }
            if let m = goTo(0, x: kw.toX, id: id, map: map, now: now, dt: dt, speedK: speedK, speed: 90 * speedK) { return m }
            quirks.keyboardWalk = nil
            return nil
        }
        // a fly: watch it, chatter, and leap to clap at it when it's in reach
        if let f = world.fly, state != .napping, mind.isOn("fly") {
            let dx = f.x - position.x, dy = f.y - position.y
            facingRight = dx >= 0
            habitsEngaged = true
            if case .surface = place, abs(dx) < 90, dy > 20, dy < 260, now >= quirks.nextFlyJumpAt {
                quirks.nextFlyJumpAt = now.addingTimeInterval(random(1.8...3.2))
                quirks.flyClap = true
                startJump(to: CGPoint(x: f.x, y: f.y - 30), cornerX: nil, windowID: id, allowNearMiss: false)
                events.append(.clappedAtFly(f))
                return true
            }
            if abs(dx) > 160, case .surface = place {
                return goTo(id, x: f.x, id: id, map: map, now: now, dt: dt, speedK: speedK) ?? false
            }
            life.anim = random(0...1) < 0.5 ? "chatter" : "stare"
            return false
        }
        return nil
    }

    // MARK: - her own little moments (from pastimeStep)

    func quirksIdle(id: Int, map: SurfaceMap, world: WorldSnapshot, now: Date, dt: CGFloat, speedK: CGFloat) -> Bool? {
        guard state != .sick, state != .napping, hunt == nil else { return nil }
        // the close button: she sits on it, and won't move until you've petted her
        if let w = quirks.closeSit {
            guard let r = map.rects[w], world.active?.id == w, map.home(of: w) == w else { quirks.closeSit = nil; return nil }
            if let m = goTo(w, x: r.minX + 22, id: id, map: map, now: now, dt: dt, speedK: speedK) { return m }
            facingRight = true
            life.anim = "sit"
            return false
        }
        // shadowing your pointer: a little way behind it, freezing when it turns to her
        if let su = quirks.shadowUntil, let c = world.cursor, case .surface(let sid, _) = place {
            if now >= su { quirks.shadowUntil = nil; return nil }
            habitsEngaged = true
            if let l = quirks.lastCursor {
                let towardHer = (position.x - c.x) * (c.x - l.x) > 0 && abs(c.x - l.x) > 6
                if towardHer && oneShot == nil { oneShot = ("freeze", now.addingTimeInterval(1.2)) }
            }
            quirks.lastCursor = c
            if oneShot != nil { return false }
            let behind = c.x + (position.x < c.x ? -220 : 220)
            life.runAnim = "stalk"
            return goTo(sid, x: behind, id: id, map: map, now: now, dt: dt, speedK: speedK, speed: tuning.stalkSpeed * 1.4 * speedK) ?? false
        }
        guard oneShot == nil, case .surface(let sid, _) = place else { return nil }
        // a treat you've hidden: nose down, sniffing about, then straight to it
        if let tr = world.hiddenTreat, mind.isOn("treathunt") {
            habitsEngaged = true
            if quirks.treatSniffUntil == nil { quirks.treatSniffUntil = now.addingTimeInterval(random(5...12)) }
            let s = map.landing(x: tr.x, from: tr.y + 4, to: map.screen.minY) ?? map.surfaces[0]
            if now < quirks.treatSniffUntil! {
                life.runAnim = "sniffground"
                let target = position.x + (random(0...1) < 0.5 ? -1 : 1) * 80
                return goTo(sid, x: target, id: id, map: map, now: now, dt: dt, speedK: speedK, speed: 50 * speedK) ?? false
            }
            life.runAnim = "sniffground"
            if let m = goTo(s.windowID, x: tr.x, id: id, map: map, now: now, dt: dt, speedK: speedK, speed: 90 * speedK) { return m }
            quirks.treatSniffUntil = nil
            oneShot = ("eat", now.addingTimeInterval(1.6))
            events.append(.foundTreat)
            return false
        }
        // peekaboo round the edge of a window
        if mind.isOn("peekaboo"), hide == nil {
            if quirks.nextPeekabooAt == nil { quirks.nextPeekabooAt = now.addingTimeInterval(random(1500...3000)) }
            if now >= quirks.nextPeekabooAt! { quirks.nextPeekabooAt = now.addingTimeInterval(random(1800...3600)); peekaboo(now: now); return false }
        }
        // the scent war: the guest's gone, so she re-marks what it rubbed
        if let x = quirks.remarkX, world.visitor == nil {
            if let m = goTo(0, x: x + (position.x <= x ? -24 : 24), id: id, map: map, now: now, dt: dt, speedK: speedK) { return m }
            quirks.remarkX = nil
            facingRight = x >= position.x
            oneShot = ("headbump", now.addingTimeInterval(1.6)); oneShotQueue = [("headbump", 1.4)]
            return false
        }
        // a chat: "mrrp?"
        if mind.isOn("talk") {
            if quirks.nextTalkAt == nil { quirks.nextTalkAt = now.addingTimeInterval(random(300...900)) }
            if now >= quirks.nextTalkAt! {
                quirks.nextTalkAt = now.addingTimeInterval(random(300...900))
                if quirks.talkUntil == nil { quirks.talkCount = 0 }
                quirks.talkUntil = now.addingTimeInterval(2.2)
                oneShot = ("mrrp", now.addingTimeInterval(0.7))
                events.append(.mrrp)
                return false
            }
        }
        if let u = quirks.talkUntil, now >= u { quirks.talkUntil = nil; quirks.talkCount = 0 }
        // your pointer resting by her head: she grooms it
        if mind.isOn("lickcursor"), let c = world.cursor, hypot(c.x - position.x, c.y - (position.y + 40)) < 55 {
            if quirks.cursorNearSince == nil { quirks.cursorNearSince = now }
            if now.timeIntervalSince(quirks.cursorNearSince!) > 2, now >= quirks.nextLickAt {
                quirks.nextLickAt = now.addingTimeInterval(180)
                facingRight = c.x >= position.x
                oneShot = ("lickcursor", now.addingTimeInterval(2.2))
                events.append(.lickedCursor(c))
                return false
            }
        } else { quirks.cursorNearSince = nil }
        // the 3 am yowl (if you're up)
        if mind.isOn("yowl"), let h = life.hour, h >= 3, h < 4, cursorStillSince.map({ now.timeIntervalSince($0) < 60 }) == true {
            let day = Calendar.current.ordinality(of: .day, in: .era, for: now) ?? 0
            if quirks.yowlDay != day {
                quirks.yowlDay = day
                oneShot = ("yowl", now.addingTimeInterval(2.2))
                life.zoomUntil = nil
                oneShotQueue = [("yowl", 1.6)]
                events.append(.yowled)
                return false
            }
        }
        // clock watching: dinner's due soon
        if world.mealSoon, mind.knows("schedule"), mind.isOn("clockwatch"), now >= quirks.nextClockAt {
            quirks.nextClockAt = now.addingTimeInterval(300)
            facingRight = true
            oneShot = ("lookup", now.addingTimeInterval(8))
            return false
        }
        // music: a bob of the head (and if it's too loud, flat ears and off she goes)
        if world.music, mind.isOn("music") {
            if world.loud {
                if quirks.nextBobAt == nil || now >= quirks.nextBobAt! {
                    quirks.nextBobAt = now.addingTimeInterval(random(60...120))
                    oneShot = ("flatears", now.addingTimeInterval(1.6))
                    return false
                }
            } else {
                if quirks.nextBobAt == nil { quirks.nextBobAt = now.addingTimeInterval(random(15...45)) }
                if now >= quirks.nextBobAt! {
                    quirks.nextBobAt = now.addingTimeInterval(random(40...110))
                    oneShot = ("headbob", now.addingTimeInterval(random(4...7)))
                    return false
                }
            }
        }
        // the moon, on a clear night
        if mind.isOn("moon"), life.night == true, life.weather == .clear, let w = world.skyWindow {
            if quirks.nextMoonAt == nil { quirks.nextMoonAt = now.addingTimeInterval(random(600...1500)) }
            if now >= quirks.nextMoonAt! {
                if quirks.moonUntil == nil { quirks.moonUntil = now.addingTimeInterval(14) }
                if now >= quirks.moonUntil! { quirks.moonUntil = nil; quirks.nextMoonAt = now.addingTimeInterval(random(900...1800)); return nil }
                if let m = goTo(0, x: w + 50, id: id, map: map, now: now, dt: dt, speedK: speedK) { return m }
                facingRight = w >= position.x
                life.anim = "lookup"
                return false
            }
        }
        // hiccups (kittens)
        if mind.stage == .kitten, mind.isOn("hiccups") {
            if quirks.nextHiccupAt == nil { quirks.nextHiccupAt = now.addingTimeInterval(random(900...2400)) }
            if now >= quirks.nextHiccupAt! {
                quirks.nextHiccupAt = now.addingTimeInterval(random(900...2400))
                oneShot = ("hiccup", now.addingTimeInterval(0.7)); oneShotQueue = [("sit", 0.9), ("hiccup", 0.7), ("sit", 1.1), ("hiccup", 0.7)]
                return false
            }
        }
        // a dramatic flop in front of you (wanting attention), toe beans in the air
        if mind.isOn("flop"), let c = world.cursor, life.engagement < 0.55, abs(c.x - position.x) < 260 {
            if quirks.nextFlopAt == nil { quirks.nextFlopAt = now.addingTimeInterval(random(600...1500)) }
            if now >= quirks.nextFlopAt! {
                quirks.nextFlopAt = now.addingTimeInterval(random(900...2000))
                facingRight = c.x >= position.x
                oneShot = ("flop", now.addingTimeInterval(1.0)); oneShotQueue = [("toebeans", 5.0)]
                events.append(.flopped)
                return false
            }
        }
        if mind.isOn("toebeans") {
            if quirks.nextToeAt == nil { quirks.nextToeAt = now.addingTimeInterval(random(1200...2600)) }
            if now >= quirks.nextToeAt! {
                quirks.nextToeAt = now.addingTimeInterval(random(1200...2600))
                oneShot = ("toebeans", now.addingTimeInterval(5))
                return false
            }
        }
        // the close button (mischief)
        if mind.isOn("closesit"), mind.trait("mischief") >= 0.4, let a = world.active, map.home(of: a.id) == a.id {
            if quirks.nextCloseSitAt == nil { quirks.nextCloseSitAt = now.addingTimeInterval(random(1200...2700)) }
            if now >= quirks.nextCloseSitAt! { quirks.closeSit = a.id; quirks.nextCloseSitAt = now.addingTimeInterval(random(1800...3600)); return false }
        }
        // shadowing your pointer (curious, a bit bored)
        if mind.isOn("shadow"), life.engagement < 0.6, mind.trait("curiosity") >= 0.35, world.cursor != nil {
            if quirks.nextShadowAt == nil { quirks.nextShadowAt = now.addingTimeInterval(random(600...1500)) }
            if now >= quirks.nextShadowAt! {
                quirks.nextShadowAt = now.addingTimeInterval(random(900...2000))
                quirks.shadowUntil = now.addingTimeInterval(random(30...60))
                quirks.lastCursor = world.cursor
                return false
            }
        }
        // a nap bridging two windows
        if mind.isOn("bridge"), let b = bridgeSpot(map: map) {
            if quirks.nextBridgeAt == nil { quirks.nextBridgeAt = now.addingTimeInterval(random(900...2400)) }
            if now >= quirks.nextBridgeAt! {
                let anchorSurface = map.home(of: b.anchor)
                if let m = goTo(anchorSurface, x: b.point.x - 30, id: id, map: map, now: now, dt: dt, speedK: speedK) { return m }
                quirks.nextBridgeAt = now.addingTimeInterval(random(1800...3600))
                place = .posed(at: b.point, anchor: b.anchor, anim: "bridge")
                position = b.point
                state = .napping; napUntil = now.addingTimeInterval(random(120...300))
                quirks.poseUntil = napUntil
                return false
            }
        }
        return nil
    }

    /// Once a frame: landings (claws), parkour, wet fur, holding a pose.
    func quirksTick(world: WorldSnapshot, map: SurfaceMap, now: Date) {
        quirks.now = now
        quirks.cursor = world.cursor
        for e in events { if case .dream(let d) = e { quirks.dreamOf = d } }
        let airborne: Bool = { switch place { case .air, .jump, .wallLeap: return true; default: return false } }()
        if quirks.wasAirborne && !airborne {
            quirks.landedAt = now
            quirks.flyClap = false
            if quirks.parkour != nil { quirks.parkour = nil }
            // long claws catch on the window when she lands
            if world.clawsLong, mind.isOn("claws"), now >= quirks.nextSnagAt, case .surface(let id, _) = place, id != 0, random(0...1) < 0.25 {
                quirks.nextSnagAt = now.addingTimeInterval(120)
                oneShot = ("snagged", now.addingTimeInterval(1.6))
                events.append(.snagged)
            }
        }
        quirks.wasAirborne = airborne
        if let w = quirks.wetUntil, now >= w { quirks.wetUntil = nil }
        if let p = quirks.poseUntil, now >= p, case .posed = place { _ = dropFromPose(now: now) }
        // parkour during zoomies: up the side of a window she's running past, and a backflip off it
        if life.zoomUntil != nil, quirks.parkour == nil, mind.isOn("parkour"), case .surface(0, _) = place, random(0...1) < 0.004 {
            let near = map.rects.values.first { r in r.minY <= map.screen.minY + 4 && r.height > 200 &&
                (abs(r.minX - position.x) < 30 || abs(r.maxX - position.x) < 30) }
            if let r = near {
                let wallX = abs(r.minX - position.x) < 30 ? r.minX - 10 : r.maxX + 10
                quirks.parkour = (now.addingTimeInterval(1.6), false)
                startJump(to: CGPoint(x: wallX, y: position.y + 170), cornerX: nil, windowID: Self.poseFloat, allowNearMiss: false)
                events.append(.parkour)
            }
        }
    }

    /// The window bridge: two window tops at the same height with a small gap between them.
    func bridgeSpot(map: SurfaceMap) -> (point: CGPoint, anchor: Int)? {
        let tops = map.surfaces.filter { $0.windowID > 0 && !SurfaceMap.isLedge($0.windowID) && !SurfaceMap.isFurniture($0.windowID) }
        for a in tops {
            for b in tops where b.windowID != a.windowID && abs(a.y - b.y) < 10 {
                let gap = b.x0 - a.x1
                if gap >= 16 && gap <= 90 { return (CGPoint(x: (a.x1 + b.x0) / 2, y: (a.y + b.y) / 2), a.windowID) }
            }
        }
        return nil
    }

    /// Posed: hanging from the notch, bridging a gap, mid-parkour. Fixed in place until it ends.
    func posedTick(at p: CGPoint, anchor: Int, map: SurfaceMap, now: Date) {
        position = p
        if anchor > 0 && map.rects[anchor] == nil { place = .air(vx: 0, vy: 0); state = .roaming }
    }

    /// Her pose, given the moment (called from animName).
    func quirkAnim(_ base: String, moving: Bool) -> String {
        // asleep: dreaming of something to chase, her legs run; at the end of a window, she drapes over it
        if base == "dream", ["mouse", "bird", "laser", "fly", "vacuum"].contains(quirks.dreamOf ?? ""), mind.isOn("sleeprun") { return "sleeprun" }
        if base == "nap", mind.isOn("draped"), case .surface(let id, _) = place, id != 0,
           let s = cachedMap?.surfaces.first(where: { $0.windowID == id }), min(position.x - s.x0, s.x1 - position.x) < 34 { return "draped" }
        if quirks.flyClap, base == "leap" || base == "fall" { return "clapjump" }
        if let p = quirks.parkour { return p.flipping || base == "fall" ? "backflip" : "wallrun" }
        if isWet && (base == "sit" || base == "rest") { return "wetsulk" }
        // your pointer right above her (and lately moving): she looks up at it
        if (base == "sit" || base == "rest"), !moving, let c = quirks.cursor, abs(c.x - position.x) < 50, c.y - position.y > 90,
           c.y - position.y < 600, cursorStillSince.map({ quirks.now.timeIntervalSince($0) < 4 }) ?? false { return "lookup" }
        if life.weather == .snow && (base == "rest" || (base == "sit" && state == .resting)) { return "tuckloaf" }
        if moving, base == "run", callTarget != nil || rubTarget != nil, life.engagement > 0.6 { return "qtailrun" }
        if isKeyboardWalking, base == "run" { return "run" }
        return base
    }
}
