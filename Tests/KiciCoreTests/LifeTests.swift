import XCTest
import CoreGraphics
@testable import KiciCore

/// Rev 7: zoomies, knocking things off, dreams, sunbeam, box, feather, fetch, rhythm, visitor, favourites.
final class LifeTests: XCTestCase {
    let screen = CGRect(x: 0, y: 80, width: 1512, height: 870)
    let t0 = Date(timeIntervalSince1970: 2_000_000)
    let low: (ClosedRange<Double>) -> Double = { $0.lowerBound }

    @discardableResult
    func run(_ b: PetBrain, seconds: Double, start: Double = 0, metrics: PetMetrics = PetMetrics(),
             world: (Double) -> WorldSnapshot, until: ((BrainOutput) -> Bool)? = nil) -> (BrainOutput, [BrainOutput]) {
        var t = start
        var out = b.update(dt: 0, now: t0.addingTimeInterval(t), world: world(t), metrics: metrics)
        var log = [out]
        while t < start + seconds {
            t += 1.0 / 60
            out = b.update(dt: 1.0 / 60, now: t0.addingTimeInterval(t), world: world(t), metrics: metrics)
            log.append(out)
            if let u = until, u(out) { break }
        }
        return (out, log)
    }

    func floorWorld(_ t: Double) -> WorldSnapshot { WorldSnapshot(screen: screen, active: nil) }

    func noAutos(_ b: PetBrain) { b.zoomiesEnabled = false; b.knickEnabled = false; b.giftsEnabled = false; b.tuning.napChance = 0 }

    // 1. zoomies
    func testZoomiesSprintAboutThenGroom() {
        let b = PetBrain(position: CGPoint(x: 700, y: screen.minY), random: low)
        noAutos(b)
        run(b, seconds: 1, world: floorWorld)
        b.startZoomies(now: t0.addingTimeInterval(1))
        let (_, log) = run(b, seconds: 16, start: 1, world: floorWorld)
        XCTAssertTrue(log.contains { $0.anim == "zoom" })
        let xs = log.map(\.position.x)
        XCTAssertGreaterThan(zip(xs.dropFirst(), xs).map { abs($0 - $1) * 60 }.max() ?? 0, 800, "flat out")
        XCTAssertTrue(log.contains { $0.events.contains(.zoomiesOver) })
        XCTAssertTrue(log.contains { $0.anim == "groom" }, "as if nothing happened")
        XCTAssertTrue(log.contains { $0.engaged })
    }

    // 2. knocking things off
    func testPushesThePenOffTheEdgeLookingAtYou() {
        let w = TrackedWindow(id: 1, frame: CGRect(x: 400, y: 200, width: 500, height: 400))
        let b = PetBrain(position: CGPoint(x: 600, y: screen.minY), random: low)
        noAutos(b)
        let world: (Double) -> WorldSnapshot = { _ in WorldSnapshot(screen: self.screen, active: w) }
        run(b, seconds: 10, world: world) { $0.perchWindowID == 1 && $0.state == .resting }
        b.knockSomethingOffSoon(now: t0.addingTimeInterval(10))
        let (_, log) = run(b, seconds: 30, start: 10, world: world) { $0.events.contains(.knockedOff) }
        XCTAssertTrue(log.contains { $0.anim == "pushpaw" })
        XCTAssertTrue(log.last!.events.contains(.knockedOff))
        let (_, after) = run(b, seconds: 3, start: 40, world: world)
        XCTAssertTrue(after.contains { ($0.knick?.position.y ?? 999) < 300 }, "it fell")
    }

    func testThePropStartsNearTheEdge() {
        let w = TrackedWindow(id: 1, frame: CGRect(x: 400, y: 200, width: 600, height: 400))
        let b = PetBrain(position: CGPoint(x: 900, y: screen.minY), random: low)
        noAutos(b)
        let world: (Double) -> WorldSnapshot = { _ in WorldSnapshot(screen: self.screen, active: w) }
        let (o0, _) = run(b, seconds: 10, world: world) { $0.perchWindowID == 1 && $0.state == .resting }
        b.knockSomethingOffSoon(now: t0.addingTimeInterval(10))
        let (o, _) = run(b, seconds: 0.1, start: 10, world: world)
        let k = try! XCTUnwrap(o.knick)
        let nearer = o0.position.x - w.frame.minX < w.frame.maxX - o0.position.x ? w.frame.minX : w.frame.maxX
        XCTAssertLessThanOrEqual(abs(k.position.x - nearer), 60, "near the end nearer her")
    }

