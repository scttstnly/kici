import XCTest
import CoreGraphics
@testable import KiciCore

final class PomodoroTests: XCTestCase {
    let screen = CGRect(x: 0, y: 80, width: 1512, height: 870)
    let t0 = Date(timeIntervalSince1970: 2_000_000)

    func testDefaultsAre45And15() {
        let p = Pomodoro()
        XCTAssertEqual(p.workMinutes, 45); XCTAssertEqual(p.restMinutes, 15)
        XCTAssertEqual(p.phase, .work); XCTAssertFalse(p.running); XCTAssertEqual(p.clock, "45:00")
    }

    func testWorkRunsSilentlyThenTheBreakCalls() {
        var p = Pomodoro(workMinutes: 1, restMinutes: 1)
        XCTAssertEqual(p.tick(30), [], "stopped: nothing happens")
        p.start()
        XCTAssertEqual(p.tick(30), [])
        XCTAssertEqual(p.clock, "0:30")
        XCTAssertEqual(p.tick(31), [.workDone])
        XCTAssertEqual(p.phase, .rest); XCTAssertEqual(p.stage, .calling); XCTAssertEqual(p.clock, "1:00")
    }

    func testClickHerTwiceThenClickTheTimer() {
        var p = Pomodoro()
        p.start()
        _ = p.endWork()
        XCTAssertEqual(p.clickHer(), [.held]); XCTAssertEqual(p.stage, .holding)
        _ = p.tick(60)
        XCTAssertEqual(p.clickHer(), [.dropped]); XCTAssertEqual(p.stage, .timer)
        XCTAssertEqual(p.clock, "14:00", "the timer keeps going")
        XCTAssertEqual(p.clickTimer(), [.breakDone])
        XCTAssertEqual(p.phase, .work); XCTAssertNil(p.stage); XCTAssertTrue(p.running); XCTAssertEqual(p.clock, "45:00")
    }

    func testABreakThatRunsOutGoesBackToWork() {
        var p = Pomodoro(workMinutes: 1, restMinutes: 1)
        p.start(); _ = p.tick(61)
        XCTAssertEqual(p.tick(61), [.breakDone])
        XCTAssertEqual(p.phase, .work); XCTAssertNil(p.stage)
    }

    func testStopPausesResetRewinds() {
        var p = Pomodoro()
        p.start(); _ = p.tick(600); p.stop()
        XCTAssertEqual(p.tick(600), [])
        XCTAssertEqual(p.clock, "35:00")
        p.reset()
        XCTAssertEqual(p.clock, "45:00"); XCTAssertFalse(p.running)
        p.workMinutes = 25; p.lengthsChanged()
        XCTAssertEqual(p.clock, "25:00")
    }

    func testSheRunsOffTheSideAndComesBack() {
        let b = PetBrain(position: CGPoint(x: 400, y: screen.minY), random: { $0.lowerBound })
        b.tuning.napChance = 0; b.zoomiesEnabled = false; b.knickEnabled = false
        let world: (Double) -> WorldSnapshot = { _ in WorldSnapshot(screen: self.screen, active: nil) }
        var t = 0.0
        func run(_ s: Double) -> [BrainOutput] {
            var log: [BrainOutput] = []
            let end = t + s
            while t < end { t += 1.0 / 60; log.append(b.update(dt: 1.0 / 60, now: t0.addingTimeInterval(t), world: world(t), metrics: PetMetrics())) }
            return log
        }
        _ = run(0.5)
        b.leaveScreen(now: t0.addingTimeInterval(t))
        _ = run(3)
        XCTAssertTrue(b.isAway, "off the left side")
        XCTAssertLessThan(b.position.x, screen.minX - 60)
        _ = run(5)
        XCTAssertTrue(b.isAway, "stays away")
        b.comeBack(now: t0.addingTimeInterval(t))
        let back = run(4)
        XCTAssertFalse(b.isLeavingOrAway)
        XCTAssertTrue(back.contains { $0.anim == "greet" })
        XCTAssertGreaterThan(back.first { $0.anim == "greet" }!.position.x, screen.minX + 100, "back on screen")
    }
}
