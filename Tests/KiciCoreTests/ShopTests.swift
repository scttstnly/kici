import XCTest
@testable import KiciCore

final class ShopTests: XCTestCase {
    func testPlayEarnsAFishAMinute() {
        var e = Economy(); e.setFish(0)
        XCTAssertEqual(e.played(seconds: 59), 0)
        XCTAssertEqual(e.played(seconds: 61), 2)
        XCTAssertEqual(e.fish, 2)
    }

    func testFirstMealOfTheDayPaysOnce() {
        var e = Economy()
        XCTAssertEqual(e.mealEaten(dayKey: "2026-12-21"), 5)
        XCTAssertEqual(e.mealEaten(dayKey: "2026-12-21"), 0)
        XCTAssertEqual(e.mealEaten(dayKey: "2026-12-22"), 5)
        XCTAssertEqual(e.earnedTotal, 10 + Economy.starterFish)
    }

    func testBuyingAndUsing() {
        var e = Economy(); e.setFish(0)
        XCTAssertFalse(e.buy("catnip"), "can't afford it")
        e.earn(.pomodoro); e.earn(.pomodoro)                 // 20
        XCTAssertTrue(e.buy("catnip"))
        XCTAssertEqual(e.fish, 12); XCTAssertEqual(e.uses("catnip"), 3)
        XCTAssertTrue(e.use("catnip")); XCTAssertTrue(e.use("catnip")); XCTAssertTrue(e.use("catnip"))
        XCTAssertFalse(e.use("catnip"), "run out")
        XCTAssertFalse(e.buy("bag"), "12 fish, the bag is 15")
        e.earn(.pomodoro)
        XCTAssertTrue(e.buy("bag")); XCTAssertTrue(e.owns("bag"))
        XCTAssertFalse(e.canBuy("bag"), "already hers")
    }

    func testGuestsNeedTheirCallingCard() {
        var e = Economy(); e.setFish(0)
        let caroline = GuestCat.named("Caroline")!, barney = GuestCat.named("Barney")!
        XCTAssertTrue(e.guestUnlocked(caroline), "a starter")
        XCTAssertFalse(e.guestUnlocked(barney))
        e.setFish(100)
        XCTAssertTrue(e.buy("card_Barney"))
        XCTAssertTrue(e.guestUnlocked(barney))
        XCTAssertEqual(e.fish, 80)
    }

    func testEverythingUnlockedForTesting() {
        var e = Economy(); e.setFish(0)
        e.everythingUnlocked = true
        XCTAssertTrue(e.guestUnlocked(GuestCat.named("Basil")!))
        XCTAssertTrue(e.owns("bag")); XCTAssertTrue(e.use("catnip"))
        XCTAssertTrue(e.buy("catnip")); XCTAssertEqual(e.fish, 0, "free")
    }

    func testRosterIsWellFormed() {
        XCTAssertEqual(GuestCat.roster.count, 20)
        XCTAssertEqual(Set(GuestCat.roster.map(\.name)).count, 20)
        XCTAssertEqual(GuestCat.roster.filter(\.starter).count, 3)
        XCTAssertTrue(GuestCat.roster.allSatisfy { $0.coat.count == 2 && $0.coat.allSatisfy { $0.hasPrefix("#") && $0.count == 7 } })
        XCTAssertEqual(Economy.catalog.filter { $0.kind == .guest }.count, 17)
    }

    func testEconomySurvivesARoundTrip() throws {
        var e = Economy(); e.setFish(42); e.buy("bag"); e.buy("catnip"); e.craving = "cream"
        XCTAssertEqual(try JSONDecoder().decode(Economy.self, from: JSONEncoder().encode(e)), e)
    }

    func testOneCravingADay() {
        var e = Economy()
        e.rollCraving(dayKey: "a", random: { _ in 2.5 })
        XCTAssertEqual(e.craving, "cream")
        e.rollCraving(dayKey: "a", random: { _ in 0 })
        XCTAssertEqual(e.craving, "cream", "same day: unchanged")
    }

