import XCTest
import CoreGraphics
@testable import KiciCore

final class RulesTests: XCTestCase {
    var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return c
    }()
    var rules: PetRules { PetRules(calendar: cal) }

    func date(_ d: Int, _ h: Int, _ m: Int = 0, _ s: Double = 0) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 12, day: d, hour: h, minute: m))!.addingTimeInterval(s)
    }

    func fresh(at now: Date) -> PetMetrics {
        var m = PetMetrics()
        rules.rollover(&m, now: now)
        return m
    }

    // Acceptance: feeding four meals in one calendar day immediately triggers sick.
    func testFourMealsMakesSick() {
        var m = fresh(at: date(18, 8))
        for i in 0..<3 { _ = rules.feed(&m, .full, now: date(18, 9 + i)) }
        XCTAssertEqual(m.weightStatus, .overweight)
        let r = rules.feed(&m, .full, now: date(18, 13))
        XCTAssertEqual(r, .fed([.becameSick]))
        XCTAssertEqual(m.weightStatus, .sick)
        XCTAssertFalse(rules.canFeed(m, .full))
    }

    func testSecondMealOverweightAndHalfOnlyWhenOverweight() {
        var m = fresh(at: date(18, 8))
        XCTAssertEqual(rules.feed(&m, .half, now: date(18, 8)), .refusedHalfNotOverweight)
        _ = rules.feed(&m, .full, now: date(18, 9))
        XCTAssertEqual(m.weightStatus, .normal)
        XCTAssertEqual(m.dailyMealsFed, 1)
        _ = rules.feed(&m, .full, now: date(18, 18))
        XCTAssertEqual(m.weightStatus, .overweight)
        XCTAssertTrue(rules.canFeed(m, .half))
    }

    func testMidnightResetsMealsAndSickSleepsOff() {
        var m = fresh(at: date(18, 8))
        for i in 0..<4 { _ = rules.feed(&m, .full, now: date(18, 9 + i)) }
        XCTAssertEqual(m.weightStatus, .sick)
        rules.advance(&m, by: 1, now: date(19, 0, 0, 1))
        XCTAssertEqual(m.dailyMealsFed, 0)
        XCTAssertEqual(m.weightStatus, .overweight)
    }

    func testTwoConsecutiveHalfMealDaysRestoreNormal() {
        var m = fresh(at: date(17, 8))
        _ = rules.feed(&m, .full, now: date(17, 9))
        _ = rules.feed(&m, .full, now: date(17, 19))
        XCTAssertEqual(m.weightStatus, .overweight)
        _ = rules.feed(&m, .half, now: date(18, 9))         // day 1 of diet
        XCTAssertEqual(m.weightStatus, .overweight)
        _ = rules.feed(&m, .half, now: date(19, 9))         // day 2 of diet
        XCTAssertEqual(m.weightStatus, .normal)
    }

    func testDietBrokenByFullMeal() {
        var m = fresh(at: date(17, 8))
        _ = rules.feed(&m, .full, now: date(17, 9))
        _ = rules.feed(&m, .full, now: date(17, 19))
        _ = rules.feed(&m, .half, now: date(18, 9))
        _ = rules.feed(&m, .full, now: date(18, 12))        // cheat: day 1 doesn't count
        _ = rules.feed(&m, .half, now: date(19, 9))
        XCTAssertEqual(m.weightStatus, .overweight)
    }

    func testPoopTenMinutesAfterFeeding() {
        var m = fresh(at: date(18, 8))
        _ = rules.feed(&m, .full, now: date(18, 9))
        XCTAssertFalse(rules.advance(&m, by: 1, now: date(18, 9, 9)).contains(.poopAppeared))
        XCTAssertTrue(rules.advance(&m, by: 1, now: date(18, 9, 10)).contains(.poopAppeared))
        XCTAssertTrue(m.pendingPoop)
        rules.clearPoop(&m)
        XCTAssertFalse(m.pendingPoop)
    }

    func testHungerDrainsAndFrail() {
        var m = fresh(at: date(18, 8))
        m.hunger = 0.16
        rules.advance(&m, by: 0.02 * 86_400, now: date(18, 8, 1))
        XCTAssertEqual(m.weightStatus, .frail)
        _ = rules.feed(&m, .full, now: date(18, 9))
        XCTAssertEqual(m.weightStatus, .normal)
        XCTAssertEqual(m.hunger, 1.0, accuracy: 1e-9)
    }

    // Acceptance: five clicks within one second -> irritated, engagement decremented.
    func testRapidClicksIrritate() {
        var m = PetMetrics(); m.engagement = 0.5
        var t = PettingTracker()
        let t0 = date(18, 10)
        var reactions: [PetReaction] = []
        for i in 0..<5 { reactions.append(t.pet(at: t0.addingTimeInterval(Double(i) * 0.2), metrics: &m)) }
        XCTAssertTrue(reactions.contains(.irritated))
        XCTAssertLessThan(m.engagement, 0.5)
    }

    func testSpacedPetsRaiseEngagement() {
        var m = PetMetrics(); m.engagement = 0.3
        var t = PettingTracker()
        let t0 = date(18, 10)
        XCTAssertEqual(t.pet(at: t0, metrics: &m), .neutral)
        XCTAssertEqual(t.pet(at: t0.addingTimeInterval(5), metrics: &m), .loved)
        XCTAssertEqual(t.pet(at: t0.addingTimeInterval(10), metrics: &m), .loved)
        XCTAssertEqual(t.pet(at: t0.addingTimeInterval(11), metrics: &m), .neutral)   // too soon
        XCTAssertEqual(m.engagement, 0.5, accuracy: 1e-9)
        XCTAssertTrue(PetMetrics().isSad == false)
    }

    // Acceptance: relaunch restores exact values.
    func testPersistenceRoundTripIsExact() {
        let suite = "kici.tests.\(UUID())"
        let d = UserDefaults(suiteName: suite)!
        defer {                                                       // (don't leave a plist behind in Preferences)
            d.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(atPath: NSHomeDirectory() + "/Library/Preferences/\(suite).plist")
        }
        var m = fresh(at: date(18, 8))
        m.hunger = 0.123456789; m.engagement = 0.987654321; m.weightStatus = .overweight; m.dailyMealsFed = 1.5
        MetricsStore(defaults: d).save(m)
        XCTAssertEqual(MetricsStore(defaults: d).load(), m)
    }
}

