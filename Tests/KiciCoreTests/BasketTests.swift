import XCTest
import CoreGraphics
@testable import KiciCore

/// Rev 16: the basket menu.
final class BasketTests: XCTestCase {
    let screen = CGRect(x: 0, y: 80, width: 1512, height: 870)
    let t0 = Date(timeIntervalSince1970: 2_000_000)

    func step(_ b: PetBrain, _ t: Double) -> BrainOutput {
        b.update(dt: 1.0 / 60, now: t0.addingTimeInterval(t), world: WorldSnapshot(screen: screen, active: nil), metrics: PetMetrics())
    }

    func testSitsInTheBasketAndSwingsWithIt() {
        let b = PetBrain(position: CGPoint(x: 400, y: screen.minY), random: { $0.lowerBound })
        _ = step(b, 0)
        b.hold(at: CGPoint(x: 1300, y: 500), now: t0)
        b.putInBasket(at: CGPoint(x: 1400, y: 420), now: t0)
        var o = step(b, 0.1)
        XCTAssertTrue(o.events.contains(.inBasket))
        XCTAssertEqual(o.anim, "basket")
        XCTAssertTrue(o.engaged)
        for i in 0..<120 {                                    // two seconds: she stays put, swinging with it
            b.basketMoved(to: CGPoint(x: 1400 + CGFloat(i % 10), y: 420))
            o = step(b, 0.1 + Double(i) / 60)
        }
        XCTAssertEqual(o.anim, "basket")
        XCTAssertEqual(o.position.y, 420, accuracy: 0.5)
        XCTAssertTrue(b.isInBasket)
    }

    func testHopsOutAndLands() {
        let b = PetBrain(position: CGPoint(x: 400, y: screen.minY), random: { $0.lowerBound })
        _ = step(b, 0)
        b.putInBasket(at: CGPoint(x: 1400, y: 420), now: t0)
        _ = step(b, 0.1)
        b.hopOutOfBasket(now: t0.addingTimeInterval(0.2))
        var sawOut = false, o = step(b, 0.2)
        for i in 0..<240 { o = step(b, 0.2 + Double(i) / 60); if o.events.contains(.outOfBasket) { sawOut = true } }
        XCTAssertTrue(sawOut || !b.isInBasket)
        XCTAssertFalse(b.isInBasket)
        XCTAssertLessThan(o.position.x, 1400, "away from the edge")
        XCTAssertEqual(o.position.y, screen.minY, accuracy: 1, "landed")
    }

    func testLiftingHerOutTakesHerOutOfTheBasket() {
        let b = PetBrain(position: CGPoint(x: 400, y: screen.minY), random: { $0.lowerBound })
        _ = step(b, 0)
        b.putInBasket(at: CGPoint(x: 1400, y: 420), now: t0)
        _ = step(b, 0.1)
        b.hold(at: CGPoint(x: 1300, y: 500), now: t0.addingTimeInterval(0.2))
        _ = step(b, 0.2)
        XCTAssertFalse(b.isInBasket)
    }
}

/// Rev 21: looking up, no flicker, food while she's in the basket, climbing.
final class LookUpTests: XCTestCase {
    let screen = CGRect(x: 0, y: 80, width: 1512, height: 870)
    let t0 = Date(timeIntervalSince1970: 2_000_000)

    func testAPointerWobblingRightAboveHerDoesntFlickHerHead() {
        let w = TrackedWindow(id: 1, frame: CGRect(x: 300, y: 80, width: 800, height: 300))
        let b = PetBrain(position: CGPoint(x: 700, y: 380), random: { $0.lowerBound })
        b.zoomiesEnabled = false; b.knickEnabled = false; b.giftsEnabled = false; b.tuning.napChance = 0
        b.forceBored(now: t0)
        var flips = 0, last: Bool?, lookedUp = false
        var t = 0.0, x: CGFloat = 700
        while t < 16 {
            t += 1.0 / 60
            let wobble: CGFloat = Int(t * 60) % 2 == 0 ? 3 : -3                  // straight above her, jittering
            let o = b.update(dt: 1.0 / 60, now: t0.addingTimeInterval(t),
                             world: WorldSnapshot(screen: screen, active: w, cursor: CGPoint(x: x + wobble, y: 700)), metrics: PetMetrics())
            if t > 4 { if let l = last, l != o.facingRight { flips += 1 } } else { x = o.position.x }   // (once she's settled)
            last = o.facingRight
            if o.anim == "lookup" { lookedUp = true }
        }
        XCTAssertLessThan(flips, 6, "no flicking back and forth")
        XCTAssertTrue(lookedUp, "she looks up at it")
    }

    func testFoodGetsHerOutOfTheBasket() {
        let b = PetBrain(position: CGPoint(x: 400, y: screen.minY), random: { $0.lowerBound })
        _ = b.update(dt: 1.0 / 60, now: t0, world: WorldSnapshot(screen: screen, active: nil), metrics: PetMetrics())
        b.putInBasket(at: CGPoint(x: 1400, y: 420), now: t0)
        var w = WorldSnapshot(screen: screen, active: nil); w.bowl = CGPoint(x: 800, y: 80); w.bowlFull = true
        var ate = false, t = 0.0
        while t < 20 {
            t += 1.0 / 60
            let o = b.update(dt: 1.0 / 60, now: t0.addingTimeInterval(t), world: w, metrics: PetMetrics())
            if o.anim == "eat" { ate = true; break }
        }
        XCTAssertFalse(b.isInBasket)
        XCTAssertTrue(b.leftBasketForFood)
        XCTAssertTrue(ate, "off to her bowl")
    }
}
