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
        XCTAssertTrue(log.contains { $0.anim == "dream" })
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
        XCTAssertEqual(o.anim, "sunbathe")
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
    func testDawnAndDuskAreLivelyNightIsSleepy() {
        let b = PetBrain(position: .zero)
        func act(_ h: Double) -> Double {
            var w = WorldSnapshot(screen: screen, active: nil); w.hour = h
            _ = b.update(dt: 0, now: t0, world: w, metrics: PetMetrics())
            return b.activity()
        }
        XCTAssertGreaterThan(act(6), 1)
        XCTAssertGreaterThan(act(19), 1)
        XCTAssertLessThan(act(2), 1)
        XCTAssertLessThan(act(13), 1)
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
        let b = PetBrain(position: CGPoint(x: screen.midX, y: screen.minY), random: low)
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
}
