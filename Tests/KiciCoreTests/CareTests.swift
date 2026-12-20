import XCTest
import CoreGraphics
@testable import KiciCore

/// Rev 10: bowl, litter tray, the mind (traits / age) and the world clock.
final class CareTests: XCTestCase {
    let screen = CGRect(x: 0, y: 80, width: 1512, height: 870)
    let t0 = Date(timeIntervalSince1970: 2_000_000)
    let low: (ClosedRange<Double>) -> Double = { $0.lowerBound }

    func brain(at x: CGFloat) -> PetBrain {
        let b = PetBrain(position: CGPoint(x: x, y: screen.minY), random: low)
        b.zoomiesEnabled = false; b.knickEnabled = false; b.giftsEnabled = false; b.tuning.napChance = 0
        b.mind.ageOverride = 10
        return b
    }

    @discardableResult
    func run(_ b: PetBrain, seconds: Double, start: Double = 0, world: (Double) -> WorldSnapshot,
             until: ((BrainOutput) -> Bool)? = nil) -> (BrainOutput, [BrainOutput]) {
        var t = start
        var out = b.update(dt: 0, now: t0.addingTimeInterval(t), world: world(t), metrics: PetMetrics())
        var log = [out]
        while t < start + seconds {
            t += 1.0 / 60
            out = b.update(dt: 1.0 / 60, now: t0.addingTimeInterval(t), world: world(t), metrics: PetMetrics())
            log.append(out)
            if let u = until, u(out) { break }
        }
        return (out, log)
    }

    // the bowl
    func testWalksToHerBowlToEat() {
        let b = brain(at: 300)
        let (o, log) = run(b, seconds: 10, world: { _ in
            var w = WorldSnapshot(screen: self.screen, active: nil)
            w.bowl = CGPoint(x: 900, y: self.screen.minY); w.bowlFull = true
            return w
        }) { $0.events.contains(.mealEaten) }
        XCTAssertTrue(o.events.contains(.mealEaten))
        XCTAssertEqual(o.position.x, 900 - 38, accuracy: 4, "standing at the bowl")
        XCTAssertTrue(o.facingRight)
        XCTAssertTrue(log.contains { $0.anim == "run" })
    }

    func testWontEatWithTheBowlByTheLitter() {
        let b = brain(at: 300)
        var bowlX: CGFloat = 900
        let world: (Double) -> WorldSnapshot = { _ in
            var w = WorldSnapshot(screen: self.screen, active: nil)
            w.bowl = CGPoint(x: bowlX, y: self.screen.minY); w.bowlFull = true
            w.litter = CGPoint(x: 1000, y: self.screen.minY)
            return w
        }
        let (_, log) = run(b, seconds: 8, world: world)
        XCTAssertTrue(log.contains { $0.events.contains(.bowlRefused) })
        XCTAssertFalse(log.contains { $0.events.contains(.mealEaten) })
        XCTAssertEqual(log.last?.anim, "pawlift", "sits by it, asking")
        bowlX = 400                                             // you move it away from the tray
        let (o, _) = run(b, seconds: 10, start: 8, world: world) { $0.events.contains(.mealEaten) }
        XCTAssertTrue(o.events.contains(.mealEaten))
    }

    func testAFussierCatWantsTheBowlFurtherAway() {
        var w = WorldSnapshot(screen: screen, active: nil)
        w.bowl = CGPoint(x: 780, y: screen.minY); w.litter = CGPoint(x: 1000, y: screen.minY)   // 220 apart
        let easy = brain(at: 0); easy.mind.setTrait("finicky", 0.1)
        let fussy = brain(at: 0); fussy.mind.setTrait("finicky", 0.95)
        XCTAssertFalse(easy.bowlTooCloseToLitter(w))
        XCTAssertTrue(fussy.bowlTooCloseToLitter(w))
    }

    // the litter tray
    func testUsesTheTrayAndCovers() {
        let b = brain(at: 300)
        let tray = CGPoint(x: 1200, y: screen.minY)
        let world: (Double) -> WorldSnapshot = { _ in var w = WorldSnapshot(screen: self.screen, active: nil); w.litter = tray; return w }
        run(b, seconds: 0.5, world: world)
        b.needLitter(protest: false, now: t0.addingTimeInterval(0.5))
        let (o, _) = run(b, seconds: 12, start: 0.5, world: world) { if case .usedLitter = $0.events.first { return true }; return false }
        XCTAssertEqual(o.events.first, .usedLitter(protest: false, at: CGPoint(x: o.position.x, y: screen.minY)))
        XCTAssertEqual(o.position.x, 1200, accuracy: 4, "in the tray")
        let (_, after) = run(b, seconds: 3, start: 13, world: world)
        XCTAssertTrue(after.contains { $0.anim == "bury" }, "covers it")
        XCTAssertFalse(b.isOnLitterTrip)
    }