    func testFocusChangeDoesNotStopThePush() {
        let a = TrackedWindow(id: 1, frame: CGRect(x: 400, y: 200, width: 500, height: 400))
        let other = TrackedWindow(id: 2, frame: CGRect(x: 1000, y: 150, width: 400, height: 300))
        let b = PetBrain(position: CGPoint(x: 600, y: screen.minY), random: low)
        noAutos(b)
        run(b, seconds: 10, world: { _ in WorldSnapshot(screen: self.screen, active: a, windows: [a, other]) }) {
            $0.perchWindowID == 1 && $0.state == .resting }
        b.knockSomethingOffSoon(now: t0.addingTimeInterval(10))
        run(b, seconds: 1, start: 10, world: { _ in WorldSnapshot(screen: self.screen, active: a, windows: [a, other]) })
        // you switch to the other window mid-push
        let (_, log) = run(b, seconds: 20, start: 11, world: { _ in
            WorldSnapshot(screen: self.screen, active: other, windows: [other, a]) }) { $0.events.contains(.knockedOff) }
        XCTAssertTrue(log.last!.events.contains(.knockedOff), "finished the job first")
        XCTAssertTrue(log.allSatisfy { $0.perchWindowID == 1 })
    }

    func testAMouseInterruptsThePush() {
        let w = TrackedWindow(id: 1, frame: CGRect(x: 400, y: 200, width: 500, height: 400))
        let b = PetBrain(position: CGPoint(x: 600, y: screen.minY), random: low)
        noAutos(b)
        run(b, seconds: 10, world: { _ in WorldSnapshot(screen: self.screen, active: w) }) {
            $0.perchWindowID == 1 && $0.state == .resting }
        b.knockSomethingOffSoon(now: t0.addingTimeInterval(10))
        let (o1, _) = run(b, seconds: 1.5, start: 10, world: { _ in WorldSnapshot(screen: self.screen, active: w) })
        XCTAssertNotNil(o1.knick)
        let (_, log) = run(b, seconds: 2, start: 11.5, world: { _ in
            var ws = WorldSnapshot(screen: self.screen, active: w)
            ws.mice = [MouseInfo(id: 1, position: CGPoint(x: 850, y: 600), windowID: 1, visible: true)]
            return ws
        })
        XCTAssertFalse(log.suffix(60).contains { $0.anim == "pushpaw" }, "dropped it for the mouse")
        XCTAssertTrue(log.contains { $0.anim == "run" || $0.anim == "leap" })
        XCTAssertFalse(log.contains { $0.events.contains(.knockedOff) })
    }

    func testClickingThePropSavesIt() {
        let w = TrackedWindow(id: 1, frame: CGRect(x: 400, y: 200, width: 500, height: 400))
        let b = PetBrain(position: CGPoint(x: 600, y: screen.minY), random: low)
        noAutos(b)
        let world: (Double) -> WorldSnapshot = { _ in WorldSnapshot(screen: self.screen, active: w) }
        run(b, seconds: 10, world: world) { $0.perchWindowID == 1 && $0.state == .resting }
        b.knockSomethingOffSoon(now: t0.addingTimeInterval(10))
        run(b, seconds: 1, start: 10, world: world)
        b.saveKnick(now: t0.addingTimeInterval(11))
        let (o, log) = run(b, seconds: 0.5, start: 11, world: world)
        XCTAssertNil(o.knick)
        XCTAssertTrue(log.contains { $0.events.contains(.knickSaved) } || log.contains { $0.anim == "glare" })
    }

    // 3. dreams
    func testDreamsAboutWhatSheMet() {
        let b = PetBrain(position: CGPoint(x: 700, y: screen.minY), state: .napping,
                         napUntil: .distantFuture, random: low)
        noAutos(b)
        b.remember("vacuum")
        let (_, log) = run(b, seconds: 12, world: floorWorld)
        XCTAssertTrue(log.contains { $0.events.contains(.dream("vacuum")) })
        XCTAssertTrue(log.contains { $0.anim == "dream" || $0.anim == "sleeprun" })
    }

    // 4. sunbeam
    func testNapsInTheSunbeam() {
        let b = PetBrain(position: CGPoint(x: 200, y: screen.minY), random: low)
        b.zoomiesEnabled = false; b.knickEnabled = false; b.giftsEnabled = false
        b.tuning.napChance = 1
        b.tuning.wanderEvery = 1000...1000          // (each wander resets the nap timer)
        let (o, _) = run(b, seconds: 120, world: { _ in
            var w = WorldSnapshot(screen: self.screen, active: nil)
            w.sunbeam = 1000...1200
            return w
        }) { $0.state == .napping }
        XCTAssertEqual(o.state, .napping)
        XCTAssertTrue(["sunbathe", "paweyes"].contains(o.anim), "belly up, or a paw over her eyes (rev 15)")
        XCTAssertTrue((1000...1200).contains(o.position.x))
    }