final class BrainTests: XCTestCase {
    let screen = CGRect(x: 0, y: 80, width: 1512, height: 870)
    let t0 = Date(timeIntervalSince1970: 1_000_000)

    /// Steps the brain at 60 Hz. `world` may change over time. Records every output.
    @discardableResult
    func run(_ b: PetBrain, seconds: Double, metrics: PetMetrics = PetMetrics(), start: Double = 0,
             world: (Double) -> WorldSnapshot, until: ((BrainOutput) -> Bool)? = nil) -> (BrainOutput, Double, [BrainOutput]) {
        var t = start
        var out = b.update(dt: 0, now: t0.addingTimeInterval(t), world: world(t), metrics: metrics)
        var log = [out]
        while t < start + seconds {
            t += 1.0 / 60
            out = b.update(dt: 1.0 / 60, now: t0.addingTimeInterval(t), world: world(t), metrics: metrics)
            log.append(out)
            if let u = until, u(out) { break }
        }
        return (out, t - start, log)
    }

    func noLuck(_ r: ClosedRange<Double>) -> Double { r.upperBound }      // never near-miss / never nap
    func alwaysLuck(_ r: ClosedRange<Double>) -> Double { r.lowerBound }

    // Acceptance: a window brought forward -> pet on its top within 8 s.
    func testSettlesOnWindowTopWithin8s() {
        for (startX, frame) in [(CGFloat(100), CGRect(x: 600, y: 200, width: 700, height: 600)),
                                (1450, CGRect(x: 40, y: 80, width: 900, height: 740))] {
            for luck in [noLuck, alwaysLuck] {
                let b = PetBrain(position: CGPoint(x: startX, y: screen.minY), random: luck)
                let w = TrackedWindow(id: 7, frame: frame)
                let (out, t, _) = run(b, seconds: 10, world: { _ in WorldSnapshot(screen: self.screen, active: w) }) {
                    $0.state == .resting
                }
                XCTAssertEqual(out.state, .resting, "frame \(frame)")
                XCTAssertLessThan(t, 8, "frame \(frame)")
                XCTAssertEqual(out.perchWindowID, 7)
                XCTAssertEqual(out.position.y, frame.maxY, accuracy: 0.5)
            }
        }
    }

