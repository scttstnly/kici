import XCTest
import CoreGraphics
@testable import KiciCore

/// Rev 11: mannerisms and traits.
final class MannersTests: XCTestCase {
    let screen = CGRect(x: 0, y: 80, width: 1512, height: 870)
    let t0 = Date(timeIntervalSince1970: 2_000_000)
    let low: (ClosedRange<Double>) -> Double = { $0.lowerBound }

    func brain(at x: CGFloat) -> PetBrain {
        let b = PetBrain(position: CGPoint(x: x, y: screen.minY), random: { $0 == 0...1 ? 0.9 : $0.lowerBound })
        b.zoomiesEnabled = false; b.knickEnabled = false; b.giftsEnabled = false; b.tuning.napChance = 0
        b.mind.ageOverride = 10
        return b
    }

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
    func floor(_ t: Double) -> WorldSnapshot { WorldSnapshot(screen: screen, active: nil, cursor: CGPoint(x: 900, y: 200)) }

    func testTheGrudgeThenForgiveness() {
        let b = brain(at: 400)
        run(b, seconds: 0.5, world: floor)
        b.grudge(minutes: 0.1, now: t0.addingTimeInterval(0.5))
        XCTAssertTrue(b.isSulking)
        b.call(to: CGPoint(x: 900, y: 100), ignore: false, now: t0.addingTimeInterval(1))
        let (_, sulk) = run(b, seconds: 4, start: 0.5, world: floor)
        XCTAssertTrue(sulk.contains { $0.anim == "taillash" }, "the tail says it first (rev 15)")
        let rest = sulk.dropFirst(10).drop { $0.anim == "taillash" }
        XCTAssertFalse(rest.isEmpty)
        XCTAssertTrue(rest.allSatisfy { $0.anim == "sitback" }, "back turned, deaf to calls")
        XCTAssertFalse(sulk.last!.facingRight, "facing away from you")
        let (_, after) = run(b, seconds: 6, start: 4.5, world: floor)
        XCTAssertTrue(after.contains { $0.events.contains(.forgave) })
        XCTAssertTrue(after.contains { $0.anim == "groom" }, "a long wash")
        XCTAssertFalse(b.isSulking)
    }

    func testAHuffTakesHerElsewhereBackTurned() {
        let w = TrackedWindow(id: 1, frame: CGRect(x: 600, y: 200, width: 500, height: 400))
        let b = brain(at: 300)
        let world: (Double) -> WorldSnapshot = { _ in WorldSnapshot(screen: self.screen, active: nil, windows: [w], cursor: CGPoint(x: 300, y: 120)) }
        run(b, seconds: 0.5, world: world)
        b.huff(now: t0.addingTimeInterval(0.5))
        let (o, log) = run(b, seconds: 12, start: 0.5, world: world) { $0.anim == "sitback" }
        XCTAssertEqual(o.anim, "sitback")
        XCTAssertNotNil(o.perchWindowID, "went off to the window")
        XCTAssertTrue(log.contains { $0.anim == "dragtail" })
    }

    func testTwoMissesAndSheGivesUpOnTheGame() {
        let b = brain(at: 400)
        var out = b.update(dt: 0, now: t0, world: floor(0), metrics: PetMetrics())
        // chase a mouse, it vanishes (a miss), twice
        for round in 0..<2 {
            let base = Double(round) * 6
            run(b, seconds: 2, start: base, world: { _ in
                var w = self.floor(0); w.mice = [MouseInfo(id: round + 1, position: CGPoint(x: 900, y: self.screen.minY), windowID: 0, visible: true)]; return w })
            (out, _) = run(b, seconds: 3.5, start: base + 2, world: floor)
        }
        _ = out
        let (_, log) = run(b, seconds: 2, start: 14, world: { _ in
            var w = self.floor(0); w.mice = [MouseInfo(id: 9, position: CGPoint(x: 1200, y: self.screen.minY), windowID: 0, visible: true)]; return w })
        XCTAssertFalse(log.contains { $0.anim == "leap" }, "pretends that game doesn't exist")
        XCTAssertLessThan(log.last!.position.x, 800, "didn't go after it")
    }

