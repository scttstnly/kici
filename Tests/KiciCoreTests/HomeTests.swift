import XCTest
import CoreGraphics
@testable import KiciCore

/// Rev 19: her home.
final class HomeTests: XCTestCase {
    let screen = CGRect(x: 0, y: 80, width: 1512, height: 870)
    let t0 = Date(timeIntervalSince1970: 2_000_000)
    let low: (ClosedRange<Double>) -> Double = { $0.lowerBound }

    func brain(at x: CGFloat = 400) -> PetBrain {
        let b = PetBrain(position: CGPoint(x: x, y: screen.minY), random: low)
        b.zoomiesEnabled = false; b.knickEnabled = false; b.giftsEnabled = false; b.tuning.napChance = 0
        return b
    }
    @discardableResult
    func run(_ b: PetBrain, from: Double = 0, seconds: Double, world: @escaping (Double) -> WorldSnapshot) -> [BrainOutput] {
        var t = from, log: [BrainOutput] = []
        while t < from + seconds {
            t += 1.0 / 60
            log.append(b.update(dt: 1.0 / 60, now: t0.addingTimeInterval(t), world: world(t), metrics: PetMetrics()))
        }
        return log
    }

    func testTheCatTreeIsSomewhereToStand() {
        let tree = [TrackedWindow(id: SurfaceMap.furnitureBase + 11, frame: CGRect(x: 640, y: 80, width: 60, height: 70)),
                    TrackedWindow(id: SurfaceMap.furnitureBase + 12, frame: CGRect(x: 695, y: 80, width: 60, height: 135))]
        let map = SurfaceMap(world: WorldSnapshot(screen: screen, active: nil, windows: tree), tuning: NavTuning())
        XCTAssertTrue(map.surfaces.contains { $0.windowID == SurfaceMap.furnitureBase + 11 && $0.y == 150 })
        XCTAssertTrue(map.surfaces.contains { $0.windowID == SurfaceMap.furnitureBase + 12 && $0.y == 215 })
        XCTAssertFalse(map.surfaces.contains { SurfaceMap.isLedge($0.windowID) && SurfaceMap.isFurniture($0.windowID) }, "no ledges under furniture")
    }

    func testAnOlderCatJumpsLower() {
        let b = brain()
        b.mind.ageOverride = Mind.seniorAt + 2
        run(b, seconds: 0.1, world: { _ in WorldSnapshot(screen: self.screen, active: nil) })
        XCTAssertEqual(b.tuning.nav.maxJumpUp, 120)
    }

    func testSheDrinksAtTheFountain() {
        let b = brain(at: 300)
        run(b, seconds: 0.5, world: { _ in WorldSnapshot(screen: self.screen, active: nil) })
        b.visitNow("fountain", now: t0.addingTimeInterval(0.5))
        let log = run(b, from: 0.5, seconds: 8, world: { _ in var w = WorldSnapshot(screen: self.screen, active: nil); w.props = ["fountain": 700]; return w })
        XCTAssertTrue(log.contains { $0.anim == "drink" })
        XCTAssertTrue(log.contains { $0.events.contains(.drank) })
    }

    func testSheChasesTheWindupMouse() {
        let b = brain(at: 300)
        let log = run(b, seconds: 6, world: { t in var w = WorldSnapshot(screen: self.screen, active: nil); w.windup = CGPoint(x: 900 - CGFloat(t) * 60, y: 80); return w })
        XCTAssertTrue(log.contains { $0.events.contains(.caughtWindup) })
    }

    func testSheStalksTheBumpUnderTheBlanket() {
        let b = brain(at: 300)
        let log = run(b, seconds: 6, world: { _ in var w = WorldSnapshot(screen: self.screen, active: nil); w.blanketBump = 600; return w })
        XCTAssertTrue(log.contains { $0.anim == "wiggle" })
        XCTAssertTrue(log.contains { $0.events.contains(.pouncedBump) })
    }

    func testTheIceCubeMelts() {
        let b = brain()
        run(b, seconds: 0.5, world: { _ in WorldSnapshot(screen: self.screen, active: nil) })
        b.giveBall(now: t0.addingTimeInterval(0.5), kind: "ice")
        let early = run(b, from: 0.5, seconds: 1, world: { _ in WorldSnapshot(screen: self.screen, active: nil) })
        XCTAssertEqual(early.first?.ball?.kind, "ice")
        XCTAssertLessThan(early.first?.ball?.size ?? 1, 1.01)
        let log = run(b, from: 1.5, seconds: 160, world: { _ in WorldSnapshot(screen: self.screen, active: nil) })
        XCTAssertNil(log.last?.ball, "melted (or batted away) in the end")
    }