    func testGrowingUpPaysOncePerRealPoint() {
        var e = Economy(); e.setFish(0)
        XCTAssertEqual(e.grewUp(to: 3), 30)
        XCTAssertEqual(e.grewUp(to: 3), 0)
        XCTAssertEqual(e.grewUp(to: 2), 0, "going back down and up again doesn't pay twice")
        XCTAssertEqual(e.grewUp(to: 4), 10)
    }

    func testBestFriendsBecomePlayableBornWithTheirNature() {
        var e = Economy()
        XCTAssertTrue(e.canPlay("kici")); XCTAssertFalse(e.canPlay("Barney"))
        XCTAssertTrue(e.unlockPlayable("Barney")); XCTAssertFalse(e.unlockPlayable("Barney"))
        XCTAssertTrue(e.canPlay("Barney"))
        let barney = GuestCat.named("Barney")!
        var m = Mind(born: barney.birthTraits)
        XCTAssertEqual(m.trait("pride"), 0.95)
        XCTAssertEqual(m.age, 0); XCTAssertEqual(m.stage, .kitten, "born a kitten: a fixed nature doesn't count as age")
        m.setTrait("pride", 0.1)
        XCTAssertEqual(m.trait("pride"), 0.95, "fixed from birth")
        m.learn("ballPlayer")
        XCTAssertEqual(m.age, 1)
        XCTAssertTrue(GuestCat.roster.allSatisfy { !$0.birthTraits.isEmpty })
    }

    func testOlderSavesStillLoad() throws {
        // (a Mind and an Economy saved before the fixed-trait and playable fields existed)
        let mind = #"{"traits":{"pride":0.8},"learned":{"fetcher":1},"friendships":{"Sidney":0.4},"disabled":[]}"#
        let m = try JSONDecoder().decode(Mind.self, from: Data(mind.utf8))
        XCTAssertEqual(m.trait("pride"), 0.8); XCTAssertFalse(m.isFixed)
        let eco = #"{"fish":12,"earnedTotal":40,"owned":["bag"],"stock":{"catnip":2},"everythingUnlocked":false,"mealBonusDay":"","cravingDay":"","craving":"tuna","playSeconds":3}"#
        let e = try JSONDecoder().decode(Economy.self, from: Data(eco.utf8))
        XCTAssertEqual(e.fish, 12); XCTAssertTrue(e.owns("bag"))
    }

    func testFirstPurchasesAreCheapAndObvious() {
        var e = Economy()
        XCTAssertEqual(e.fish, Economy.starterFish, "a starting purse")
        let toys = Economy.catalog.filter { $0.category == .toys }
        XCTAssertTrue(Set(toys.map(\.id)).isSuperset(of: ["toymouse", "laser", "feather", "brush", "post", "mirror", "bag"]))
        XCTAssertTrue(toys.allSatisfy { $0.price <= 15 }, "toys stay cheap")
        XCTAssertFalse(toys.contains { $0.id == "ball" || $0.id == "box" }, "the ball and the box are free")
        XCTAssertTrue(e.buy("toymouse")); XCTAssertTrue(e.buy("laser")); XCTAssertFalse(e.buy("feather"), "10 fish: two toys")
        XCTAssertTrue(e.owns("laser"))
        XCTAssertEqual(Set(Economy.catalog.map(\.category)), Set(Economy.Category.allCases))
    }

    func testAnOlderSaveGetsTheStarterOnce() throws {
        let eco = #"{"fish":3,"earnedTotal":3,"owned":[],"stock":{},"everythingUnlocked":false,"mealBonusDay":"","cravingDay":"","craving":"tuna","playSeconds":0}"#
        var e = try JSONDecoder().decode(Economy.self, from: Data(eco.utf8))
        e.giveStarterIfNeeded(); e.giveStarterIfNeeded()
        XCTAssertEqual(e.fish, 3 + Economy.starterFish)
    }
}
