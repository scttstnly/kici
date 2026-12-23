import XCTest
import CoreGraphics
@testable import KiciCore

/// Rev 19: the quirks.
final class QuirksTests: XCTestCase {
    let screen = CGRect(x: 0, y: 80, width: 1512, height: 870)
    let t0 = Date(timeIntervalSince1970: 2_000_000)
    let low: (ClosedRange<Double>) -> Double = { $0.lowerBound }

    func brain(at x: CGFloat = 400) -> PetBrain {
        let b = PetBrain(position: CGPoint(x: x, y: screen.minY), random: low)
        b.zoomiesEnabled = false; b.knickEnabled = false; b.giftsEnabled = false; b.tuning.napChance = 0
        return b
    }
    @discardableResult
    func run(_ b: PetBrain, from: Double = 0, seconds: Double, world: @escaping (Double) -> WorldSnapshot,
             each: (Double, BrainOutput) -> Void = { _, _ in }) -> [BrainOutput] {
        var t = from, log: [BrainOutput] = []
        while t < from + seconds {
            t += 1.0 / 60
            let o = b.update(dt: 1.0 / 60, now: t0.addingTimeInterval(t), world: world(t), metrics: PetMetrics())
            log.append(o); each(t, o)
        }
        return log
    }
    func floor(_ t: Double) -> WorldSnapshot { WorldSnapshot(screen: screen, active: nil) }

    func testSheChatsAndYouCanAnswer() {
        let b = brain()
        run(b, seconds: 1, world: floor)
        b.moodNow("talk", now: t0.addingTimeInterval(1))
        let log = run(b, from: 1, seconds: 1, world: floor)
        XCTAssertTrue(log.contains { $0.events.contains(.mrrp) })
        XCTAssertTrue(b.isTalking)
        XCTAssertTrue(b.talkBack(now: t0.addingTimeInterval(2)))
    }

    func testABoopCrossesHerEyes() {
        let b = brain()
        run(b, seconds: 1, world: floor)
        b.boop(now: t0.addingTimeInterval(1))
        XCTAssertTrue(run(b, from: 1, seconds: 0.5, world: floor).contains { $0.anim == "crosseyed" })
    }

    func testTheNotchAndDownAgain() {
        let b = brain()
        run(b, seconds: 1, world: floor)
        b.visitNotch(CGRect(x: 660, y: 950, width: 180, height: 32), now: t0.addingTimeInterval(1))
        let log = run(b, from: 1, seconds: 2, world: floor)
        XCTAssertEqual(log.last!.anim, "hangpeek")
        XCTAssertEqual(log.last!.position.x, 750, accuracy: 1)
        XCTAssertTrue(b.dropFromPose(now: t0.addingTimeInterval(3)))
        let down = run(b, from: 3, seconds: 4, world: floor)
        XCTAssertEqual(down.last!.position.y, screen.minY, accuracy: 1, "dropped down to the floor")
    }

    func testTheKeyboardWalkCrossesTheScreen() {
        let b = brain(at: 300)
        run(b, seconds: 1, world: floor)
        b.keyboardWalk(now: t0.addingTimeInterval(1))
        let log = run(b, from: 1, seconds: 25, world: floor)
        XCTAssertGreaterThan(log.map(\.position.x).max()!, 1300, "along the bottom to the far side")
    }

    func testSheLeapsAtAFly() {
        let b = brain()
        run(b, seconds: 1, world: floor)
        let log = run(b, from: 1, seconds: 4, world: { _ in var w = self.floor(0); w.fly = CGPoint(x: 430, y: self.screen.minY + 120); return w })
        XCTAssertTrue(log.contains { if case .clappedAtFly = $0.events.first { return true }; return $0.events.contains { if case .clappedAtFly = $0 { return true }; return false } })
        XCTAssertTrue(log.contains { $0.anim == "clapjump" })
    }

    func testTheWindowBridge() {
        let a = TrackedWindow(id: 1, frame: CGRect(x: 100, y: 80, width: 500, height: 300))
        let c = TrackedWindow(id: 2, frame: CGRect(x: 640, y: 80, width: 500, height: 300))
        let b = brain(at: 300)
        let found = b.bridgeSpot(map: SurfaceMap(world: WorldSnapshot(screen: screen, active: a, windows: [a, c]), tuning: NavTuning()))
        XCTAssertNotNil(found)
        XCTAssertEqual(found!.point.x, 620, accuracy: 1)
    }

    func testThePhotobombSitsInTheMiddleOfYourWindow() {
        let w = TrackedWindow(id: 4, frame: CGRect(x: 300, y: 80, width: 700, height: 300))
        let b = brain(at: 200)
        let world: (Double) -> WorldSnapshot = { _ in WorldSnapshot(screen: self.screen, active: w) }
        run(b, seconds: 1, world: world)
        b.photobomb(window: 4, now: t0.addingTimeInterval(1))
        let log = run(b, from: 1, seconds: 20, world: world)
        XCTAssertEqual(log.last!.position.x, 650, accuracy: 20)
        XCTAssertEqual(log.last!.perchWindowID, 4)
    }
}

final class QuirksMoreTests: XCTestCase {
    let screen = CGRect(x: 0, y: 80, width: 1512, height: 870)
    let t0 = Date(timeIntervalSince1970: 2_000_000)
    func brain(at x: CGFloat = 400) -> PetBrain {
        let b = PetBrain(position: CGPoint(x: x, y: screen.minY), random: { $0.lowerBound })
        b.zoomiesEnabled = false; b.knickEnabled = false; b.giftsEnabled = false; b.tuning.napChance = 0
        return b
    }
    @discardableResult
    func run(_ b: PetBrain, from: Double = 0, seconds: Double, world: @escaping (Double) -> WorldSnapshot) -> [BrainOutput] {
        var t = from, log: [BrainOutput] = []
        while t < from + seconds { t += 1.0 / 60; log.append(b.update(dt: 1.0 / 60, now: t0.addingTimeInterval(t), world: world(t), metrics: PetMetrics())) }
        return log
    }

    func testSheSniffsOutAHiddenTreat() {
        let b = brain(at: 300)
        let log = run(b, seconds: 40, world: { _ in var w = WorldSnapshot(screen: self.screen, active: nil); w.hiddenTreat = CGPoint(x: 1100, y: 80); return w })
        XCTAssertTrue(log.contains { $0.anim == "sniffground" })
        XCTAssertTrue(log.contains { $0.events.contains(.foundTreat) })
    }

    func testPeekabooRoundAWindow() {
        let w = TrackedWindow(id: 5, frame: CGRect(x: 600, y: 80, width: 500, height: 400))
        let b = brain(at: 300)
        run(b, seconds: 1, world: { _ in WorldSnapshot(screen: self.screen, active: nil, windows: [w]) })
        b.peekaboo(now: t0.addingTimeInterval(1))
        let far = run(b, from: 1, seconds: 12, world: { _ in WorldSnapshot(screen: self.screen, active: nil, windows: [w], cursor: CGPoint(x: 100, y: 800)) })
        XCTAssertTrue(far.contains { $0.anim == "peekedge" }, "peeking out when you're away")
        let near = run(b, from: 13, seconds: 1, world: { _ in WorldSnapshot(screen: self.screen, active: nil, windows: [w], cursor: CGPoint(x: 610, y: 100)) })
        XCTAssertFalse(near.last!.anim == "peekedge", "ducked back when you came near")
    }
}