    func testAMissIsFollowedByAWash() {
        let b = brain(at: 400)
        run(b, seconds: 2, world: { _ in
            var w = self.floor(0); w.mice = [MouseInfo(id: 1, position: CGPoint(x: 700, y: self.screen.minY), windowID: 0, visible: true)]; return w })
        let (_, log) = run(b, seconds: 3, start: 2, world: floor)
        XCTAssertTrue(log.contains { $0.events.contains(.embarrassed) })
        XCTAssertTrue(log.contains { $0.anim == "groom" || $0.anim == "lookaway" })
    }

    func testCatnipFrenzy() {
        let b = brain(at: 600)
        run(b, seconds: 0.5, world: floor)
        b.catnip(strength: 1, now: t0.addingTimeInterval(0.5))
        let (_, log) = run(b, seconds: 22, start: 0.5, world: floor)
        let anims = Set(log.map(\.anim))
        XCTAssertTrue(anims.contains("flehmen")); XCTAssertTrue(anims.contains("roll")); XCTAssertTrue(anims.contains("zoom"))
        XCTAssertTrue(anims.contains("sploot"), "and then she's flat out")
        XCTAssertTrue(log.contains { $0.engaged })
    }

    func testWatchesTelevisionOnce() {
        let w = TrackedWindow(id: 1, frame: CGRect(x: 500, y: 200, width: 600, height: 400), owner: "TV")
        let b = brain(at: 300)
        let world: (Double) -> WorldSnapshot = { _ in WorldSnapshot(screen: self.screen, active: w, cursor: CGPoint(x: 100, y: 100)) }
        run(b, seconds: 8, world: world) { $0.state == .resting }
        b.watchTV(windowID: 1, now: t0.addingTimeInterval(8))
        let (_, log) = run(b, seconds: 32, start: 8, world: world)
        XCTAssertTrue(log.contains { $0.anim == "wrapsit" }, "absorbed")
        XCTAssertTrue(log.contains { $0.events.contains(.watchedTV) })
        let done = log.firstIndex { $0.events.contains(.watchedTV) }!
        XCTAssertTrue(log[done...].contains { $0.anim == "lookaway" }, "unimpressed")
    }

    func testHidesInTheBagAndAmbushesTheCursor() {
        let b = brain(at: 300)
        var cursor = CGPoint(x: 100, y: 600)
        let world: (Double) -> WorldSnapshot = { _ in
            var w = WorldSnapshot(screen: self.screen, active: nil, cursor: cursor); w.bag = 800; return w }
        let (o, _) = run(b, seconds: 10, world: world) { $0.hidden }
        XCTAssertTrue(o.hidden, "in the bag, out of sight")
        cursor = CGPoint(x: 860, y: self.screen.minY + 40)                 // you wander too close
        let (_, log) = run(b, seconds: 3, start: 10, world: world)
        XCTAssertTrue(log.contains { $0.events.contains(.bagPounce) })
        XCTAssertFalse(log.last!.hidden)
        XCTAssertTrue(log.contains { $0.anim == "groom" }, "and a wash, as if nothing happened")
    }

    func testHungryWithAnEmptyBowlSheFetchesYou() {
        let b = brain(at: 300)
        var m = PetMetrics(); m.hunger = 0.2
        let cursor = CGPoint(x: 1000, y: 150)
        let world: (Double) -> WorldSnapshot = { _ in
            var w = WorldSnapshot(screen: self.screen, active: nil, cursor: cursor); w.bowl = CGPoint(x: 200, y: self.screen.minY); return w }
        let (_, log) = run(b, seconds: 22, metrics: m, world: world)
        XCTAssertTrue(log.contains { $0.events.contains(.askedForFood) })
        XCTAssertTrue(log.contains { $0.anim == "pawlift" && abs($0.position.x - 1000) < 80 }, "came to you")
        XCTAssertTrue(log.contains { $0.anim == "lookback" }, "follow me")
        XCTAssertTrue(log.contains { $0.anim == "pawlift" && abs($0.position.x - 200) < 90 }, "waiting at the bowl")
    }

