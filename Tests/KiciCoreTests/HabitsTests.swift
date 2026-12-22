import XCTest
import CoreGraphics
@testable import KiciCore

/// Rev 14: scrolling, the cursor nap, dragging, the Dock, the battery, bedtime, the mirror, tricks.
final class HabitsTests: XCTestCase {
    let screen = CGRect(x: 0, y: 80, width: 1512, height: 870)
    let t0 = Date(timeIntervalSince1970: 2_000_000)
    let low: (ClosedRange<Double>) -> Double = { $0.lowerBound }

    func brain(at x: CGFloat = 400) -> PetBrain {
        let b = PetBrain(position: CGPoint(x: x, y: screen.minY), random: low)
        b.zoomiesEnabled = false; b.knickEnabled = false; b.giftsEnabled = false; b.tuning.napChance = 0
        return b
    }

    @discardableResult
    func run(_ b: PetBrain, from: Double = 0, seconds: Double, metrics: PetMetrics = PetMetrics(),
             world: (Double) -> WorldSnapshot, each: (Double, BrainOutput) -> Void = { _, _ in }) -> [BrainOutput] {
        var t = from, log: [BrainOutput] = []
        while t < from + seconds {
            t += 1.0 / 60
            let o = b.update(dt: 1.0 / 60, now: t0.addingTimeInterval(t), world: world(t), metrics: metrics)
            log.append(o); each(t, o)
        }
        return log
    }

    func floor(_ cursor: CGPoint? = nil) -> WorldSnapshot { WorldSnapshot(screen: screen, active: nil, cursor: cursor) }

    func testWatchesTheScroll() {
        let b = brain()
        let log = run(b, seconds: 3, world: { _ in var w = self.floor(); w.scrollPoint = CGPoint(x: 520, y: 300); w.scrollSpeed = 600; return w })
        XCTAssertTrue(log.suffix(60).allSatisfy { $0.anim == "scrollwatch" })
        XCTAssertTrue(log.last!.facingRight)
        XCTAssertTrue(log.last!.engaged)
    }

    func testPouncesAtAFling() {
        let b = brain()
        let log = run(b, seconds: 4, world: { _ in var w = self.floor(); w.scrollPoint = CGPoint(x: 560, y: 160); w.scrollSpeed = 4000; return w })
        XCTAssertTrue(log.contains { $0.events.contains(.pouncedScroll) })
    }

    func testCurlsUpOnAnIdleCursorAndRollsOffWhenItMoves() {
        let b = brain()
        let c = CGPoint(x: 700, y: 330)
        var curled = false, rolled = false, glared = false
        var moved = false
        run(b, seconds: 420, world: { t in self.floor(moved ? CGPoint(x: 900, y: 500) : c) }) { t, o in
            if b.isCurledOnCursor { curled = true; XCTAssertEqual(o.anim, "nap") }
            if curled && t > 400 { moved = true }
            if o.events.contains(.rolledOff) { rolled = true }
            if rolled && o.anim == "glare" { glared = true }
        }
        XCTAssertTrue(curled, "she curled up on the cursor")
        XCTAssertTrue(rolled, "and rolled off when it moved")
        XCTAssertTrue(glared, "and gave you a look")
    }

    func testBatsWhatYouDragAndPouncesWhereItsDropped() {
        let b = brain()
        var batted = false, pounced = false
        run(b, seconds: 4, world: { _ in var w = self.floor(); w.drag = CGPoint(x: 600, y: 160); return w }) { _, o in
            if o.anim == "bat" || o.anim == "swat" { batted = true }
        }
        b.dragEnded(at: CGPoint(x: 800, y: 140), now: t0.addingTimeInterval(4))
        run(b, from: 4, seconds: 2, world: { _ in self.floor() }) { _, o in if o.events.contains(.pouncedDrop) { pounced = true } }
        XCTAssertTrue(batted); XCTAssertTrue(pounced)
    }

    func testPouncesAtTheDockWhenAnAppOpens() {
        let b = brain()
        run(b, seconds: 1, world: { _ in self.floor() })
        b.appLaunched(dock: .bottom, now: t0.addingTimeInterval(1))
        let log = run(b, from: 1, seconds: 3, world: { _ in self.floor() })
        XCTAssertTrue(log.contains { $0.events.contains(.dockPounce) } || log.contains { $0.anim == "crouch" })
        XCTAssertTrue(log.contains { $0.anim == "leap" }, "a pounce")
    }

