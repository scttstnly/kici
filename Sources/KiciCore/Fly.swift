import Foundation
import CoreGraphics

/// Rev 19: a fly. Now and then one buzzes about near her for a minute, zigzagging; she tracks it,
/// chatters, and leaps to clap at it. Once in a while she gets it.
public final class FlyDirector {
    public private(set) var position: CGPoint?
    public var spawnEvery: ClosedRange<Double> = 600...1500
    public var catchChance = 0.2
    private var target = CGPoint.zero
    private var retargetAt = Date.distantPast
    private var leaveAt = Date.distantPast
    private var leaving = false
    private var nextAt: Date?
    private var force = false
    private let random: (ClosedRange<Double>) -> Double

    public init(random: @escaping (ClosedRange<Double>) -> Double = { Double.random(in: $0) }) { self.random = random }

    public func spawnSoon() { force = true }

    /// A clap at `p`: caught it?
    @discardableResult
    public func swat(at p: CGPoint) -> Bool {
        guard let f = position, !leaving, hypot(f.x - p.x, f.y - p.y) < 60 else { return false }
        if random(0...1) < catchChance { position = nil; nextAt = nil; return true }
        // missed: off it zips
        target = CGPoint(x: f.x + CGFloat(random(-220...220)), y: f.y + CGFloat(random(60...160)))
        retargetAt = Date().addingTimeInterval(0.6)
        return false
    }

    public func update(dt: Double, now: Date, screen: CGRect, near kici: CGPoint, enabled: Bool) -> CGPoint? {
        if position == nil {
            if nextAt == nil { nextAt = now.addingTimeInterval(random(spawnEvery)) }
            guard force || (enabled && now >= nextAt!) else { return nil }
            force = false; nextAt = nil; leaving = false
            let fromLeft = random(0...1) < 0.5
            position = CGPoint(x: fromLeft ? screen.minX - 10 : screen.maxX + 10, y: min(screen.maxY - 40, kici.y + CGFloat(random(80...260))))
            leaveAt = now.addingTimeInterval(random(40...65))
            retargetAt = .distantPast
        }
        guard var p = position else { return nil }
        if now >= leaveAt && !leaving { leaving = true; target = CGPoint(x: p.x, y: screen.maxY + 60) }
        if now >= retargetAt && !leaving {
            retargetAt = now.addingTimeInterval(random(0.35...1.1))
            let cx = min(max(kici.x + CGFloat(random(-320...320)), screen.minX + 30), screen.maxX - 30)
            let cy = min(max(kici.y + CGFloat(random(40...300)), screen.minY + 30), screen.maxY - 30)
            target = CGPoint(x: cx, y: cy)
        }
        let dx = target.x - p.x, dy = target.y - p.y, d = max(1, hypot(dx, dy))
        let speed: CGFloat = leaving ? 260 : 170
        p.x += dx / d * min(d, speed * CGFloat(dt)) + CGFloat(random(-1.5...1.5))
        p.y += dy / d * min(d, speed * CGFloat(dt)) + CGFloat(random(-1.5...1.5))
        position = p
        if leaving && p.y > screen.maxY + 40 { position = nil }
        return position
    }
}
