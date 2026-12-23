import XCTest
import CoreGraphics
@testable import KiciCore

/// Rev 15: the thirteen moods, and the chance setting for what you do with the mouse.
final class MoodsTests: XCTestCase {
    let screen = CGRect(x: 0, y: 80, width: 1512, height: 870)
    let t0 = Date(timeIntervalSince1970: 2_000_000)
    let low: (ClosedRange<Double>) -> Double = { $0.lowerBound }

    func brain(at x: CGFloat = 400, random: ((ClosedRange<Double>) -> Double)? = nil) -> PetBrain {
        let b = PetBrain(position: CGPoint(x: x, y: screen.minY), random: random ?? low)
        b.zoomiesEnabled = false; b.knickEnabled = false; b.giftsEnabled = false; b.tuning.napChance = 0
        return b
    }

    @discardableResult
    func run(_ b: PetBrain, from: Double = 0, seconds: Double, metrics: PetMetrics = PetMetrics(),
             world: @escaping (Double) -> WorldSnapshot = { _ in WorldSnapshot(screen: CGRect(x: 0, y: 80, width: 1512, height: 870), active: nil) },
             each: (Double, BrainOutput) -> Void = { _, _ in }) -> [BrainOutput] {
        var t = from, log: [BrainOutput] = []
        while t < from + seconds {
            t += 1.0 / 60
            let o = b.update(dt: 1.0 / 60, now: t0.addingTimeInterval(t), world: world(t), metrics: metrics)
            log.append(o); each(t, o)
        }
        return log
    }

    func has(_ log: [BrainOutput], _ e: BrainEvent) -> Bool { log.contains { $0.events.contains(e) } }

    func testDragChanceZeroLeavesYourDragsAlone() {
        let b = brain()
        b.mind.setChance("dragbat", 0)
        let log = run(b, seconds: 3, world: { _ in var w = WorldSnapshot(screen: self.screen, active: nil); w.drag = CGPoint(x: 600, y: 160); return w })
        XCTAssertFalse(log.contains { $0.anim == "bat" || $0.anim == "swat" })
        b.dragEnded(at: CGPoint(x: 800, y: 140), now: t0.addingTimeInterval(3))
        XCTAssertFalse(has(run(b, from: 3, seconds: 2), .pouncedDrop))
    }

    func testDragChanceIsRolledOncePerDrag() {
        XCTAssertEqual(Mind().chance("dragbat"), 0.25)
        var m = Mind(); m.setChance("dragbat", 1)
        XCTAssertEqual(m.chance("dragbat"), 1)
        XCTAssertEqual(Mind().chance("blep"), 1, "things without a chance setting always happen")
    }

    func testChasesHerTailWhenBoredThenPretends() {
        let b = brain()
        var m = PetMetrics(); m.engagement = 0.3
        let log = run(b, seconds: 420, metrics: m)
        XCTAssertTrue(has(log, .tailChase))
        let i = log.firstIndex { $0.anim == "tailchase" }!
        XCTAssertTrue(log[i...].contains { $0.anim == "tailcaught" })
    }

    func testArchesAtAVacuumOutOfNowhere() {
        let b = brain(at: 600)
        run(b, seconds: 1)
        let log = run(b, from: 1, seconds: 2, world: { _ in
            var w = WorldSnapshot(screen: self.screen, active: nil)
            w.vacuum = VacuumInfo(id: 7, x: 700, seatY: self.screen.minY + 20, facingRight: false, speed: 0, turning: false, leaving: false, exitEdge: 1512)
            return w
        })
        XCTAssertTrue(has(log, .spooked))
        XCTAssertTrue(log.contains { $0.anim == "arch" })
        XCTAssertLessThan(log.last!.position.x, 600, "sidling away from it")
    }

    func testEarsTurnToABannerWhileSheSleeps() {
        let b = brain()
        b.moodNow("paweyes", now: t0)
        run(b, seconds: 1)
        let log = run(b, from: 1, seconds: 1, world: { _ in var w = WorldSnapshot(screen: self.screen, active: nil); w.banner = CGRect(x: 1200, y: 800, width: 300, height: 80); return w })
        XCTAssertTrue(log.contains { $0.anim == "earswivel" })
        XCTAssertEqual(log.last!.state, .napping, "she didn't wake")
    }

    func testLicksHerLipsAfterATreat() {
        let b = brain()
        run(b, seconds: 1)
        b.playSequence([("beg", 1.0), ("eat", 1.0)], now: t0.addingTimeInterval(1))
        let log = run(b, from: 1, seconds: 4)
        let i = log.firstIndex { $0.anim == "eat" }!
        XCTAssertTrue(log[i...].contains { $0.anim == "liplick" })
    }

    func testShakesHerPawInThePuddle() {
        let b = brain(at: 300)
        b.call(to: CGPoint(x: 700, y: 200), ignore: false, now: t0)
        let log = run(b, seconds: 8, world: { _ in var w = WorldSnapshot(screen: self.screen, active: nil, cursor: CGPoint(x: 700, y: 200)); w.puddle = 500; return w })
        XCTAssertTrue(log.contains { $0.anim == "pawshake" })
    }

    func testNodsOffLateAndFallsAsleep() {
        let b = brain()
        let log = run(b, seconds: 240, world: { _ in var w = WorldSnapshot(screen: self.screen, active: nil); w.hour = 23.5; return w })
        let i = log.firstIndex { $0.anim == "nodoff" }
        XCTAssertNotNil(i)
        XCTAssertTrue(log[i!...].contains { $0.state == .napping })
    }

    func testBatsAtDustInTheSunbeam() {
        let b = brain(at: 1100)
        b.tuning.wanderEvery = 1000...1000                  // (stay in the sunbeam)
        let log = run(b, seconds: 150, world: { _ in var w = WorldSnapshot(screen: self.screen, active: nil); w.sunbeam = 1000...1200; return w })
        XCTAssertTrue(has(log, .dustMotes))
    }

    func testHeadTiltAtANewWindow() {
        let b = brain(at: 400)
        run(b, seconds: 1)
        let w2 = TrackedWindow(id: 5, frame: CGRect(x: 200, y: 300, width: 700, height: 500))     // (too big to sit in)
        let log = run(b, from: 1, seconds: 1, world: { _ in WorldSnapshot(screen: self.screen, active: nil, windows: [w2]) })
        XCTAssertTrue(log.contains { $0.anim == "headtilt" })
    }

    func testTailLashWhenSheHuffs() {
        let b = brain()
        run(b, seconds: 1)
        b.huff(now: t0.addingTimeInterval(1))
        let log = run(b, from: 1, seconds: 4)
        XCTAssertTrue(log.contains { $0.anim == "taillash" })
    }

    func testAsksToBeLetOutAndComesBackWithSomething() {
        let b = brain(at: 300)
        var m = PetMetrics(); m.engagement = 0.1
        b.moodNow("wantout", now: t0)
        var log = run(b, seconds: 15, metrics: m)
        XCTAssertTrue(has(log, .wantsOut))
        XCTAssertEqual(log.last!.anim, "wantout")
        XCTAssertLessThan(log.last!.position.x, 60, "at the edge")
        XCTAssertTrue(b.isWantingOut)
        b.letOut(now: t0.addingTimeInterval(15))
        log = run(b, from: 15, seconds: 400, metrics: m)
        XCTAssertTrue(has(log, .cameBackIn))
    }
}