    // 5. the box
    func testHopsInTheBoxAndAmbushesAMouse() {
        let b = PetBrain(position: CGPoint(x: 200, y: screen.minY), random: low)
        noAutos(b)
        var mouse = false
        let world: (Double) -> WorldSnapshot = { _ in
            var w = WorldSnapshot(screen: self.screen, active: nil)
            w.box = 800; w.boxRim = 40
            if mouse { w.mice = [MouseInfo(id: 1, position: CGPoint(x: 1000, y: self.screen.minY), windowID: 0, visible: true)] }
            return w
        }
        let (o, _) = run(b, seconds: 10, world: world) { $0.clipBelow != nil }
        XCTAssertEqual(o.clipBelow, screen.minY + 40, "sitting in it, peeking over the rim")
        XCTAssertEqual(o.position.x, 800, accuracy: 2)
        let (o2, _) = run(b, seconds: 0.2, start: 9.8, world: world)
        XCTAssertEqual(o2.position.y, screen.minY, accuracy: 1, "a 40 pt rim needs no lift")
        mouse = true
        let (_, log) = run(b, seconds: 1, start: 10, world: world)
        XCTAssertTrue(log.contains { $0.anim == "leap" }, "ambush")
    }

    // 6. feather
    func testSwatsTheFeatherAndGrabsItWhenStill() {
        let b = PetBrain(position: CGPoint(x: 600, y: screen.minY), random: low)
        noAutos(b)
        let (_, swat) = run(b, seconds: 3, world: { t in
            var w = WorldSnapshot(screen: self.screen, active: nil)
            w.feather = CGPoint(x: 640 + 20 * sin(t * 9), y: self.screen.minY + 90)     // dangling, moving
            return w
        })
        XCTAssertTrue(swat.contains { $0.anim == "swat" })
        let (_, grab) = run(b, seconds: 3, start: 3, world: { _ in
            var w = WorldSnapshot(screen: self.screen, active: nil)
            w.feather = CGPoint(x: 640, y: self.screen.minY + 90)                        // held still
            return w
        })
        XCTAssertTrue(grab.contains { $0.events.contains(.featherCaught) })
    }

    // 7. fetch
    func testFetchesTheToyBackToYou() {
        let b = PetBrain(position: CGPoint(x: 300, y: screen.minY), random: low)
        noAutos(b)
        let cursor = CGPoint(x: 300, y: screen.minY + 60)
        let world: (Double) -> WorldSnapshot = { _ in WorldSnapshot(screen: self.screen, active: nil, cursor: cursor) }
        run(b, seconds: 1, world: world)
        b.giveToy(now: t0.addingTimeInterval(1))
        b.holdToy(at: cursor, now: t0.addingTimeInterval(1))
        b.throwToy(velocity: CGVector(dx: 900, dy: 300), now: t0.addingTimeInterval(1))
        let (o, log) = run(b, seconds: 15, start: 1, world: world) { $0.events.contains(.fetched) }
        XCTAssertTrue(log.contains { $0.anim == "carry" }, "carried it back")
        XCTAssertTrue(o.events.contains(.fetched))
        XCTAssertEqual(o.position.x, cursor.x, accuracy: 40)
        XCTAssertNotNil(o.toy, "dropped at your feet")
    }

    // 8. rhythm + breakfast
    func testNightAndBadWeatherAreForSleepingKittensNeverStop() {
        let b = PetBrain(position: .zero)
        func act(night: Bool, _ w: WorldClock.Weather, stage: Int? = nil) -> Double {
            var world = WorldSnapshot(screen: screen, active: nil); world.night = night; world.weather = w
            b.mind.ageOverride = stage
            _ = b.update(dt: 0, now: t0, world: world, metrics: PetMetrics())
            return b.activity()
        }
        let day = act(night: false, .clear, stage: 10)
        XCTAssertLessThan(act(night: true, .clear, stage: 10), day)
        XCTAssertLessThan(act(night: false, .rain, stage: 10), day)
        XCTAssertGreaterThan(act(night: false, .clear, stage: 0), day, "a kitten")
        XCTAssertLessThan(act(night: false, .clear, stage: 40), day, "an old cat")
    }

    func testBreakfastBeggingUntilFed() {
        let b = PetBrain(position: CGPoint(x: 200, y: screen.minY), random: low)
        noAutos(b)
        let c = CGPoint(x: 900, y: screen.minY + 40)
        let world: (Double) -> WorldSnapshot = { _ in WorldSnapshot(screen: self.screen, active: nil, cursor: c) }
        run(b, seconds: 0.5, world: world)
        b.breakfast(at: c, now: t0.addingTimeInterval(0.5))
        let (o, _) = run(b, seconds: 10, start: 0.5, world: world) { $0.anim == "beg" }
        XCTAssertEqual(o.anim, "beg")
        XCTAssertEqual(o.position.x, c.x, accuracy: 30)
        b.fedNow()
        let (o2, _) = run(b, seconds: 0.5, start: 11, world: world)
        XCTAssertNotEqual(o2.anim, "beg")
    }

