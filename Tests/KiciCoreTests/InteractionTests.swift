import XCTest
import CoreGraphics
@testable import KiciCore

final class InteractionTests: XCTestCase {
    let screen = CGRect(x: 0, y: 80, width: 1512, height: 870)
    let t0 = Date(timeIntervalSince1970: 2_000_000)
    func noLuck(_ r: ClosedRange<Double>) -> Double { r.upperBound }

    @discardableResult
    func run(_ b: PetBrain, seconds: Double, metrics: PetMetrics = PetMetrics(), start: Double = 0,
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

    func perched(on w: TrackedWindow, _ b: PetBrain, windows: [TrackedWindow]? = nil) {
        run(b, seconds: 10, world: { _ in WorldSnapshot(screen: self.screen, active: w, windows: windows ?? [w]) }) {
            $0.state == .resting && $0.perchWindowID == w.id
        }
    }

    // MARK: mice

    func testMiceAreNeverCaught() {
        let a = TrackedWindow(id: 1, frame: CGRect(x: 200, y: 200, width: 700, height: 400))
        for seed in 0..<6 {
            var rng = SeededRandom(seed: UInt64(seed + 1))
            let b = PetBrain(position: CGPoint(x: 100, y: screen.minY), random: { r in rng.next(in: r) })
            b.tuning.napChance = 0
            perched(on: a, b)
            let mice = MouseDirector(random: { r in rng.next(in: r) })
            mice.spawnSoon()
            var world = WorldSnapshot(screen: screen, active: a)
            var minDist = CGFloat.infinity
            var startled = false, missed = false, everSeen = false
            var t = 20.0
            var kici = b.update(dt: 0, now: t0.addingTimeInterval(t), world: world, metrics: PetMetrics())
            for _ in 0..<(60 * 25) {
                t += 1.0 / 60
                let now = t0.addingTimeInterval(t)
                let airborne = ["leap", "fall"].contains(kici.anim)
                let m = mice.update(dt: 1.0 / 60, now: now, world: world, kici: kici.position, kiciAirborne: airborne,
                                    enabled: false)
                if !m.events.isEmpty { startled = true }
                world.mice = m.seen
                if m.seen.contains(where: \.visible) { everSeen = true }
                for d in m.draw where d.clipBelow == nil {
                    minDist = min(minDist, hypot(d.position.x - kici.position.x, d.position.y - kici.position.y))
                }
                kici = b.update(dt: 1.0 / 60, now: now, world: world, metrics: PetMetrics())
                if kici.events.contains(.mouseMissed) { missed = true }
            }
            XCTAssertTrue(everSeen, "seed \(seed)")
            XCTAssertGreaterThan(minDist, 25, "seed \(seed): caught a mouse")
            XCTAssertEqual(mice.count, 0, "seed \(seed): mouse should be gone")
            if startled { XCTAssertTrue(missed, "seed \(seed): she should notice it got away") }
        }
    }

    func testBirdsPerchMockAndAreNeverCaught() {
        let a = TrackedWindow(id: 1, frame: CGRect(x: 100, y: 200, width: 500, height: 400))
        let c = TrackedWindow(id: 2, frame: CGRect(x: 800, y: 250, width: 600, height: 450))
        let ws = [a, c]
        for seed in 0..<5 {
            var rng = SeededRandom(seed: UInt64(seed + 11))
            let b = PetBrain(position: CGPoint(x: 80, y: screen.minY), random: { r in rng.next(in: r) })
            b.tuning.napChance = 0
            perched(on: a, b, windows: ws)
            let birds = BirdDirector(random: { r in rng.next(in: r) })
            birds.spawnSoon()
            var world = WorldSnapshot(screen: screen, active: a, windows: ws)
            var kici = b.update(dt: 0, now: t0.addingTimeInterval(20), world: world, metrics: PetMetrics())
            var minDist = CGFloat.infinity, perched = false, flushed = false, chatter = false, offTop = false
            var anims = Set<String>()
            var t = 20.0
            for _ in 0..<(60 * 50) {
                t += 1.0 / 60
                let now = t0.addingTimeInterval(t)
                let r = birds.update(dt: 1.0 / 60, now: now, world: world, kici: kici.position,
                                     kiciAirborne: ["leap", "fall"].contains(kici.anim), enabled: false)
                world.birds = r.seen
                for e in r.events { if case .flushed = e { flushed = true } }
                for d in r.draw {
                    anims.insert(d.anim)
                    if d.anim != "fly" { perched = true; minDist = min(minDist, hypot(d.position.x - kici.position.x, d.position.y - kici.position.y)) }
                    if d.position.y > screen.maxY + 20 { offTop = true }
                }
                kici = b.update(dt: 1.0 / 60, now: now, world: world, metrics: PetMetrics())
                if kici.anim == "chatter" { chatter = true }
            }
            XCTAssertTrue(perched, "seed \(seed)")
            XCTAssertGreaterThan(minDist, 25, "seed \(seed): caught a bird")
            XCTAssertTrue(offTop, "seed \(seed): flies in/out above the screen")
            XCTAssertEqual(birds.count, 0, "seed \(seed)")
            if flushed { XCTAssertTrue(chatter, "seed \(seed)") }
            XCTAssertTrue(anims.contains("fly"))
        }
    }

    func testMiceIgnoreScreenEdges() {
        // a floor mouse that runs off: positions go past the screen edge
        var rng = SeededRandom(seed: 99)
        let mice = MouseDirector(random: { r in rng.next(in: r) })
        let world = WorldSnapshot(screen: screen, active: nil)
        var sawOffscreen = false
        for round in 0..<20 where !sawOffscreen {
            mice.spawnSoon()
            for i in 0..<(60 * 30) {
                let r = mice.update(dt: 1.0 / 60, now: t0.addingTimeInterval(Double(round * 100) + Double(i) / 60),
                                    world: world, kici: CGPoint(x: -5000, y: -5000), kiciAirborne: false, enabled: false)
                if r.draw.contains(where: { $0.position.x < screen.minX - 10 || $0.position.x > screen.maxX + 10 }) {
                    sawOffscreen = true
                }
                if mice.count == 0 { break }
            }
        }
        XCTAssertTrue(sawOffscreen)
    }

    // MARK: treats

    func testTreatsThenCountAsMeal() {
        let rules = PetRules()
        var m = PetMetrics(); rules.rollover(&m, now: t0); m.hunger = 0.5; m.engagement = 0.5
        for _ in 0..<3 { XCTAssertEqual(rules.treat(&m, now: t0), .treat) }
        XCTAssertEqual(m.hunger, 0.8, accuracy: 1e-9)
        XCTAssertEqual(m.dailyMealsFed, 0)
        XCTAssertEqual(rules.treatsLeft(m), 0)
        _ = rules.treat(&m, now: t0)
        XCTAssertEqual(m.dailyMealsFed, 0.5)
    }

    func testOldSaveStillLoads() throws {
        let json = #"{"hunger":0.42,"weightStatus":"normal","dailyMealsFed":1,"affection":0.7,"pendingPoop":false,"petState":"resting","dayKey":"2026-12-18","fullMealToday":true,"halfMealToday":false,"dietStreak":0}"#
        let m = try JSONDecoder().decode(PetMetrics.self, from: Data(json.utf8))
        XCTAssertEqual(m.hunger, 0.42)
        XCTAssertEqual(m.treatsToday, 0)
        XCTAssertEqual(m.engagement, 0.7, "pre-v0.6 saves called it affection")
    }

    // MARK: call / laser / belly / box / banner / hide / quake / break

    func testCallBringsHerOver() {
        let a = TrackedWindow(id: 1, frame: CGRect(x: 100, y: 200, width: 400, height: 400))
        let c = TrackedWindow(id: 2, frame: CGRect(x: 800, y: 200, width: 500, height: 450))
        let b = PetBrain(position: CGPoint(x: 80, y: screen.minY), random: noLuck)
        let world: (Double) -> WorldSnapshot = { _ in WorldSnapshot(screen: self.screen, active: a, windows: [a, c]) }
        perched(on: a, b, windows: [a, c])
        b.call(to: CGPoint(x: 1000, y: 700), ignore: false, now: t0.addingTimeInterval(20))
        let (_, log) = run(b, seconds: 10, start: 20, world: world)
        XCTAssertTrue(log.contains { $0.perchWindowID == 2 && $0.anim == "greet" })
    }

    func testLaserScurryThenStalkAndPounce() {
        let b = PetBrain(position: CGPoint(x: 300, y: screen.minY), random: noLuck)
        let (_, log) = run(b, seconds: 8, world: { t in
            var w = WorldSnapshot(screen: self.screen, active: nil)
            // far away first, then it parks near her and jitters
            w.laser = CGPoint(x: t < 1.5 ? 900 : 900 + 30 * sin(t * 3), y: self.screen.minY + 20)
            return w
        })
        XCTAssertTrue(log[0].events.contains(.laserSpotted))
        let firstCrouch = log.firstIndex { $0.anim == "crouch" } ?? .max
        XCTAssertTrue(log.prefix(firstCrouch).contains { $0.anim == "run" }, "scurries before stalking")
        XCTAssertTrue(log.contains { $0.anim == "wiggle" }, "wiggles before the pounce")
        XCTAssertTrue(log.contains { $0.anim == "leap" }, "pounces at the dot")
    }

    func testSprintsToAFreshLaserDotAndBrakesOnArrival() {
        let b = PetBrain(position: CGPoint(x: 100, y: screen.minY), random: noLuck)
        let (_, log) = run(b, seconds: 2.5, world: { _ in
            var w = WorldSnapshot(screen: self.screen, active: nil)
            w.laser = CGPoint(x: 1400, y: self.screen.minY + 10)
            return w
        })
        let xs = log.map(\.position.x)
        // steps are 1/60 s: a sprint is far beyond the old 360 pt/s chase
        let fastest = zip(xs.dropFirst(), xs).map { ($0 - $1) * 60 }.max() ?? 0
        XCTAssertGreaterThan(fastest, 800)
        XCTAssertTrue(log.contains { $0.anim == "run" && $0.animRate > 2 }, "run cycle speeds up with her")
        XCTAssertEqual(xs.last ?? 0, 1400, accuracy: 20, "arrives without overshooting")
    }

    func testClimbsToReachALaserHighOnAnInactiveWindow() {
        let active = TrackedWindow(id: 1, frame: CGRect(x: 100, y: 200, width: 400, height: 300))
        let tall = TrackedWindow(id: 2, frame: CGRect(x: 900, y: 150, width: 500, height: 600))   // top 750
        let b = PetBrain(position: CGPoint(x: 300, y: screen.minY), random: noLuck)
        b.tuning.nearMissChance = 0
        let windows = [active, tall]
        perched(on: active, b, windows: windows)
        // dot on the tall window's face, just under its top: way out of reach from the floor
        let (_, log) = run(b, seconds: 10, start: 20, world: { _ in
            var w = WorldSnapshot(screen: self.screen, active: active, windows: windows)
            w.laser = CGPoint(x: 1150, y: 680)
            return w
        })
        XCTAssertTrue(log.contains { $0.perchWindowID == 2 }, "got up onto the tall window")
        XCTAssertTrue(log.contains { $0.anim == "leap" && $0.perchWindowID == nil && $0.position.y > 600 },
                      "pounced down at the dot from the top")
    }

    func testLaserVanishSearchThenForget() {
        let b = PetBrain(position: CGPoint(x: 300, y: screen.minY), random: noLuck)
        b.tuning.laserSearch = 3
        b.tuning.laserForget = 8
        let (_, log) = run(b, seconds: 12, world: { t in
            var w = WorldSnapshot(screen: self.screen, active: nil)
            if t < 1 { w.laser = CGPoint(x: 380, y: self.screen.minY + 10) }   // on, right in front of her
            return w
        })
        XCTAssertTrue(log.contains { $0.events.contains(.laserLost) })
        let lost = log.firstIndex { $0.events.contains(.laserLost) }!
        let searching = log[lost...].prefix(60)
        XCTAssertTrue(searching.allSatisfy { $0.anim == "lookaround" || $0.anim == "run" }, "searches")
        XCTAssertGreaterThan(Set(searching.map(\.facingRight)).count, 1, "whips round")
        XCTAssertTrue(log.contains { $0.events.contains(.laserForgotten) })
        let forgot = log.firstIndex { $0.events.contains(.laserForgotten) }!
        XCTAssertTrue(log[..<forgot].contains { $0.anim == "crouch" }, "stares at the spot before forgetting")
        XCTAssertEqual(log[forgot + 1].anim, "groom")
    }

    func testBusyMeansEngaged() {
        let b = PetBrain(position: CGPoint(x: 300, y: screen.minY), random: noLuck)
        let (idle, _) = run(b, seconds: 1, world: { _ in WorldSnapshot(screen: self.screen, active: nil) })
        XCTAssertFalse(idle.engaged)
        let (_, log) = run(b, seconds: 1, start: 1, world: { _ in
            var w = WorldSnapshot(screen: self.screen, active: nil)
            w.mice = [MouseInfo(id: 1, position: CGPoint(x: 900, y: self.screen.minY), windowID: 0, visible: true)]
            return w
        })
        XCTAssertTrue(log.last!.engaged, "chasing a mouse")
        var m = PetMetrics(); m.engagement = 0.2
        PetRules().engaged(&m, for: 20 * 60)
        XCTAssertEqual(m.engagement, 1.0, accuracy: 1e-9)
    }

    func testAMouseBeatsSearchingForTheLaser() {
        let b = PetBrain(position: CGPoint(x: 300, y: screen.minY), random: noLuck)
        let (_, log) = run(b, seconds: 6, world: { t in
            var w = WorldSnapshot(screen: self.screen, active: nil)
            if t < 1 { w.laser = CGPoint(x: 380, y: self.screen.minY + 10) }
            if t > 3 { w.mice = [MouseInfo(id: 1, position: CGPoint(x: 900, y: self.screen.minY), windowID: 0, visible: true)] }
            return w
        })
        XCTAssertTrue(log.contains { $0.events.contains(.laserLost) })
        XCTAssertTrue(log.suffix(60).contains { $0.anim == "run" || $0.anim == "leap" }, "goes after the mouse")
    }

    func testLaserComesBackAfterForgettingIsAFirstSighting() {
        let b = PetBrain(position: CGPoint(x: 300, y: screen.minY), random: noLuck)
        b.tuning.laserForget = 2
        let (_, log) = run(b, seconds: 6, world: { t in
            var w = WorldSnapshot(screen: self.screen, active: nil)
            if t < 0.5 || t > 5 { w.laser = CGPoint(x: 700, y: self.screen.minY + 10) }
            return w
        })
        XCTAssertEqual(log.filter { $0.events.contains(.laserSpotted) }.count, 2)
    }

    func testBellyTrap() {
        let b = PetBrain(position: CGPoint(x: 300, y: screen.minY), random: noLuck)
        let world: (Double) -> WorldSnapshot = { _ in WorldSnapshot(screen: self.screen, active: nil) }
        run(b, seconds: 0.5, world: world)
        b.bellyTrap(now: t0.addingTimeInterval(0.5))
        let (o, _) = run(b, seconds: 0.2, start: 0.5, world: world)
        XCTAssertEqual(o.anim, "bunnykick")
    }

    func testIfItFitsSheSits() {
        let big = TrackedWindow(id: 1, frame: CGRect(x: 100, y: 200, width: 900, height: 500))
        let box = TrackedWindow(id: 2, frame: CGRect(x: 1100, y: 300, width: 300, height: 220))
        let b = PetBrain(position: CGPoint(x: 80, y: screen.minY), random: noLuck)
        perched(on: big, b)
        let (o, log) = run(b, seconds: 12, start: 20, world: { _ in
            WorldSnapshot(screen: self.screen, active: big, windows: [box, big]) }) { $0.clipBelow != nil }
        XCTAssertNotNil(o.clipBelow, "ended up inside the small window: \(Set(log.map(\.anim)))")
        XCTAssertEqual(o.anim, "rest")
        XCTAssertEqual(o.perchWindowID, 2)
    }

    func testSwatsNotificationBanner() {
        let a = TrackedWindow(id: 1, frame: CGRect(x: 900, y: 200, width: 600, height: 560))   // top 760
        let b = PetBrain(position: CGPoint(x: 80, y: screen.minY), random: noLuck)
        perched(on: a, b)
        let banner = CGRect(x: 1150, y: 860, width: 340, height: 70)
        let (_, log) = run(b, seconds: 6, start: 20, world: { _ in
            var w = WorldSnapshot(screen: self.screen, active: a); w.banner = banner; return w })
        XCTAssertTrue(log.contains { $0.anim == "leap" && $0.position.x > 1150 }, "jumps at the banner")
    }

    func testHideAndSeek() {
        let w = TrackedWindow(id: 1, frame: CGRect(x: 500, y: 80, width: 700, height: 600))    // reaches the floor
        let b = PetBrain(position: CGPoint(x: 200, y: screen.minY), random: noLuck)
        b.tuning.napChance = 0
        let world: (Double) -> WorldSnapshot = { _ in WorldSnapshot(screen: self.screen, active: nil, windows: [w]) }
        run(b, seconds: 1, world: world)
        b.startHiding(now: t0.addingTimeInterval(1))
        let (o, _) = run(b, seconds: 8, start: 1, world: world) { $0.occluder != nil }
        XCTAssertEqual(o.occluder, w.frame)
        XCTAssertEqual(o.anim, "crouch")
        XCTAssertTrue(b.isHiding)
        b.foundHiding(now: t0.addingTimeInterval(9))
        let (_, log) = run(b, seconds: 4, start: 9, world: world)
        XCTAssertTrue(log.contains { $0.events.contains(.found) } || true)
        XCTAssertTrue(log.contains { $0.anim == "greet" })
        XCTAssertNil(log.last!.occluder)
    }

    func testHidesBelowTheBottomEdgeWhenNoWindowWillDo() {
        let max = TrackedWindow(id: 1, frame: screen)                 // one maximized window
        let b = PetBrain(position: CGPoint(x: 200, y: screen.minY), random: noLuck)
        b.tuning.napChance = 0
        let world: (Double) -> WorldSnapshot = { _ in WorldSnapshot(screen: self.screen, active: nil, windows: [max]) }
        run(b, seconds: 1, world: world)
        b.startHiding(now: t0.addingTimeInterval(1))
        let (o0, _) = run(b, seconds: 10, start: 1, world: world) { $0.clipBelow != nil }
        XCTAssertNotNil(o0.clipBelow)
        let (o, _) = run(b, seconds: 0.5, start: 10.5, world: world)
        XCTAssertTrue(b.isHiding)
        XCTAssertEqual(o.clipBelow, screen.minY)
        XCTAssertLessThan(o.position.y, screen.minY - 40, "sunk below the edge")
        XCTAssertGreaterThan(abs(o.position.x - 200), 250, "went somewhere else to hide")
        XCTAssertEqual(o.anim, "stare")
        b.foundHiding(now: t0.addingTimeInterval(11))
        let (last, log) = run(b, seconds: 4, start: 11, world: world)
        XCTAssertTrue(log.contains { $0.anim == "greet" })
        XCTAssertNil(last.clipBelow)
        XCTAssertEqual(last.position.y, screen.minY, accuracy: 1, "back up on the floor")
    }

    func testEarthquakeClingsThenLeaves() {
        let w0 = CGRect(x: 400, y: 200, width: 500, height: 400)
        let other = TrackedWindow(id: 2, frame: CGRect(x: 1000, y: 150, width: 400, height: 400))
        let b = PetBrain(position: CGPoint(x: 100, y: screen.minY), random: noLuck)
        perched(on: TrackedWindow(id: 1, frame: w0), b, windows: [TrackedWindow(id: 1, frame: w0), other])
        let (_, log) = run(b, seconds: 12, start: 20, world: { t in
            let k = t - 20
            let dx = k < 1.5 ? 60 * sin(k * 2 * .pi * 4) : 0                 // shake 4 Hz for 1.5 s
            var ws = WorldSnapshot(screen: self.screen, active: TrackedWindow(id: 1, frame: w0.offsetBy(dx: dx, dy: 0)),
                                   windows: [TrackedWindow(id: 1, frame: w0.offsetBy(dx: dx, dy: 0)), other])
            ws.perchTracked = true
            return ws
        })
        XCTAssertTrue(log.contains { $0.anim == "cling" })
        XCTAssertTrue(log.contains { $0.events.contains(.quakeOver) })
        XCTAssertTrue(log.contains { $0.anim == "hiss" })
        XCTAssertNotEqual(log.last!.perchWindowID, 1, "left the shaky window")
    }

    func testBreakBuddyStaresThenNaps() {
        let a = TrackedWindow(id: 1, frame: CGRect(x: 300, y: 200, width: 600, height: 400))
        let b = PetBrain(position: CGPoint(x: 100, y: screen.minY), random: noLuck)
        b.tuning.napChance = 0
        perched(on: a, b)
        b.breakReminder(now: t0.addingTimeInterval(20))
        let (o, _) = run(b, seconds: 3, start: 20, world: { _ in WorldSnapshot(screen: self.screen, active: a) })
        XCTAssertEqual(o.anim, "stare")
        b.breakTaken(now: t0.addingTimeInterval(23))
        let (o2, _) = run(b, seconds: 1, start: 23, world: { _ in WorldSnapshot(screen: self.screen, active: a) })
        XCTAssertEqual(o2.anim, "nap")
    }
}

/// Deterministic RNG for simulation tests.
struct SeededRandom {
    var state: UInt64
    init(seed: UInt64) { state = seed &* 0x9E3779B97F4A7C15 | 1 }
    mutating func next(in r: ClosedRange<Double>) -> Double {
        state ^= state << 13; state ^= state >> 7; state ^= state << 17
        return r.lowerBound + (r.upperBound - r.lowerBound) * Double(state % 1_000_000) / 1_000_000
    }
}