    func testProtestsBesideADirtyTrayThenFetchesYou() {
        let b = brain(at: 300)
        let tray = CGPoint(x: 1200, y: screen.minY)
        let cursor = CGPoint(x: 400, y: screen.minY + 50)
        let world: (Double) -> WorldSnapshot = { _ in
            var w = WorldSnapshot(screen: self.screen, active: nil, cursor: cursor); w.litter = tray; return w }
        run(b, seconds: 0.5, world: world)
        b.needLitter(protest: true, now: t0.addingTimeInterval(0.5))
        let (o, _) = run(b, seconds: 12, start: 0.5, world: world) { if case .usedLitter = $0.events.first { return true }; return false }
        guard case .usedLitter(let protest, let at)? = o.events.first else { return XCTFail("no litter event") }
        XCTAssertTrue(protest)
        XCTAssertGreaterThan(abs(at.x - 1200), 30, "beside the tray, not in it")
        let (_, log) = run(b, seconds: 25, start: 13, world: world)
        XCTAssertTrue(log.contains { $0.anim == "lookback" && abs($0.position.x - cursor.x) < 80 }, "came to get you")
        XCTAssertTrue(log.contains { $0.anim == "pawlift" && abs($0.position.x - 1200) < 100 }, "and led you to it")
        b.needLitter(protest: true, now: t0.addingTimeInterval(40))
        run(b, seconds: 12, start: 40, world: world) { $0.anim == "lookback" }
        b.litterCleaned(now: t0.addingTimeInterval(55))
        XCTAssertFalse(b.isOnLitterTrip, "scooping ends the complaint")
    }

    func testFussinessLowersTheDirtyThreshold() {
        XCTAssertFalse(PetRules.litterTooDirty(count: 1, finicky: 0.5))
        XCTAssertTrue(PetRules.litterTooDirty(count: 2, finicky: 0.5))
        XCTAssertTrue(PetRules.litterTooDirty(count: 1, finicky: 0.9))
    }

    // the mind
    func testAgeCountsWhatHasDeveloped() {
        var m = Mind()
        XCTAssertEqual(m.age, 0); XCTAssertEqual(m.stage, .kitten)
        m.setTrait("pride", 0.55)                    // hasn't really moved
        XCTAssertEqual(m.age, 0)
        m.setTrait("pride", 0.8); m.setTrait("patience", 0.2)
        m.learn("ballPlayer"); m.learn("fetcher")
        m.friendships["Sidney"] = 0.1
        XCTAssertEqual(m.age, 5)
        m.learn("boxSitter")
        XCTAssertEqual(m.age, 6); XCTAssertEqual(m.stage, .adult)
        m.ageOverride = 31
        XCTAssertEqual(m.stage, .senior)
        m.ageOverride = nil
        XCTAssertEqual(m.age, 6)
    }

    func testMindSurvivesARoundTrip() throws {
        var m = Mind(); m.setTrait("mischief", 0.9); m.learn("seenTV"); m.friendships["Morgan"] = 0.4; m.setOn("zoomies", false)
        let back = try JSONDecoder().decode(Mind.self, from: JSONEncoder().encode(m))
        XCTAssertEqual(back, m)
        XCTAssertFalse(back.isOn("zoomies")); XCTAssertTrue(back.isOn("anythingElse"))
    }

    func testHerLookFollowsHerAge() {
        let b = brain(at: 300)
        let world: (Double) -> WorldSnapshot = { _ in WorldSnapshot(screen: self.screen, active: nil) }
        b.mind.ageOverride = 0
        XCTAssertEqual(run(b, seconds: 0.1, world: world).0.variant, "kitten")
        b.mind.ageOverride = 12
        XCTAssertEqual(run(b, seconds: 0.1, world: world).0.variant, "normal")
        b.mind.ageOverride = 35
        XCTAssertEqual(run(b, seconds: 0.1, world: world).0.variant, "senior")
    }

    // the world clock
    func testTheWorldChangesEveryTwoHours() {
        var c = WorldClock()
        var rolls: [Double] = [0.9, 0.0, 0.1, 0.99]         // day+clear, then night+snow-ish
        let rnd: (ClosedRange<Double>) -> Double = { r in r.lowerBound + (r.upperBound - r.lowerBound) * rolls.removeFirst() }
        XCTAssertTrue(c.tick(now: t0, random: rnd))
        XCTAssertFalse(c.night); XCTAssertEqual(c.weather, .clear); XCTAssertTrue(c.sunny)
        XCTAssertFalse(c.tick(now: t0.addingTimeInterval(7199), random: rnd), "not yet")
        XCTAssertEqual(c.progress(now: t0.addingTimeInterval(3600)), 0.5, accuracy: 0.001)
        XCTAssertTrue(c.tick(now: t0.addingTimeInterval(7200), random: rnd))
        XCTAssertTrue(c.night); XCTAssertEqual(c.weather, .heat); XCTAssertFalse(c.sunny)
        c.held = true
        XCTAssertFalse(c.tick(now: t0.addingTimeInterval(99999), random: rnd), "held for testing")
    }
}