    // 9. the visitor
    func testStrangerGetsHissedAndBolts() {
        var rng = SeededRandom(seed: 2)
        let vis = VisitorDirector(random: { rng.next(in: $0) })
        // (the highest roll: this is the one quarrel in ten that doesn't fizzle out)
        let b = PetBrain(position: CGPoint(x: screen.midX, y: screen.minY), random: { $0 == 0...1 ? 0.999 : $0.lowerBound })
        noAutos(b)
        vis.spawnSoon()
        var t = 0.0, hissed = false, fled = false, last: BrainOutput?
        while t < 90 {
            t += 1.0 / 60
            let now = t0.addingTimeInterval(t)
            let o0 = last
            let v = vis.update(dt: 1.0 / 60, now: now, screen: screen, kici: o0?.position ?? .zero, kiciOnFloor: true,
                               kiciAnim: o0?.anim ?? "", friendship: 0)
            var w = WorldSnapshot(screen: screen, active: nil); w.visitor = v.info; w.friendship = 0
            let o = b.update(dt: 1.0 / 60, now: now, world: w, metrics: PetMetrics())
            if o.anim == "hiss" { hissed = true }
            if v.events.contains(where: { if case .left(_, _, true) = $0 { return true }; return false }) { fled = true; break }
            last = o
        }
        XCTAssertTrue(hissed, "she puffed up and hissed")
        XCTAssertTrue(fled, "it hissed back and bolted")
    }

    func testFriendsHeadbumpAndGroom() {
        var rng = SeededRandom(seed: 5)
        let vis = VisitorDirector(random: { rng.next(in: $0) })
        let b = PetBrain(position: CGPoint(x: screen.midX, y: screen.minY), random: low)
        noAutos(b)
        vis.spawnSoon()
        var t = 0.0, bumped = false, groomed = false, visitorBumped = false, last: BrainOutput?
        while t < 60 && !(bumped && groomed) {
            t += 1.0 / 60
            let now = t0.addingTimeInterval(t)
            let v = vis.update(dt: 1.0 / 60, now: now, screen: screen, kici: last?.position ?? .zero, kiciOnFloor: true,
                               kiciAnim: last?.anim ?? "", friendship: 0.9)
            var w = WorldSnapshot(screen: screen, active: nil); w.visitor = v.info; w.friendship = 0.9
            let o = b.update(dt: 1.0 / 60, now: now, world: w, metrics: PetMetrics())
            if o.anim == "headbump" { bumped = true }
            if o.anim == "groom" && bumped { groomed = true }
            if v.draw?.anim == "headbump" { visitorBumped = true }
            last = o
        }
        XCTAssertTrue(bumped)
        XCTAssertTrue(groomed)
        XCTAssertTrue(visitorBumped, "it bumped back")
    }

    // 10. favourites
    func testWishesForHerFavouriteToyWhenABitBored() {
        let b = PetBrain(position: CGPoint(x: 600, y: screen.minY), random: low)
        noAutos(b)
        var m = PetMetrics(); m.engagement = 0.35
        let (_, log) = run(b, seconds: 620, metrics: m, world: { _ in
            var w = WorldSnapshot(screen: self.screen, active: nil); w.favouriteToy = "laser"; return w
        }) { $0.events.contains(.wish("laser")) }
        XCTAssertTrue(log.last!.events.contains(.wish("laser")))
    }

    func testNapsOnHerFavouriteAppsWindow() {
        let active = TrackedWindow(id: 1, frame: CGRect(x: 100, y: 200, width: 400, height: 300))
        let fav = TrackedWindow(id: 2, frame: CGRect(x: 900, y: 150, width: 500, height: 400))
        let b = PetBrain(position: CGPoint(x: 300, y: screen.minY), random: { r in r == 0...1 ? 0.3 : r.lowerBound })
        b.zoomiesEnabled = false; b.knickEnabled = false; b.giftsEnabled = false
        b.tuning.napChance = 1
        let (o, _) = run(b, seconds: 90, world: { _ in
            var w = WorldSnapshot(screen: self.screen, active: active, windows: [active, fav])
            w.favouriteWindowID = 2
            return w
        }) { $0.state == .napping }
        XCTAssertEqual(o.state, .napping)
        XCTAssertEqual(o.perchWindowID, 2)
    }

