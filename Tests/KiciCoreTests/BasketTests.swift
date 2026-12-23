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