    func testSheNapsInTheHammock() {
        let w = TrackedWindow(id: 3, frame: CGRect(x: 400, y: 200, width: 600, height: 400))
        let b = brain(at: 650)
        b.tuning.napChance = 1
        b.mind.setOn("home_bed", false)
        var inHammock = false
        run(b, seconds: 200, world: { _ in
            var ws = WorldSnapshot(screen: self.screen, active: w)
            ws.hammock = (3, CGPoint(x: 700, y: 174))
            return ws
        }).forEach { if case .posed = b.place { inHammock = true }; _ = $0 }
        XCTAssertTrue(inHammock)
    }
}

/// Rev 19: guests socialising.
final class GuestSocialTests: XCTestCase {
    let screen = CGRect(x: 0, y: 80, width: 1512, height: 870)
    let t0 = Date(timeIntervalSince1970: 2_000_000)

    func visit(_ friendship: Double, seconds: Double, seed: UInt64 = 2, setup: (inout GuestWorld) -> Void = { _ in }) -> [VisitorEvent] {
        var rng = SeededRandom(seed: seed)
        let vis = VisitorDirector(random: { rng.next(in: $0) })
        vis.spawnSoon(GuestCat.named("Caroline")!, friendship: friendship)
        var t = 0.0, all: [VisitorEvent] = []
        while t < seconds {
            t += 1.0 / 60
            var gw = GuestWorld(screen: screen)
            gw.kici = CGPoint(x: 700, y: screen.minY); gw.kiciOnFloor = true; gw.friendship = friendship
            setup(&gw)
            all += vis.update(dt: 1.0 / 60, now: t0.addingTimeInterval(t), world: gw).events
        }
        return all
    }

    func testABestFriendWantsATussle() {
        XCTAssertTrue((1...6).contains { s in self.visit(0.9, seconds: 60, seed: UInt64(s)).contains { if case .playFight = $0 { return true }; return false } })
    }
    func testARivalStaresHerDown() {
        XCTAssertTrue((1...6).contains { s in self.visit(0.1, seconds: 60, seed: UInt64(s)).contains { if case .stareDown = $0 { return true }; return false } })
    }
    func testAGuestMarksHerThings() {
        XCTAssertTrue((1...8).contains { s in self.visit(0.4, seconds: 60, seed: UInt64(s)) { $0.marks = [500] }.contains(.marked(at: 500)) })
    }
    func testABestFriendStaysTheNight() {
        let ev = visit(1.0, seconds: 20) { $0.night = true }
        XCTAssertTrue(ev.contains(.sleepover))
        XCTAssertFalse(ev.contains { if case .left = $0 { return true }; return false }, "still here")
    }
}

/// Rev 20: yarn, practice, and tossing toys away.
final class ToyTossTests: XCTestCase {
    let screen = CGRect(x: 0, y: 80, width: 1512, height: 870)
    let t0 = Date(timeIntervalSince1970: 2_000_000)
    func brain(at x: CGFloat = 400) -> PetBrain {
        let b = PetBrain(position: CGPoint(x: x, y: screen.minY), random: { $0.lowerBound })
        b.zoomiesEnabled = false; b.knickEnabled = false; b.giftsEnabled = false; b.tuning.napChance = 0
        return b
    }
    @discardableResult
    func run(_ b: PetBrain, from: Double = 0, seconds: Double) -> [BrainOutput] {
        var t = from, log: [BrainOutput] = []
        while t < from + seconds { t += 1.0 / 60; log.append(b.update(dt: 1.0 / 60, now: t0.addingTimeInterval(t), world: WorldSnapshot(screen: screen, active: nil), metrics: PetMetrics())) }
        return log
    }

    func testYarnStaysOnTheScreenAndGoesUp() {
        let b = brain(at: 1400)
        run(b, seconds: 0.5)
        b.giveBall(now: t0.addingTimeInterval(0.5), kind: "yarn")
        let log = run(b, from: 0.5, seconds: 30)
        XCTAssertFalse(log.contains { $0.events.contains(.ballLost) }, "it bounces off the edges instead")
        XCTAssertTrue(log.contains { ($0.ball?.position.y ?? 0) > screen.minY + 30 }, "batted up into the air")
    }