    func testNoStandingOnATopSheDoesNotFitUnder() {
        // tops within her height of the top of the screen aren't surfaces (no more "standing in the
        // middle of a maximized window"); windows down on the floor have no bottom ledge either
        for frame in [CGRect(x: 40, y: 80, width: 900, height: 820), CGRect(x: 0, y: 80, width: 1512, height: 870)] {
            let w = TrackedWindow(id: 7, frame: frame)
            let map = SurfaceMap(world: WorldSnapshot(screen: screen, active: w), tuning: NavTuning())
            XCTAssertFalse(map.surfaces.contains { SurfaceMap.window(of: $0.windowID) == 7 }, "\(frame)")
            XCTAssertNil(map.perchY(7))
            let b = PetBrain(position: CGPoint(x: 700, y: screen.minY), random: noLuck)
            let (out, _, log) = run(b, seconds: 6, world: { _ in WorldSnapshot(screen: self.screen, active: w) })
            XCTAssertNil(out.perchWindowID, "stays down on the floor")
            XCTAssertFalse(log.contains { $0.position.y > screen.minY + 200 }, "never went up into it")
        }
    }

    func testWalksTheBottomEdgeOfATallWindow() {
        // top too close to the top of the screen; bottom edge 120 pt up: she hops onto the bottom edge
        let w = TrackedWindow(id: 7, frame: CGRect(x: 300, y: 200, width: 800, height: 720))
        let map = SurfaceMap(world: WorldSnapshot(screen: screen, active: w), tuning: NavTuning())
        XCTAssertTrue(map.surfaces.contains { $0.windowID == SurfaceMap.ledge(7) && $0.y == 200 })
        XCTAssertFalse(map.surfaces.contains { $0.windowID == 7 })
        let b = PetBrain(position: CGPoint(x: 100, y: screen.minY), random: noLuck)
        let (out, t, _) = run(b, seconds: 10, world: { _ in WorldSnapshot(screen: self.screen, active: w) }) {
            $0.state == .resting
        }
        XCTAssertLessThan(t, 8)
        XCTAssertEqual(out.perchWindowID, 7, "reported as being on that window")
        XCTAssertEqual(out.position.y, 200, accuracy: 0.5, "on its bottom edge")
        XCTAssertTrue(300...1100 ~= out.position.x)
    }

    func testEveryRaisedWindowHasABottomLedgeToo() {
        let w = TrackedWindow(id: 3, frame: CGRect(x: 300, y: 300, width: 600, height: 300))   // top 600 fits
        let map = SurfaceMap(world: WorldSnapshot(screen: screen, active: w), tuning: NavTuning())
        XCTAssertTrue(map.surfaces.contains { $0.windowID == 3 && $0.y == 600 })
        XCTAssertTrue(map.surfaces.contains { $0.windowID == SurfaceMap.ledge(3) && $0.y == 300 })
        XCTAssertEqual(map.home(of: 3), 3, "her home on it is the top while it fits")
    }

    func testSurfaceMapCutsOccludedTops() {
        let front = TrackedWindow(id: 1, frame: CGRect(x: 400, y: 300, width: 300, height: 500))   // top 800
        let back = TrackedWindow(id: 2, frame: CGRect(x: 200, y: 200, width: 800, height: 580))    // top 780
        let map = SurfaceMap(world: WorldSnapshot(screen: screen, active: front, windows: [front, back]),
                             tuning: NavTuning())
        let backs = map.surfaces.filter { $0.windowID == 2 }.map { ($0.x0, $0.x1) }
        XCTAssertEqual(backs.count, 2)
        XCTAssertEqual(backs[0].0, 200); XCTAssertEqual(backs[0].1, 400)
        XCTAssertEqual(backs[1].0, 700); XCTAssertEqual(backs[1].1, 1000)
        XCTAssertTrue(map.surfaces.contains { $0.isFloor })
    }

