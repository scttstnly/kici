import XCTest
import CoreGraphics
@testable import KiciCore

final class VacuumTests: XCTestCase {
    let screen = CGRect(x: 0, y: 80, width: 1512, height: 870)
    let t0 = Date(timeIntervalSince1970: 2_000_000)

    func testLeavesTheWayItCameAfterOneOrThreeTurns() {
        for seed in 1...12 {
            var rng = SeededRandom(seed: UInt64(seed))
            let d = VacuumDirector(random: { rng.next(in: $0) })
            d.spawnSoon()
            var t = 0.0, turns = 0, first: CGFloat?, last: CGFloat?
            var out = d.update(dt: 0, now: t0, screen: screen)
            while t < 120 {
                t += 1.0 / 30
                out = d.update(dt: 1.0 / 30, now: t0.addingTimeInterval(t), screen: screen)
                turns += out.events.count
                guard let v = out.info else { break }
                if first == nil { first = v.x }
                last = v.x
                XCTAssertEqual(v.seatY, screen.minY + d.tuning.seatHeight)
            }
            XCTAssertNil(out.info, "seed \(seed): gone within two minutes")
            XCTAssertTrue(turns == 1 || turns == 3, "seed \(seed): \(turns) turns")
            let fromLeft = first! < screen.midX
            XCTAssertEqual(last! < screen.midX, fromLeft, "seed \(seed): left by the side it came in on")
        }
    }

    func testSheRidesSpinsAtTurnsAndHopsOffBeforeItLeaves() {
        for seed in 1...6 {
            var rng = SeededRandom(seed: UInt64(seed))
            let vac = VacuumDirector(random: { rng.next(in: $0) })
            let b = PetBrain(position: CGPoint(x: screen.midX, y: screen.minY), random: { _ in 0.999 })
            b.tuning.napChance = 0
            vac.spawnSoon()
            var t = 0.0, rode = false, spun = false, hopped = false, turnsWhileRiding = 0
            var last: BrainOutput?
            while t < 150 {
                let dt = 1.0 / 60
                t += dt
                let now = t0.addingTimeInterval(t)
                let v = vac.update(dt: dt, now: now, screen: screen)
                var w = WorldSnapshot(screen: screen, active: nil)
                w.vacuum = v.info
                let o = b.update(dt: dt, now: now, world: w, metrics: PetMetrics())
                if let vi = v.info, ["sit", "spin"].contains(o.anim), abs(o.position.y - vi.seatY) < 0.5, abs(o.position.x - vi.x) < 10 {
                    rode = true
                    XCTAssertTrue(o.engaged, "riding is engaging")
                    if !v.events.isEmpty { turnsWhileRiding += 1 }
                }
                if o.anim == "spin" { spun = true }
                if rode, last?.anim != "leap", o.anim == "leap" { hopped = true }
                last = o
                if v.info == nil && rode { break }
            }
            XCTAssertTrue(rode, "seed \(seed): boarded the vacuum")
            if turnsWhileRiding > 0 { XCTAssertTrue(spun, "seed \(seed): spun when it turned") }
            XCTAssertTrue(hopped, "seed \(seed): leapt off")
            let p = last!.position
            XCTAssertTrue(screen.insetBy(dx: 20, dy: -1).contains(CGPoint(x: p.x, y: max(p.y, screen.minY))),
                          "seed \(seed): still on screen at \(p)")
        }
    }

    func testGetsDownOffHerWindowForARide() {
        var rng = SeededRandom(seed: 3)
        let vac = VacuumDirector(random: { rng.next(in: $0) })
        let w = TrackedWindow(id: 1, frame: CGRect(x: 500, y: 200, width: 500, height: 400))
        let b = PetBrain(position: CGPoint(x: 100, y: screen.minY), random: { $0.lowerBound })   // keen (0 < keen chance), steady pace
        b.tuning.napChance = 0
        var t = 0.0, rode = false
        // settle on the window first
        while t < 10 {
            t += 1.0 / 60
            _ = b.update(dt: 1.0 / 60, now: t0.addingTimeInterval(t),
                         world: WorldSnapshot(screen: screen, active: w), metrics: PetMetrics())
        }
        vac.spawnSoon()
        while t < 90 && !rode {
            t += 1.0 / 60
            let now = t0.addingTimeInterval(t)
            let v = vac.update(dt: 1.0 / 60, now: now, screen: screen)
            var world = WorldSnapshot(screen: screen, active: w)
            world.vacuum = v.info
            let o = b.update(dt: 1.0 / 60, now: now, world: world, metrics: PetMetrics())
            if let vi = v.info, ["sit", "spin"].contains(o.anim), abs(o.position.y - vi.seatY) < 0.5 { rode = true }
        }
        XCTAssertTrue(rode, "came down from the window and rode it")
    }
}