    // rev 8: the ball
    func testBatsTheBallAboutAndChasesIt() {
        // (a big first swat can send it straight off the screen: some sessions are short)
        var best: [BrainOutput] = [], bestBats = 0
        for seed in UInt64(1)...6 {
            var rng = SeededRandom(seed: seed)
            let b = PetBrain(position: CGPoint(x: 700, y: screen.minY), random: { rng.next(in: $0) })
            noAutos(b)
            run(b, seconds: 0.5, world: floorWorld)
            b.giveBall(now: t0.addingTimeInterval(0.5))
            let (_, log) = run(b, seconds: 30, start: 0.5, world: floorWorld)
            let n = log.filter { $0.events.contains(.ballBatted) }.count
            if n > bestBats { bestBats = n; best = log }
        }
        let log = best
        XCTAssertGreaterThanOrEqual(bestBats, 2, "batted it about")
        XCTAssertTrue(log.contains { $0.anim == "bat" })
        let xs = log.compactMap { $0.ball?.position.x }
        XCTAssertGreaterThan((xs.max() ?? 0) - (xs.min() ?? 0), 100, "it rolled")
        XCTAssertTrue(log.contains { $0.engaged })
    }

    func testTheBallYouThrowOffTheScreenIsPutAway() {
        let b = PetBrain(position: CGPoint(x: 300, y: screen.minY), random: low)
        noAutos(b)
        let c = CGPoint(x: 300, y: screen.minY + 40)
        let world: (Double) -> WorldSnapshot = { _ in WorldSnapshot(screen: self.screen, active: nil, cursor: c) }
        run(b, seconds: 0.5, world: world)
        b.giveBall(now: t0.addingTimeInterval(0.5))
        b.holdBall(at: CGPoint(x: 20, y: screen.minY + 40))                     // (let go right at the edge)
        b.throwBall(velocity: CGVector(dx: -1800, dy: 100), now: t0.addingTimeInterval(0.5))
        // (rev 20, Scott: tossing a toy off the screen puts it back in her inventory; when she bats it off
        // herself, it's lost and she goes looking)
        let (o, log) = run(b, seconds: 4, start: 0.5, world: world) { $0.events.contains(.ballPutAway) }
        XCTAssertTrue(o.events.contains(.ballPutAway))
        XCTAssertNil(o.ball, "put away")
        XCTAssertFalse(log.contains { $0.events.contains(.ballLost) })
    }

    func testTheBallRollsOffAWindowAndBounces() {
        let w = TrackedWindow(id: 1, frame: CGRect(x: 400, y: 200, width: 300, height: 300))
        let b = PetBrain(position: CGPoint(x: 550, y: screen.minY), random: low)
        noAutos(b)
        let world: (Double) -> WorldSnapshot = { _ in WorldSnapshot(screen: self.screen, active: nil, windows: [w]) }
        run(b, seconds: 0.5, world: world)
        b.giveBall(now: t0.addingTimeInterval(0.5))
        b.holdBall(at: CGPoint(x: 650, y: 560))
        b.throwBall(velocity: CGVector(dx: 60, dy: 0), now: t0.addingTimeInterval(0.5))
        let (_, log) = run(b, seconds: 6, start: 0.5, world: world)
        let ys = log.compactMap { $0.ball?.position.y }
        XCTAssertTrue(ys.contains { abs($0 - 500) < 1 }, "landed on the window top")
        let onTop = ys.firstIndex { abs($0 - 500) < 1 } ?? ys.count
        XCTAssertTrue(ys[onTop...].contains { abs($0 - screen.minY) < 1 }, "rolled off the end down to the floor")
    }

    // rev 8: the scratching post
    func testScratchesThePostWhenCalled() {
        let b = PetBrain(position: CGPoint(x: 300, y: screen.minY), random: low)
        noAutos(b)
        let world: (Double) -> WorldSnapshot = { _ in var w = WorldSnapshot(screen: self.screen, active: nil); w.post = 900; return w }
        run(b, seconds: 0.5, world: world)
        b.scratchPost(now: t0.addingTimeInterval(0.5))
        let (o, _) = run(b, seconds: 10, start: 0.5, world: world) { $0.anim == "scratchpost" }
        XCTAssertEqual(o.anim, "scratchpost")
        XCTAssertEqual(o.position.x, 900 - PetBrain.postGap, accuracy: 4, "in front of it")
        XCTAssertTrue(o.facingRight)
        let (_, log) = run(b, seconds: 9, start: 11, world: world)
        XCTAssertTrue(log.contains { $0.events.contains(.scratched) })
    }

    func testOftenScratchesAfterANap() {
        let b = PetBrain(position: CGPoint(x: 300, y: screen.minY), state: .napping, napUntil: .distantFuture,
                         random: { r in r == 0...1 ? 0.2 : r.lowerBound })
        noAutos(b)
        let world: (Double) -> WorldSnapshot = { _ in var w = WorldSnapshot(screen: self.screen, active: nil); w.post = 900; return w }
        run(b, seconds: 1, world: world)
        b.wake(now: t0.addingTimeInterval(1))
        let (_, log) = run(b, seconds: 10, start: 1, world: world)
        XCTAssertTrue(log.contains { $0.anim == "scratchpost" })
    }