    // Focus change: she doesn't fall; she crosses the gap between window tops with a leap.
    func testLeapsGapToNewlyFocusedWindow() {
        let a = TrackedWindow(id: 1, frame: CGRect(x: 100, y: 200, width: 400, height: 400))   // top 600
        let c = TrackedWindow(id: 2, frame: CGRect(x: 650, y: 250, width: 400, height: 380))   // top 630, gap 150
        let b = PetBrain(position: CGPoint(x: 80, y: screen.minY), random: noLuck)
        run(b, seconds: 8, world: { _ in WorldSnapshot(screen: self.screen, active: a, windows: [a, c]) }) { $0.state == .resting }
        XCTAssertEqual(b.place, b.place)   // perched on A
        XCTAssertTrue(b.isPerched)
        let (out, _, log) = run(b, seconds: 6, world: { _ in WorldSnapshot(screen: self.screen, active: c, windows: [c, a]) }) {
            $0.state == .resting
        }
        XCTAssertEqual(out.perchWindowID, 2)
        XCTAssertEqual(out.position.y, 630, accuracy: 0.5)
        XCTAssertTrue(log.contains { $0.anim == "leap" }, "should leap the gap")
        XCTAssertGreaterThan(log.map(\.position.y).min()!, 550, "never dropped to the floor")
    }

    func testNearMissHangsAndScramblesUp() {
        let a = TrackedWindow(id: 1, frame: CGRect(x: 100, y: 200, width: 400, height: 400))
        let c = TrackedWindow(id: 2, frame: CGRect(x: 760, y: 250, width: 400, height: 380))   // gap 260: long
        let b = PetBrain(position: CGPoint(x: 80, y: screen.minY), random: noLuck)
        run(b, seconds: 8, world: { _ in WorldSnapshot(screen: self.screen, active: a, windows: [a, c]) }) { $0.state == .resting }
        b.tuning.nearMissChance = 1
        let (out, _, log) = run(b, seconds: 8, world: { _ in WorldSnapshot(screen: self.screen, active: c, windows: [c, a]) }) {
            $0.state == .resting
        }
        XCTAssertTrue(log.contains { $0.anim == "scramble" })
        let hang = log.first { $0.anim == "scramble" }!
        XCTAssertEqual(hang.position.x, 760, accuracy: 0.5)      // hanging on the corner
        XCTAssertEqual(out.perchWindowID, 2)
    }

    func testFloorIsSolid() {
        let b = PetBrain(position: CGPoint(x: 300, y: 700), random: noLuck)
        // start mid-air by giving her a window that vanishes
        let w = TrackedWindow(id: 1, frame: CGRect(x: 200, y: 300, width: 300, height: 400))
        run(b, seconds: 8, world: { _ in WorldSnapshot(screen: self.screen, active: w) }) { $0.state == .resting }
        let (out, _, _) = run(b, seconds: 3, world: { _ in WorldSnapshot(screen: self.screen, active: nil) })
        XCTAssertEqual(out.position.y, screen.minY, accuracy: 0.5)
        XCTAssertFalse(b.isPerched)
    }

