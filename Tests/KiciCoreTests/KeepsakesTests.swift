import XCTest
@testable import KiciCore

/// Rev 19: stickers, diary, history, birthday, the daily wish, streaks, milestones.
final class KeepsakesTests: XCTestCase {
    var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }
    func date(_ s: String) -> Date { let f = ISO8601DateFormatter(); return f.date(from: s + "T12:00:00Z")! }

    func testStickersAreAwardedOnce() {
        var k = Keepsakes()
        XCTAssertTrue(k.award("vacuum", now: date("2026-12-20")))
        XCTAssertFalse(k.award("vacuum", now: date("2026-12-21")))
        XCTAssertFalse(k.award("nonsense", now: date("2026-12-21")))
        XCTAssertEqual(k.stickers.count, 1)
    }

    func testTheDiaryWritesALine() {
        var k = Keepsakes()
        let d = date("2026-12-20")
        k.note("vacuum", now: d, times: 2); k.note("mice", now: d, times: 3); k.note("nap", now: d)
        let line = Keepsakes.line(k.diary[Keepsakes.day(d)]!)
        XCTAssertTrue(line.contains("Rode the vacuum twice."), line)
        XCTAssertTrue(line.contains("Chased 3 mice."), line)
        XCTAssertEqual(Keepsakes.line([:]), "A quiet day.")
    }

    func testHistorySamplesEveryTenMinutes() {
        var k = Keepsakes()
        let t = date("2026-12-20")
        for i in 0..<60 { k.sample(hunger: 0.5, engagement: 0.5, now: t.addingTimeInterval(Double(i) * 60)) }
        XCTAssertEqual(k.history.count, 6)
    }

    func testBirthday() {
        var k = Keepsakes()
        k.bornOn = date("2025-12-23")
        XCTAssertTrue(k.isBirthday(date("2026-12-23"), calendar: cal))
        XCTAssertFalse(k.isBirthday(date("2026-12-22"), calendar: cal))
        XCTAssertFalse(k.isBirthday(date("2025-12-23"), calendar: cal), "not on the day she arrived")
        XCTAssertEqual(k.years(date("2026-12-24"), calendar: cal), 1)
    }

    func testTheDailyWish() {
        var k = Keepsakes()
        let d = date("2026-12-20")
        let w = k.todaysWish(now: d) { _ in 1 }
        XCTAssertEqual(w, "ball")
        XCTAssertFalse(k.grant("laser", now: d))
        XCTAssertTrue(k.grant("ball", now: d))
        XCTAssertFalse(k.grant("ball", now: d), "once")
        XCTAssertEqual(k.todaysWish(now: date("2026-12-21")) { _ in 0 }, "laser", "a new wish each day")
        XCTAssertFalse(k.wishGranted)
    }

    func testStreaks() {
        var k = Keepsakes()
        var fish = 0
        for i in 0..<7 {
            let d = date("2026-12-0\(i + 1)")
            fish += k.tick(fed: true, now: d, calendar: cal)
            fish += k.tick(played: true, now: d, calendar: cal)
        }
        XCTAssertEqual(k.streak, 7)
        XCTAssertEqual(fish, 5 + 15, "rewards at 3 and 7 days")
        _ = k.tick(fed: true, now: date("2026-12-09"), calendar: cal)          // a day missed
        XCTAssertEqual(k.streak, 0)
        XCTAssertEqual(k.bestStreak, 7)
    }

    func testMilestonesGateTheShop() {
        var e = Economy()
        XCTAssertTrue(e.tooYoung("cattree", age: 3))
        XCTAssertFalse(e.tooYoung("cattree", age: 10))
        XCTAssertFalse(e.tooYoung("yarn", age: 0))
        e.everythingUnlocked = true
        XCTAssertFalse(e.tooYoung("cattree", age: 0))
        XCTAssertEqual(Economy.item("collar")?.category, .wardrobe)
        XCTAssertEqual(Economy.item("tank")?.category, .home)
    }
}