    func testAStillBallLetsTheAppIdle() {
        var rng = SeededRandom(seed: 11)
        let b = PetBrain(position: CGPoint(x: 700, y: screen.minY), random: { rng.next(in: $0) })
        noAutos(b)
        run(b, seconds: 0.5, world: floorWorld)
        b.giveBall(now: t0.addingTimeInterval(0.5))
        let (_, log) = run(b, seconds: 12, start: 0.5, world: floorWorld)
        XCTAssertTrue(log.contains { $0.ball?.moving == true }, "rolling after a bat")
        XCTAssertTrue(log.contains { $0.ball?.moving == false }, "lying still between bats")
        if log.last?.ball == nil { b.giveBall(now: t0.addingTimeInterval(12.6)) }     // it rolled off the screen
        b.holdBall(at: CGPoint(x: 700, y: 300))
        let (o2, _) = run(b, seconds: 0.1, start: 13, world: floorWorld)
        XCTAssertEqual(o2.ball?.moving, true, "in your hand")
    }

    func testZoomiesNeverRunOnTheSpotInACorner() {
        // lowest rolls: she picks the floor target right by the left edge
        let b = PetBrain(position: CGPoint(x: 400, y: screen.minY), random: low)
        noAutos(b)
        run(b, seconds: 0.5, world: floorWorld)
        b.startZoomies(now: t0.addingTimeInterval(0.5))
        let (_, log) = run(b, seconds: 9, start: 0.5, world: floorWorld)
        var stuck = 0, worst = 0
        for (a, b2) in zip(log, log.dropFirst()) {
            if ["zoom", "run"].contains(b2.anim) && abs(b2.position.x - a.position.x) < 0.01 { stuck += 1 } else { stuck = 0 }
            worst = max(worst, stuck)
        }
        XCTAssertLessThan(worst, 20, "ran on the spot for \(worst) frames")
    }

    // rev 11: guests
    func testMostQuarrelsFizzleOut() {
        var rng = SeededRandom(seed: 2)
        let vis = VisitorDirector(random: { rng.next(in: $0) })
        let b = PetBrain(position: CGPoint(x: screen.midX, y: screen.minY), random: low)     // low roll: it defuses
        noAutos(b)
        vis.spawnSoon()
        var t = 0.0, anims: [String] = [], guestLookedAway = false, hissed = false, last: BrainOutput?
        while t < 40 {
            t += 1.0 / 60
            let now = t0.addingTimeInterval(t)
            let v = vis.update(dt: 1.0 / 60, now: now, screen: screen, kici: last?.position ?? .zero, kiciOnFloor: true,
                               kiciAnim: last?.anim ?? "", friendship: 0)
            var w = WorldSnapshot(screen: screen, active: nil); w.visitor = v.info; w.friendship = 0
            let o = b.update(dt: 1.0 / 60, now: now, world: w, metrics: PetMetrics())
            if anims.last != o.anim { anims.append(o.anim) }
            if o.anim == "hiss" { hissed = true }
            if v.draw?.anim == "lookaway" { guestLookedAway = true }
            last = o
        }
        XCTAssertFalse(hissed)
        XCTAssertTrue(anims.contains("lookaway") && anims.contains("groom"), "stare, look away, wash: \(anims)")
        XCTAssertTrue(guestLookedAway, "and so did the guest")
    }

    func guestRun(_ name: String, friendship: Double, seconds: Double = 60, boldness: Double = 0.5,
                  setup: (inout GuestWorld) -> Void = { _ in },
                  each: (BrainOutput, VisitorOutput?, [VisitorEvent]) -> Void) {
        var rng = SeededRandom(seed: 7)
        let vis = VisitorDirector(random: { rng.next(in: $0) })
        let b = PetBrain(position: CGPoint(x: screen.midX, y: screen.minY), random: low)
        noAutos(b)
        b.mind.setTrait("boldness", boldness)
        vis.spawnSoon(GuestCat.named(name)!)
        var t = 0.0, last: BrainOutput?
        while t < seconds {
            t += 1.0 / 60
            let now = t0.addingTimeInterval(t)
            var gw = GuestWorld(screen: screen)
            gw.kici = last?.position ?? CGPoint(x: screen.midX, y: screen.minY)
            gw.kiciOnFloor = (last?.position.y ?? screen.minY) < screen.minY + 4
            gw.kiciAnim = last?.anim ?? ""; gw.friendship = friendship
            setup(&gw)
            let v = vis.update(dt: 1.0 / 60, now: now, world: gw)
            var w = WorldSnapshot(screen: screen, active: nil); w.visitor = v.info; w.friendship = friendship
            let o = b.update(dt: 1.0 / 60, now: now, world: w, metrics: PetMetrics())
            each(o, v.draw, v.events)
            last = o
        }
    }