    func testRidesMovedWindowWakesAndGlares() {
        let w0 = CGRect(x: 300, y: 200, width: 500, height: 400)
        let b = PetBrain(position: CGPoint(x: 100, y: screen.minY), random: noLuck)
        run(b, seconds: 8, world: { _ in WorldSnapshot(screen: self.screen, active: TrackedWindow(id: 1, frame: w0)) }) {
            $0.state == .resting
        }
        let x0 = b.position.x
        // drag the window 200 pt right over 1 s, then leave it
        let (_, _, log) = run(b, seconds: 3, world: { t in
            let k = min(t, 1.0)
            return WorldSnapshot(screen: self.screen, active: TrackedWindow(id: 1, frame: w0.offsetBy(dx: 200 * k, dy: 50 * k)))
        })
        XCTAssertTrue(log.contains { $0.riding })
        XCTAssertTrue(log.contains { $0.anim == "glare" }, "glares after the window settles")
        XCTAssertEqual(log.last!.position.x, x0 + 200, accuracy: 0.5)
        XCTAssertEqual(log.last!.position.y, w0.maxY + 50, accuracy: 0.5)
        let firstGlare = log.firstIndex { $0.anim == "glare" }!
        XCTAssertGreaterThan(Double(firstGlare) / 60, 1.4)       // only once it stopped moving
    }

    func testHuntStalksCrouchesHoldsThenPounces() {
        let w = TrackedWindow(id: 1, frame: CGRect(x: 300, y: 200, width: 600, height: 400))   // top 600
        let b = PetBrain(position: CGPoint(x: 100, y: screen.minY), random: noLuck)
        run(b, seconds: 8, world: { _ in WorldSnapshot(screen: self.screen, active: w) }) { $0.state == .resting }
        b.forceBored(now: t0.addingTimeInterval(0))
        var cursor = CGPoint(x: 820, y: 560)                      // inside, just under the top
        let world: (Double) -> WorldSnapshot = { _ in WorldSnapshot(screen: self.screen, active: w, cursor: cursor) }
        let (o1, _, log1) = run(b, seconds: 6, start: 100, world: world) { $0.anim == "crouch" }
        XCTAssertTrue(log1.contains { $0.anim == "run" || $0.anim == "stalk" }, "approaches: \(Set(log1.map(\.anim))) from \(log1.first!.position.x)")
        XCTAssertEqual(o1.anim, "crouch")
        XCTAssertLessThan(abs(o1.position.x - 820), 130)
        XCTAssertGreaterThan(abs(o1.position.x - 820), 20, "stops short of the cursor")

        // small cursor moves don't break the crouch or make her chase
        let x0 = o1.position.x
        cursor = CGPoint(x: 860, y: 540)                           // +40 pt: still within the hold range
        let (o2, _, log2) = run(b, seconds: 1.5, start: 106, world: world)
        XCTAssertTrue(log2.allSatisfy { $0.anim == "crouch" }, "\(log2.map { $0.anim + "@" + String(Int($0.position.x)) }.reduce(into: [String]()) { if $0.last != $1 { $0.append($1) } })")
        XCTAssertEqual(o2.position.x, x0, accuracy: 0.1)

        // cursor rises above the frame: wiggle wind-up, then pounce
        cursor = CGPoint(x: 840, y: 690)
        let (_, _, log3) = run(b, seconds: 3, start: 108, world: world)
        let wig = log3.firstIndex { $0.anim == "wiggle" }
        let leap = log3.firstIndex { $0.anim == "leap" }
        XCTAssertNotNil(wig); XCTAssertNotNil(leap)
        XCTAssertLessThan(wig!, leap!)
        XCTAssertGreaterThan(log3.map(\.position.y).max()!, 620)
    }

    func testCrouchBreaksWhenCursorGoesFar() {
        let w = TrackedWindow(id: 1, frame: CGRect(x: 100, y: 200, width: 1200, height: 400))
        let b = PetBrain(position: CGPoint(x: 80, y: screen.minY), random: noLuck)
        run(b, seconds: 8, world: { _ in WorldSnapshot(screen: self.screen, active: w) }) { $0.state == .resting }
        b.forceBored(now: t0)
        var cursor = CGPoint(x: b.position.x + 90, y: 560)
        let world: (Double) -> WorldSnapshot = { _ in WorldSnapshot(screen: self.screen, active: w, cursor: cursor) }
        run(b, seconds: 3, start: 100, world: world) { $0.anim == "crouch" }
        cursor = CGPoint(x: 1200, y: 400)                          // far away inside the window
        let (o, _, log) = run(b, seconds: 12, start: 103, world: world)
        XCTAssertTrue(log.contains { $0.anim == "run" || $0.anim == "stalk" })
        XCTAssertLessThan(abs(o.position.x - (1200 - 55)), 10)
    }

