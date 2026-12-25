import Foundation
import CoreGraphics

/// Rev 16: the basket menu. Pick her up and a basket swings out on a hook at the right of the screen;
/// put her in it and the menu assembles beside it while she sits there watching your pointer. Lift her
/// out (or click away, or close it, or leave it long enough) and she hops out.
extension PetBrain {
    /// Put down in the basket, at `p` (the point her paws rest on inside it).
    public func putInBasket(at p: CGPoint, now: Date) {
        if state == .napping { wake(now: now) }
        place = .basket(at: p)
        position = p
        state = .resting
        leftBasketForFood = false
        hunt = nil; plan = nil; oneShot = nil; oneShotQueue = []; rubTarget = nil; callTarget = nil
        events.append(.inBasket)
    }

    /// The basket swings: she goes with it.
    public func basketMoved(to p: CGPoint) {
        if case .basket = place { place = .basket(at: p); position = p }
    }

    /// Out she hops (down and to the left, away from the screen edge).
    public func hopOutOfBasket(now: Date) {
        guard case .basket = place else { return }
        place = .air(vx: -150, vy: 280)
        state = .roaming
        idleSince = now
        events.append(.outOfBasket)
    }

    public var isInBasket: Bool { if case .basket = place { return true }; return false }
}