    func testTheWolferEmptiesHerBowlAndBringsItBackUp() {
        var ate = false, sick = false
        guestRun("Blueberry", friendship: 0.5, setup: { $0.bowl = 400; $0.bowlFull = true }) { _, _, ev in
            if ev.contains(.ateBowl) { ate = true }
            if ev.contains(where: { if case .vomited = $0 { return true }; return false }) { sick = true }
        }
        XCTAssertTrue(ate); XCTAssertTrue(sick)
    }

    func testTheSultanTakesHerSpotUnlessShesBold() {
        var moved = false, staredBack = false
        var x0: CGFloat?
        guestRun("Barney", friendship: 0.5, boldness: 0.3) { o, d, _ in
            if d?.anim == "stare" { if x0 == nil { x0 = o.position.x } else if abs(o.position.x - x0!) > 150 { moved = true } }
        }
        XCTAssertTrue(moved, "gave up her spot")
        guestRun("Barney", friendship: 0.5, boldness: 0.9) { o, d, _ in if d?.anim == "stare" && o.anim == "stare" { staredBack = true } }
        XCTAssertTrue(staredBack, "a bold cat stares back")
    }

    func testTheTattlerPointsOutTheTray() {
        var tattled = false
        guestRun("Betsy", friendship: 0.5, setup: { $0.tray = 1200; $0.trayDirty = true; $0.cursor = CGPoint(x: 300, y: 300) }) { _, _, ev in
            if ev.contains(.tattled) { tattled = true }
        }
        XCTAssertTrue(tattled)
    }

    func testANewGuestOnlyPeeksFromTheEdge() {
        var furthestIn: CGFloat = 0
        guestRun("Morgan", friendship: 0, seconds: 30) { _, d, _ in
            if let x = d?.position.x { furthestIn = max(furthestIn, min(x - self.screen.minX, self.screen.maxX - x)) }
        }
        XCTAssertLessThan(furthestIn, 140, "stayed at the edge on a first visit")
    }

    // rev 13: the rest of the book list
    func testAFriendlyMouseAtHerDishIsLeftAlone() {
        let b = PetBrain(position: CGPoint(x: 300, y: screen.minY), random: low)
        noAutos(b)
        let (_, log) = run(b, seconds: 3, world: { _ in
            var w = self.floorWorld(0)
            w.mice = [MouseInfo(id: 1, position: CGPoint(x: 360, y: self.screen.minY), windowID: 0, visible: true, friendly: true)]
            return w
        })
        XCTAssertFalse(log.contains { $0.anim == "leap" || $0.anim == "run" }, "no chase")
    }

    func testTheDishMouseDoesntRunFromHer() {
        let d = MouseDirector(random: { $0.lowerBound })
        d.shareDish(x: 400, now: t0)
        var t = 0.0, sawStartle = false, visible = false
        while t < 8 {
            t += 1.0 / 60
            let r = d.update(dt: 1.0 / 60, now: t0.addingTimeInterval(t), world: floorWorld(0),
                             kici: CGPoint(x: 380, y: screen.minY), kiciAirborne: false, enabled: false)
            if r.events.contains(where: { if case .startled = $0 { return true }; return false }) { sawStartle = true }
            if r.seen.contains(where: { $0.visible && $0.friendly }) { visible = true }
        }
        XCTAssertTrue(visible); XCTAssertFalse(sawStartle)
    }

    func testNoHuntingFromAWindowsBottomEdge() {
        let w = TrackedWindow(id: 7, frame: CGRect(x: 300, y: 200, width: 800, height: 720))      // top doesn't fit: home is the ledge
        let b = PetBrain(position: CGPoint(x: 100, y: screen.minY), random: low)
        noAutos(b)
        let (_, log) = run(b, seconds: 70, world: { _ in WorldSnapshot(screen: self.screen, active: w, cursor: CGPoint(x: 700, y: 400)) })
        XCTAssertFalse(log.contains { $0.hunting }, "the window above isn't sky to pounce into")
    }

    func testAKittenShowsOffWithAnAudience() {
        let b = PetBrain(position: CGPoint(x: 400, y: screen.minY), random: low)
        noAutos(b)
        b.mind.ageOverride = 0
        let (_, log) = run(b, seconds: 60, world: { _ in WorldSnapshot(screen: self.screen, active: nil, cursor: CGPoint(x: 300, y: 200)) })
        XCTAssertTrue(log.contains { $0.events.contains(.showedOff) })
    }