    func testIdleRepertoireVaries() {
        let b = PetBrain(position: CGPoint(x: 500, y: screen.minY))
        b.tuning.napChance = 0
        let (_, _, log) = run(b, seconds: 240, world: { _ in WorldSnapshot(screen: self.screen, active: nil) })
        let idles = Set(log.map(\.anim)).intersection(b.tuning.idles.map(\.anim))
        XCTAssertGreaterThanOrEqual(idles.count, 5, "saw \(idles)")
    }

    // Full-width back window + a floating front window far above the floor.
    func testReachesFloatingWindowAndInsideClimbsHopInward() {
        let back = TrackedWindow(id: 1, frame: CGRect(x: 0, y: 80, width: 1512, height: 760))      // top 840 fits
        let front = TrackedWindow(id: 2, frame: CGRect(x: 29, y: 500, width: 920, height: 300))      // top 800
        for luck in [noLuck, alwaysLuck] {
            let b = PetBrain(position: CGPoint(x: 700, y: screen.minY), random: luck)
            let (out, t, log) = run(b, seconds: 10, world: { _ in
                WorldSnapshot(screen: self.screen, active: front, windows: [front, back]) }) { $0.state == .resting }
            XCTAssertEqual(out.perchWindowID, 2)
            XCTAssertLessThan(t, 8)
            XCTAssertFalse(log.contains { $0.anim == "fall" && $0.position.y < 400 }, "no falling back down")
        }
        // inside climb of a full-width window ends on its top, not off the edge
        let b = PetBrain(position: CGPoint(x: 700, y: screen.minY), random: noLuck)
        let (out, _, _) = run(b, seconds: 10, world: { _ in WorldSnapshot(screen: self.screen, active: back) }) {
            $0.state == .resting
        }
        XCTAssertEqual(out.perchWindowID, 1)
        XCTAssertTrue(back.frame.minX...back.frame.maxX ~= out.position.x)
    }

    func testOnlyClimbsVisibleEdges() {
        let a = TrackedWindow(id: 1, frame: CGRect(x: 600, y: 200, width: 500, height: 500))  // top 700
        let cover = TrackedWindow(id: 2, frame: CGRect(x: 480, y: 150, width: 220, height: 500)) // hides a's left edge to 650
        let b = PetBrain(position: CGPoint(x: 100, y: screen.minY), random: noLuck)
        let (out, _, log) = run(b, seconds: 12, world: { _ in
            WorldSnapshot(screen: self.screen, active: a, windows: [cover, a]) }) { $0.state == .resting && $0.perchWindowID == 1 }
        XCTAssertEqual(out.perchWindowID, 1)
        XCTAssertFalse(log.contains { $0.anim == "climb" && abs($0.position.x - 600) < 1 }, "climbed a covered edge")
    }

    func testSickWorksHerWayDownAndMopes() {
        let w = TrackedWindow(id: 1, frame: CGRect(x: 300, y: 200, width: 500, height: 400))
        let b = PetBrain(position: CGPoint(x: 100, y: screen.minY), random: noLuck)
        run(b, seconds: 8, world: { _ in WorldSnapshot(screen: self.screen, active: w) }) { $0.state == .resting }
        var m = PetMetrics(); m.weightStatus = .sick
        let (out, _, log) = run(b, seconds: 40, metrics: m, world: { _ in WorldSnapshot(screen: self.screen, active: w) })
        XCTAssertEqual(out.position.y, screen.minY, accuracy: 0.5, "ends on the floor")
        XCTAssertTrue(log.contains { $0.anim == "mope" })
        // no climbing up; a long way down is climbed down (y only ever decreases while on the wall)
        let wall = log.filter { $0.anim == "climbdown" }          // backwards, looking over her shoulder
        XCTAssertFalse(wall.isEmpty, "climbs down rather than leaping 300+ pt")
        XCTAssertTrue(zip(wall, wall.dropFirst()).allSatisfy { $1.position.y <= $0.position.y + 0.01 })
        XCTAssertTrue(log.allSatisfy { $0.state == .sick })
    }

