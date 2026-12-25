import XCTest
@testable import KiciCore

/// Rev 23: the household.
final class HouseholdTests: XCTestCase {
    func testFamiliarityIsTheSameBothWays() {
        var h = Household()
        h.setFamiliarity("kici", "Caroline", 0.6)
        XCTAssertEqual(h.familiarity("Caroline", "kici"), 0.6)
        h.meet("Caroline", "kici", by: 0.5)
        XCTAssertEqual(h.familiarity("kici", "Caroline"), 1, "capped")
    }

    func testAffinityCanBeOneSided() {
        var h = Household()
        h.setAffinity("Caroline", toward: "Barney", 0.6)
        h.setAffinity("Barney", toward: "Caroline", -0.5)
        XCTAssertEqual(h.relation("Caroline", "Barney"), .oneSided(liker: "Caroline"))
        h.setAffinity("Caroline", toward: "Barney", -0.4)
        XCTAssertEqual(h.relation("Barney", "Caroline"), .rivals)
    }

    func testAGuestMovesInOnlyWhenFamiliarWithEveryResident() {
        var h = Household()
        h.setFamiliarity("kici", "Caroline", 0.85)
        XCTAssertTrue(h.canMoveIn("Caroline"))
        XCTAssertTrue(h.moveIn("Caroline", mind: Mind(born: GuestCat.named("Caroline")!.fullBirthTraits)))
        XCTAssertTrue(h.lives("Caroline"))
        // now Snipe needs to know both of them
        h.setFamiliarity("kici", "Snipe", 0.9)
        XCTAssertFalse(h.canMoveIn("Snipe"), "Caroline doesn't know Snipe yet")
        XCTAssertEqual(h.moveInChecks("Snipe").filter(\.ok).map(\.resident), ["kici"])
        h.setFamiliarity("Caroline", "Snipe", 0.8)
        XCTAssertTrue(h.canMoveIn("Snipe"))
        // dislike doesn't stop it
        h.setAffinity("Caroline", toward: "Snipe", -0.9)
        XCTAssertTrue(h.canMoveIn("Snipe"))
    }

    func testNaturesDecideTheFirstImpression() {
        var bossy = Mind(); bossy.setTrait("dominance", 0.95); bossy.setTrait("territoriality", 0.9); bossy.setTrait("sociability", 0.2)
        var easy = Mind(); easy.setTrait("sociability", 0.9); easy.setTrait("adaptability", 0.8); easy.setTrait("dominance", 0.2)
        XCTAssertLessThan(Household.fit(bossy, bossy), 0, "two bosses clash")
        XCTAssertGreaterThan(Household.fit(easy, easy), 0.3, "two easy-going cats get on")
        var h = Household()
        h.introduce("A", bossy, "B", easy)
        XCTAssertNotNil(h.affinity("A", toward: "B")); XCTAssertNotNil(h.affinity("B", toward: "A"))
    }

    func testGuestsAreBornWithTheirNatures() {
        XCTAssertEqual(GuestCat.named("Blueberry")!.fullBirthTraits["foodDrive"], 0.95)
        XCTAssertGreaterThan(GuestCat.named("Barney")!.fullBirthTraits["territoriality"] ?? 0, 0.8)
    }

    func testOldSavesLoad() throws {
        let d = try JSONEncoder().encode(Household())
        XCTAssertEqual(try JSONDecoder().decode(Household.self, from: d), Household())
        XCTAssertEqual(Mind().developed, 0, "the new traits start in the middle and don't age her")
    }
}