    func testFlatOnALowBatteryAndToTheWarmSpotWhenPluggedIn() {
        let b = brain(at: 900)
        let low = run(b, seconds: 30, world: { _ in var w = self.floor(); w.battery = 0.1; w.onPower = false; return w })
        XCTAssertTrue(low.contains { $0.anim == "sploot" }, "flat out")
        b.pluggedIn(now: t0.addingTimeInterval(30))
        let log = run(b, from: 30, seconds: 20, world: { _ in var w = self.floor(); w.battery = 0.1; w.onPower = true; return w })
        XCTAssertLessThan(log.last!.position.x, 120, "down by the charger (left)")
        XCTAssertEqual(log.last!.state, .napping)
    }

    func testBedtimeEscalates() {
        let b = brain()
        var yawned = false, nudged = false
        var cx: CGFloat = 600
        run(b, seconds: 45 * 60, world: { t in
            cx = 600 + CGFloat(Int(t) % 2) * 20                                  // you're up: the cursor keeps moving
            var w = WorldSnapshot(screen: self.screen, active: TrackedWindow(id: 3, frame: CGRect(x: 300, y: 300, width: 600, height: 400)),
                                  cursor: CGPoint(x: cx, y: 500))
            w.pastBedtime = true
            return w
        }) { _, o in
            if o.anim == "yawn" { yawned = true }
            if o.events.contains(.bedtimeNudge) { nudged = true }
        }
        XCTAssertTrue(yawned); XCTAssertTrue(nudged)
        XCTAssertTrue(b.isNudgingBedtime)
        b.snoozeBedtime(now: t0.addingTimeInterval(45 * 60))
        XCTAssertFalse(b.isNudgingBedtime)
    }

    func testTheMirrorFirstAStrangerThenOldNews() {
        let b = brain(at: 500)
        var hisses = 0, curious = 0, known = false
        var t = 0.0
        for _ in 0..<12 {
            b.mirrorSoon()
            run(b, from: t, seconds: 20, world: { _ in var w = self.floor(); w.mirror = 700; return w }) { _, o in
                if o.events.contains(.mirrorHiss) { hisses += 1 }
                if o.events.contains(.mirrorCurious) { curious += 1 }
                if o.events.contains(.mirrorKnown) { known = true }
            }
            t += 20
        }
        XCTAssertEqual(hisses, 3); XCTAssertEqual(curious, 5); XCTAssertTrue(known)
        XCTAssertTrue(b.mind.knows("mirror"))
    }

    func testClickerTrainingTeachesATrick() {
        let b = brain()
        b.mind.setTrait("patience", 1)
        var learned = false, t = 0.0
        for _ in 0..<6 {
            b.startTraining("highfive", now: t0.addingTimeInterval(t))
            run(b, from: t, seconds: 60, world: { _ in self.floor(CGPoint(x: 460, y: 200)) }) { tt, o in
                if o.anim == "highfive" { b.trainingClick(now: self.t0.addingTimeInterval(tt)) }
                if o.events.contains(.trickLearned("highfive")) { learned = true }
            }
            t += 60
        }
        XCTAssertTrue(learned)
        XCTAssertTrue(b.mind.knows("trick_highfive"))
        b.askTrick("highfive", now: t0.addingTimeInterval(t))
        let log = run(b, from: t, seconds: 6, world: { _ in self.floor(CGPoint(x: 460, y: 200)) })
        XCTAssertTrue(log.contains { $0.events.contains(.trickDone("highfive")) || $0.events.contains(.trickRefused) })
    }

    func testAWrongClickDoesntTeach() {
        let b = brain()
        b.startTraining("spin", now: t0)
        run(b, seconds: 3, world: { _ in self.floor(CGPoint(x: 460, y: 200)) })
        XCTAssertFalse(b.trainingClick(now: t0.addingTimeInterval(1.0)) && b.trickProgress("spin") > 0.2)
    }

    func testTrickProgressDoesntAgeHer() {
        var m = Mind()
        m.progress = ["trick_sit": 0.6, "mirror": 4]
        XCTAssertEqual(m.developed, 0)
        let d = try! JSONDecoder().decode(Mind.self, from: try! JSONEncoder().encode(Mind()))
        XCTAssertNil(d.progress, "old saves load")
    }

    func testCurlsUpOnACursorJustPastTheEndOfHerLedge() {
        // the live case: the window's bottom edge stops at x 888 and the cursor's at 900, just above it
        let w = TrackedWindow(id: 9, frame: CGRect(x: 0, y: 300, width: 888, height: 380))
        let b = brain(at: 700)
        let world: (Double) -> WorldSnapshot = { _ in WorldSnapshot(screen: self.screen, active: w, cursor: CGPoint(x: 900, y: 340)) }
        run(b, seconds: 1, world: world)
        b.cursorNapSoon(now: t0.addingTimeInterval(1))
        var curled = false
        run(b, from: 1, seconds: 40, world: world) { _, _ in if b.isCurledOnCursor { curled = true } }
        XCTAssertTrue(curled)
    }
}
