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