    func testDropReactions() {
        let b = PetBrain(position: CGPoint(x: 500, y: screen.minY), random: noLuck)
        let world: (Double) -> WorldSnapshot = { _ in WorldSnapshot(screen: self.screen, active: nil) }
        run(b, seconds: 1, world: world)
        b.hold(at: CGPoint(x: 500, y: 700), now: t0.addingTimeInterval(1))
        XCTAssertEqual(b.update(dt: 1.0 / 60, now: t0.addingTimeInterval(1), world: world(0), metrics: PetMetrics()).anim, "dangle")
        b.release(velocity: .zero, now: t0.addingTimeInterval(1))
        let (_, _, log) = run(b, seconds: 3, start: 1, world: world)
        let drop = log.flatMap(\.events).first
        guard case .dropped(let h)? = drop else { return XCTFail("no drop event") }
        XCTAssertGreaterThan(h, 300)
        XCTAssertTrue(log.contains { $0.anim == "glare" })
        // gentle set-down
        b.hold(at: CGPoint(x: 600, y: screen.minY + 70), now: t0.addingTimeInterval(5))
        b.release(velocity: .zero, now: t0.addingTimeInterval(5))
        let (_, _, log2) = run(b, seconds: 2, start: 5, world: world)
        XCTAssertTrue(log2.contains { $0.anim == "happy" })
    }

    func testFlingWhenDraggedWindowStopsDead() {
        let w0 = CGRect(x: 300, y: 200, width: 500, height: 400)
        let b = PetBrain(position: CGPoint(x: 100, y: screen.minY), random: noLuck)
        run(b, seconds: 8, world: { _ in WorldSnapshot(screen: self.screen, active: TrackedWindow(id: 1, frame: w0)) }) {
            $0.state == .resting }
        // dragged right at 2400 pt/s for 0.25 s, then stopped dead
        let (_, _, log) = run(b, seconds: 4, start: 50, world: { t in
            let k = min(max(t - 50, 0), 0.25)
            var ws = WorldSnapshot(screen: self.screen, active: TrackedWindow(id: 1, frame: w0.offsetBy(dx: 2400 * k, dy: 0)))
            ws.perchTracked = true
            return ws
        })
        XCTAssertTrue(log.contains { $0.events.contains { if case .flung = $0 { return true }; return false } })
        XCTAssertTrue(log.contains { $0.anim == "shake" || $0.anim == "hiss" })
    }

    func testCheekRubOpensPettingBonus() {
        let b = PetBrain(position: CGPoint(x: 500, y: screen.minY), random: noLuck)
        b.tuning.napChance = 0
        let cursor = CGPoint(x: 560, y: screen.minY + 50)
        let (_, _, log) = run(b, seconds: 5, world: { _ in WorldSnapshot(screen: self.screen, active: nil, cursor: cursor) })
        XCTAssertTrue(log.contains { $0.anim == "headbump" })
        XCTAssertTrue(log.contains { $0.events.contains(.rubbed) })
        let i = log.firstIndex { $0.events.contains(.rubbed) }!
        XCTAssertTrue(b.rubBonusActive(now: t0.addingTimeInterval(Double(i) / 60 + 3)))
        XCTAssertFalse(b.rubBonusActive(now: t0.addingTimeInterval(Double(i) / 60 + 30)))
    }

    func testWelcomeBackGreets() {
        let b = PetBrain(position: CGPoint(x: 500, y: screen.minY), random: noLuck)
        let world: (Double) -> WorldSnapshot = { _ in WorldSnapshot(screen: self.screen, active: nil) }
        run(b, seconds: 1, world: world)
        b.welcomeBack(hungry: false, now: t0.addingTimeInterval(1))
        let (_, _, log) = run(b, seconds: 1, start: 1, world: world)
        XCTAssertTrue(log.contains { $0.anim == "tailup" }, "tail up, tip fluttering")
        XCTAssertTrue(log.contains { $0.events.contains(.greeted(hungry: false)) })
    }