    func testYarnIsDoneWhenItsAllUnravelled() {
        let b = brain(at: 700)
        run(b, seconds: 0.5)
        b.giveBall(now: t0.addingTimeInterval(0.5), kind: "yarn")
        let log = run(b, from: 0.5, seconds: 240)
        XCTAssertTrue(log.contains { $0.events.contains(.yarnDone) })
        XCTAssertNil(log.last?.ball)
    }

    func testABallYouThrowOffTheScreenIsPutAway() {
        let b = brain()
        run(b, seconds: 0.5)
        b.giveBall(now: t0.addingTimeInterval(0.5))
        b.holdBall(at: CGPoint(x: 1495, y: 300))
        b.throwBall(velocity: CGVector(dx: 1800, dy: 200), now: t0.addingTimeInterval(0.6))
        let log = run(b, from: 0.6, seconds: 3)
        XCTAssertTrue(log.contains { $0.events.contains(.ballPutAway) })
        XCTAssertFalse(log.contains { $0.events.contains(.ballLost) }, "not lost: she doesn't go looking")
    }

    func testSheGetsBetterWithPractice() {
        let b = brain(at: 700)
        run(b, seconds: 0.5)
        b.giveBall(now: t0.addingTimeInterval(0.5))
        run(b, from: 0.5, seconds: 30)
        XCTAssertGreaterThan(b.mind.progress?["ballSkill"] ?? 0, 0)
        XCTAssertEqual(b.mind.developed, 0, "practice doesn't age her")
    }
}

/// Rev 22: a toss lands unless you throw it off the screen.
final class TossLandsTests: XCTestCase {
    let screen = CGRect(x: 0, y: 80, width: 1512, height: 870)
    let t0 = Date(timeIntervalSince1970: 2_000_000)
    func brain() -> PetBrain {
        let b = PetBrain(position: CGPoint(x: 300, y: screen.minY), random: { $0.lowerBound })
        b.zoomiesEnabled = false; b.knickEnabled = false; b.giftsEnabled = false; b.tuning.napChance = 0
        return b
    }
    @discardableResult
    func run(_ b: PetBrain, from: Double, seconds: Double) -> [BrainOutput] {
        var t = from, log: [BrainOutput] = []
        while t < from + seconds { t += 1.0 / 60; log.append(b.update(dt: 1.0 / 60, now: t0.addingTimeInterval(t), world: WorldSnapshot(screen: screen, active: nil), metrics: PetMetrics())) }
        return log
    }

    func testAHardTossInTheMiddleLandsOnTheScreen() {
        let b = brain()
        run(b, from: 0, seconds: 0.5)
        b.giveBall(now: t0.addingTimeInterval(0.5))
        b.holdBall(at: CGPoint(x: 900, y: 500))
        b.throwBall(velocity: CGVector(dx: 1800, dy: 300), now: t0.addingTimeInterval(0.6))
        let log = run(b, from: 0.6, seconds: 4)
        XCTAssertFalse(log.contains { $0.events.contains(.ballPutAway) || $0.events.contains(.ballLost) }, "it bounced off the edge and landed")
        XCTAssertNotNil(log.last?.ball)
    }

    func testThrowingItAtTheEdgePutsItAway() {
        let b = brain()
        run(b, from: 0, seconds: 0.5)
        b.giveBall(now: t0.addingTimeInterval(0.5))
        b.holdBall(at: CGPoint(x: 1490, y: 500))
        b.throwBall(velocity: CGVector(dx: 1200, dy: 100), now: t0.addingTimeInterval(0.6))
        XCTAssertTrue(run(b, from: 0.6, seconds: 3).contains { $0.events.contains(.ballPutAway) })
    }

    func testTheToyMouseLandsToo() {
        let b = brain()
        run(b, from: 0, seconds: 0.5)
        b.giveToy(now: t0.addingTimeInterval(0.5))
        run(b, from: 0.5, seconds: 0.2)
        b.holdToy(at: CGPoint(x: 800, y: 600), now: t0.addingTimeInterval(0.7))
        b.throwToy(velocity: CGVector(dx: -1600, dy: 200), now: t0.addingTimeInterval(0.7))
        let log = run(b, from: 0.7, seconds: 4)
        XCTAssertFalse(log.contains { $0.events.contains(.toyPutAway) })
        XCTAssertNotNil(b.toy, "landed (and she may well have picked it up to fetch it)")
    }
}