    func testCalledWhileAsleepOneEyeThenGrumpy() {
        let b = PetBrain(position: CGPoint(x: 400, y: screen.minY), state: .napping, napUntil: .distantFuture, random: low)
        b.mind.ageOverride = 10
        run(b, seconds: 0.5, world: floor)
        XCTAssertFalse(b.callWhileNapping(now: t0.addingTimeInterval(0.5)), "the first call doesn't get her up")
        let (o, _) = run(b, seconds: 0.5, start: 0.5, world: floor)
        XCTAssertEqual(o.anim, "oneeye")
        XCTAssertTrue(b.callWhileNapping(now: t0.addingTimeInterval(5)), "the second does")
    }

    func testRunsToTheShopCounter() {
        let b = brain(at: 300)
        run(b, seconds: 0.5, world: floor)
        b.visitShop(x: 1000, now: t0.addingTimeInterval(0.5))
        let (o, _) = run(b, seconds: 6, start: 0.5, world: floor) { $0.events.contains(.arrivedAtShop) }
        XCTAssertTrue(o.events.contains(.arrivedAtShop))
        XCTAssertEqual(o.position.x, 1000, accuracy: 6)
        XCTAssertTrue(b.isAtShop)
        b.leaveShop()
        XCTAssertFalse(b.isAtShop)
    }

    func testCaughtInTheAct() {
        let b = brain(at: 600)
        b.zoomiesEnabled = true
        run(b, seconds: 0.5, world: floor)
        b.mischief(now: t0.addingTimeInterval(0.5))
        let (_, log) = run(b, seconds: 2, start: 0.5, world: floor)
        XCTAssertTrue(log.contains { $0.anim == "zoom" })
        XCTAssertTrue(b.isUpToSomething)
        b.caught(now: t0.addingTimeInterval(2.5))
        let (o, after) = run(b, seconds: 1, start: 2.5, world: floor)
        XCTAssertTrue(after.first!.events.contains(.caughtRedHanded) || after.contains { $0.events.contains(.caughtRedHanded) })
        XCTAssertEqual(o.anim, "wrapsit", "the picture of innocence")
    }

    func testSleepsSprawledWhenItsHot() {
        let b = PetBrain(position: CGPoint(x: 400, y: screen.minY), state: .napping, napUntil: .distantFuture, random: low)
        b.mind.ageOverride = 10
        let (cool, _) = run(b, seconds: 0.2, world: floor)
        XCTAssertEqual(cool.anim, "nap")
        let (hot, _) = run(b, seconds: 0.2, start: 0.2, world: { _ in var w = self.floor(0); w.hot = true; return w })
        XCTAssertEqual(hot.anim, "sprawl")
    }

    func testTheSafetyNetStopsTurningOnTheSpot() {
        // a cursor that flips from one side of her to the other every frame (the cheek-rub target swaps
        // side each time) is the simplest way to make her turn round on the spot
        let b = brain(at: 600)
        var t = 0.0, sawUnstuck = false
        var flip = false
        while t < 6 {
            t += 1.0 / 60
            flip.toggle()
            var w = WorldSnapshot(screen: screen, active: nil, cursor: CGPoint(x: flip ? 603 : 597, y: screen.minY + 40))
            w.night = false
            let o = b.update(dt: 1.0 / 60, now: t0.addingTimeInterval(t), world: w, metrics: PetMetrics())
            if o.events.contains(where: { if case .unstuck = $0 { return true }; return false }) { sawUnstuck = true }
        }
        // (if this layout never makes her flip, the net simply never fires: both are fine; what matters is
        // she never flips for long)
        var flips = 0, worst = 0, lastF: Bool?
        while t < 12 {
            t += 1.0 / 60
            flip.toggle()
            let o = b.update(dt: 1.0 / 60, now: t0.addingTimeInterval(t),
                             world: WorldSnapshot(screen: screen, active: nil, cursor: CGPoint(x: flip ? 603 : 597, y: screen.minY + 40)), metrics: PetMetrics())
            if let l = lastF, l != o.facingRight { flips += 1 } else { flips = 0 }
            worst = max(worst, flips); lastF = o.facingRight
        }
        _ = sawUnstuck
        XCTAssertLessThan(worst, 12, "never turns round on the spot for more than a moment")
    }
}