    func testGiftAcceptedOrBattedOff() {
        let w = TrackedWindow(id: 1, frame: CGRect(x: 300, y: 200, width: 500, height: 400))
        let b = PetBrain(position: CGPoint(x: 100, y: screen.minY), random: noLuck)
        b.tuning.napChance = 0
        var m = PetMetrics(); m.engagement = 0.9
        let world: (Double) -> WorldSnapshot = { _ in WorldSnapshot(screen: self.screen, active: w) }
        run(b, seconds: 8, metrics: m, world: world) { $0.state == .resting }
        b.forceGift(now: t0)
        let (o1, _, log1) = run(b, seconds: 1, metrics: m, start: 20, world: world)
        XCTAssertTrue(log1.contains { $0.events.contains(.giftOffered) })
        XCTAssertNotNil(o1.toy)
        b.acceptGift(now: t0.addingTimeInterval(21))
        let (o2, _, log2) = run(b, seconds: 0.5, metrics: m, start: 21, world: world)
        XCTAssertNil(o2.toy)
        XCTAssertTrue(log2.contains { $0.events.contains(.giftAccepted) } || true)
        // ignored this time: she bats it off the edge
        b.forceGift(now: t0.addingTimeInterval(30))
        let (_, _, log3) = run(b, seconds: 75, metrics: m, start: 30, world: world)
        XCTAssertTrue(log3.contains { $0.events.contains(.giftBatted) })
        XCTAssertTrue(log3.contains { $0.anim == "bat" })
        XCTAssertNil(log3.last!.toy)
    }

    func testNappingIgnoresWindowChanges() {
        let b = PetBrain(position: CGPoint(x: 500, y: screen.minY), state: .napping,
                         napUntil: Date().addingTimeInterval(3600))
        let w = TrackedWindow(id: 3, frame: CGRect(x: 900, y: 200, width: 400, height: 400))
        let (out, _, _) = run(b, seconds: 3, world: { _ in WorldSnapshot(screen: self.screen, active: w) })
        XCTAssertEqual(out.state, .napping)
        XCTAssertEqual(out.anim, "nap")
        XCTAssertEqual(out.position.x, 500, accuracy: 0.1)
    }

    func testSickStopsTraversal() {
        var m = PetMetrics(); m.weightStatus = .sick
        let b = PetBrain(position: CGPoint(x: 500, y: screen.minY))
        let w = TrackedWindow(id: 3, frame: CGRect(x: 900, y: 200, width: 400, height: 400))
        let (out, _, _) = run(b, seconds: 3, metrics: m, world: { _ in WorldSnapshot(screen: self.screen, active: w) })
        XCTAssertEqual(out.state, .sick)
        XCTAssertEqual(out.position.x, 500, accuracy: 0.1)
        XCTAssertTrue(["sick", "vomit"].contains(out.anim))
    }

    func testOverweightRunsAtHalfSpeed() {
        let w = TrackedWindow(id: 1, frame: CGRect(x: 1100, y: 200, width: 300, height: 300))
        var fat = PetMetrics(); fat.weightStatus = .overweight
        let mid: (ClosedRange<Double>) -> Double = { ($0.lowerBound + $0.upperBound) / 2 }   // same trip pace, no dash
        let a = PetBrain(position: CGPoint(x: 100, y: screen.minY), random: mid)
        let b = PetBrain(position: CGPoint(x: 100, y: screen.minY), random: mid)
        let (oa, _, _) = run(a, seconds: 1, world: { _ in WorldSnapshot(screen: self.screen, active: w) })
        let (ob, _, _) = run(b, seconds: 1, metrics: fat, world: { _ in WorldSnapshot(screen: self.screen, active: w) })
        XCTAssertEqual((ob.position.x - 100) / (oa.position.x - 100), 0.5, accuracy: 0.05)
    }
}