/// Rev 24: the household together: the bowl, and getting on.
final class HouseholdTogetherTests: XCTestCase {
    let screen = CGRect(x: 0, y: 80, width: 1512, height: 870)
    let t0 = Date(timeIntervalSince1970: 2_000_000)
    func brain(at x: CGFloat) -> PetBrain {
        let b = PetBrain(position: CGPoint(x: x, y: screen.minY), random: { $0.lowerBound })
        b.zoomiesEnabled = false; b.knickEnabled = false; b.giftsEnabled = false; b.tuning.napChance = 0
        return b
    }
    func other(_ x: CGFloat, mine: Double, hers: Double, dominance: Double = 0.5, eating: Bool = false) -> OtherCat {
        OtherCat(name: "Barney", position: CGPoint(x: x, y: screen.minY), dominance: dominance, myAffinity: mine, herAffinity: hers, eating: eating, moving: false)
    }
    @discardableResult
    func run(_ b: PetBrain, from: Double = 0, seconds: Double, world: @escaping (Double) -> WorldSnapshot) -> [BrainOutput] {
        var t = from, log: [BrainOutput] = []
        while t < from + seconds { t += 1.0 / 60; log.append(b.update(dt: 1.0 / 60, now: t0.addingTimeInterval(t), world: world(t), metrics: PetMetrics())) }
        return log
    }

    func testSheWaitsHerTurnAtTheBowl() {
        let b = brain(at: 300)
        let log = run(b, seconds: 10) { _ in
            var w = WorldSnapshot(screen: self.screen, active: nil); w.bowl = CGPoint(x: 800, y: 80); w.bowlFull = true
            w.others = [self.other(840, mine: 0.2, hers: 0.2, dominance: 0.9, eating: true)]
            return w
        }
        XCTAssertFalse(log.contains { $0.events.contains(.mealEaten) }, "not while the boss is eating")
        XCTAssertGreaterThan(abs(log.last!.position.x - 800), 80, "waiting a little way off")
    }

    func testRivalsHissWhenOneComesAtTheOther() {
        let b = brain(at: 700)
        run(b, seconds: 1) { _ in WorldSnapshot(screen: self.screen, active: nil) }
        let log = run(b, from: 1, seconds: 2) { t in
            var w = WorldSnapshot(screen: self.screen, active: nil)
            w.others = [self.other(1000 - CGFloat(t - 1) * 600, mine: -0.6, hers: -0.6)]       // rushing at her
            return w
        }
        XCTAssertTrue(log.contains { $0.events.contains(.hissedAt("Barney")) })
        XCTAssertTrue(log.contains { $0.anim == "arch" })
    }

    func testSheTurnsAwayFromACatSheDoesntCareFor() {
        let b = brain(at: 700)
        run(b, seconds: 1) { _ in WorldSnapshot(screen: self.screen, active: nil) }
        let log = run(b, from: 1, seconds: 2) { _ in
            var w = WorldSnapshot(screen: self.screen, active: nil)
            w.others = [self.other(740, mine: -0.5, hers: 0.6)]
            return w
        }
        XCTAssertTrue(log.contains { $0.events.contains(.rebuffed("Barney")) })
    }

    func testSheVisitsAFriend() {
        let b = brain(at: 300)
        let log = run(b, seconds: 200) { _ in
            var w = WorldSnapshot(screen: self.screen, active: nil)
            w.others = [self.other(1000, mine: 0.7, hers: 0.7)]
            return w
        }
        XCTAssertTrue(log.contains { $0.events.contains(.groomedWith("Barney")) })
    }
}

final class HouseholdSpacingTests: XCTestCase {
    func testSheShufflesAlongRatherThanSitOnTopOfAnotherCat() {
        let screen = CGRect(x: 0, y: 80, width: 1512, height: 870)
        let t0 = Date(timeIntervalSince1970: 2_000_000)
        let b = PetBrain(position: CGPoint(x: 700, y: screen.minY), random: { $0.lowerBound })
        b.zoomiesEnabled = false; b.knickEnabled = false; b.giftsEnabled = false; b.tuning.napChance = 0
        var t = 0.0, o = b.update(dt: 0, now: t0, world: WorldSnapshot(screen: screen, active: nil), metrics: PetMetrics())
        while t < 6 {
            t += 1.0 / 60
            var w = WorldSnapshot(screen: screen, active: nil)
            w.others = [OtherCat(name: "Caroline", position: CGPoint(x: 705, y: screen.minY), dominance: 0.5, myAffinity: 0.2, herAffinity: 0.2, eating: false, moving: false)]
            o = b.update(dt: 1.0 / 60, now: t0.addingTimeInterval(t), world: w, metrics: PetMetrics())
        }
        XCTAssertGreaterThan(abs(o.position.x - 705), 40)
    }
}