    func guestDuet(_ friendship: Double, seconds: Double, seed: UInt64 = 3, setup: (inout GuestWorld, PetBrain) -> Void,
                   world: (inout WorldSnapshot) -> Void = { _ in },
                   each: (BrainOutput, VisitorOutput?, VisitorInfo?, [VisitorEvent], PetBrain) -> Void) {
        var rng = SeededRandom(seed: seed)
        let vis = VisitorDirector(random: { rng.next(in: $0) })
        let b = PetBrain(position: CGPoint(x: screen.midX, y: screen.minY), random: low)
        noAutos(b)
        vis.spawnSoon(GuestCat.named("Caroline")!, friendship: friendship)
        var t = 0.0, last: BrainOutput?
        while t < seconds {
            t += 1.0 / 60
            let now = t0.addingTimeInterval(t)
            var gw = GuestWorld(screen: screen)
            gw.kici = last?.position ?? CGPoint(x: screen.midX, y: screen.minY)
            gw.kiciOnFloor = true; gw.kiciAnim = last?.anim ?? ""; gw.friendship = friendship
            setup(&gw, b)
            let v = vis.update(dt: 1.0 / 60, now: now, world: gw)
            var w = WorldSnapshot(screen: screen, active: nil); w.visitor = v.info; w.friendship = friendship
            world(&w)
            let o = b.update(dt: 1.0 / 60, now: now, world: w, metrics: PetMetrics())
            each(o, v.draw, v.info, v.events, b)
            last = o
        }
    }

    func testAGuestTakesTheBoxWhenItsFree() {
        // (whether a guest fancies a spot is a roll: some of several visits should take it)
        var inBox = 0
        for seed in UInt64(1)...8 {
            var took = false
            guestDuet(0.5, seconds: 40, seed: seed, setup: { gw, _ in gw.box = 300 }) { _, d, i, _, _ in
                if i?.inBox == true, d?.clipBelow != nil { took = true }
            }
            if took { inBox += 1 }
        }
        XCTAssertGreaterThan(inBox, 0)
    }

    func testAFriendAsksBeforeSharingTheSunbeam() {
        var asked = false, lay = false
        let b0 = PetBrain(position: .zero)
        _ = b0
        guestDuet(0.9, seconds: 40, setup: { gw, _ in
            gw.sunbeam = 600...800; gw.kiciSunbathing = true; gw.kici = CGPoint(x: 700, y: self.screen.minY)
            gw.shareAllowed = asked ? true : nil
        }) { _, d, _, ev, _ in
            if ev.contains(.askedToShare) { asked = true }
            if asked && d?.anim == "sprawl" { lay = true }
        }
        XCTAssertTrue(asked, "a nose touch first")
        XCTAssertTrue(lay, "then lies down in the sun next to her")
    }

    func testTheBagGameWithAFriend() {
        var hid = false, pounced = false, swapped = false, over = false
        guestDuet(0.9, seconds: 60, setup: { gw, b in gw.bag = 400; gw.kiciInBag = b.isInBag },
                  world: { w in w.bag = 400 }) { o, d, _, ev, b in
            if d?.hidden == true { hid = true }
            if hid && o.anim == "leap" { pounced = true }
            if ev.contains(.bagTurn) { swapped = true; b.bagTurn(now: Date.distantPast) }
            if ev.contains(.bagGameOver) { over = true }
        }
        XCTAssertTrue(hid, "the guest hid in the bag")
        XCTAssertTrue(pounced, "she pounced on it")
        XCTAssertTrue(swapped, "then it was her turn")
        XCTAssertTrue(over, "and it ended by mutual consent")
    }

    func testZoomiesDontTurnOnTheSpotAtAWall() {
        // the stuck.log case: floor only, she reaches the wall, and the next pick is the same wall
        for seed in UInt64(1)...6 {
            var rng = SeededRandom(seed: seed)
            let b = PetBrain(position: CGPoint(x: 600, y: screen.minY), random: { r in
                r == 0...1 ? (rng.next(in: 0...1) < 0.5 ? 0.3 : 0.1) : rng.next(in: r) })      // walls, mostly the left one
            noAutos(b)
            run(b, seconds: 0.5, world: floorWorld)
            b.startZoomies(now: t0.addingTimeInterval(0.5))
            let (_, log) = run(b, seconds: 9, start: 0.5, world: floorWorld)
            var flips = 0, worst = 0
            for (a, c) in zip(log, log.dropFirst()) {
                if a.facingRight != c.facingRight && abs(a.position.x - c.position.x) < 3 { flips += 1 } else { flips = 0 }
                worst = max(worst, flips)
            }
            XCTAssertLessThan(worst, 2, "seed \(seed): turned round on the spot \(worst) frames running")
            XCTAssertFalse(log.contains { $0.events.contains(where: { if case .unstuck = $0 { return true }; return false }) },
                           "the safety net shouldn't be needed")
        }
    }
}
