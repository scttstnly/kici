import Foundation
import CoreGraphics

/// What the renderer draws for the visitor cat (kici's own strips, variant "visitor").
public struct VisitorOutput: Equatable, Sendable {
    public var position: CGPoint
    public var facingRight: Bool
    public var anim: String
    public var animRate: Double
}

/// What kici knows about it.
public struct VisitorInfo: Equatable, Sendable {
    public var id: Int
    public var x: CGFloat
    public var facingRight: Bool
    /// Stopped (sitting, grooming, greeting) rather than walking.
    public var settled: Bool
    public var leaving: Bool
    public init(id: Int, x: CGFloat, facingRight: Bool, settled: Bool, leaving: Bool) {
        self.id = id; self.x = x; self.facingRight = facingRight; self.settled = settled; self.leaving = leaving
    }
}

public enum VisitorEvent: Equatable, Sendable {
    case arrived(id: Int)
    case left(id: Int, metKici: Bool, hissedAt: Bool)
}

/// A stray that wanders along the bottom of the screen now and then. It stops partway, sits and grooms,
/// then carries on out the far side. How it treats kici depends on their friendship (0...1, kept by the
/// app): a stranger hisses back and bolts if she hisses; an acquaintance slow-blinks; a friend headbumps
/// and grooms with her.
public final class VisitorDirector {
    public struct Tuning: Sendable {
        public var spawnEvery: ClosedRange<Double> = 1800...5400
        public var walkSpeed: CGFloat = 85
        public var fleeSpeed: CGFloat = 520
        public var stay: ClosedRange<Double> = 18...35
        public init() {}
    }

    enum Phase: Equatable { case walkIn, settle, walkOut, flee }

    struct Cat {
        let id: Int
        var x: CGFloat
        var dir: CGFloat
        let stopX: CGFloat
        let exitX: CGFloat
        let entryX: CGFloat
        var phase: Phase = .walkIn
        var settleUntil = Date.distantFuture
        var anim = "run"
        var poseUntil = Date.distantPast
        var met = false
        var hissedAt = false
    }

    public var tuning = Tuning()
    private var cat: Cat?
    private var nextID = 1
    private var nextSpawnAt: Date?
    private var forceSpawn = false
    private let random: (ClosedRange<Double>) -> Double

    public init(random: @escaping (ClosedRange<Double>) -> Double = { Double.random(in: $0) }) {
        self.random = random
    }

    public func spawnSoon() { forceSpawn = true }
    public var isOut: Bool { cat != nil }

    /// kici: where she is, whether she's on the floor, and the anim she's playing (hiss / headbump / ...).
    public func update(dt rawDT: Double, now: Date, screen: CGRect, kici: CGPoint, kiciOnFloor: Bool,
                       kiciAnim: String, friendship: Double, enabled: Bool = true)
        -> (draw: VisitorOutput?, info: VisitorInfo?, events: [VisitorEvent]) {
        let dt = CGFloat(rawDT < 0 ? 0 : min(rawDT, 0.1))
        var events: [VisitorEvent] = []
        if nextSpawnAt == nil { nextSpawnAt = now.addingTimeInterval(random(tuning.spawnEvery)) }
        if cat == nil, forceSpawn || (enabled && now >= nextSpawnAt!) {
            forceSpawn = false
            nextSpawnAt = now.addingTimeInterval(random(tuning.spawnEvery))
            let fromLeft = random(0...1) < 0.5
            let f = CGFloat(random(0.3...0.7))
            let entry = fromLeft ? screen.minX - 60 : screen.maxX + 60
            let exit = fromLeft ? screen.maxX + 60 : screen.minX - 60
            cat = Cat(id: nextID, x: entry, dir: fromLeft ? 1 : -1,
                      stopX: fromLeft ? screen.minX + screen.width * f : screen.maxX - screen.width * f,
                      exitX: exit, entryX: entry)
            nextID += 1
        }
        guard var c = cat else { return (nil, nil, events) }
        let dk = kici.x - c.x
        let near = kiciOnFloor && abs(dk) < 320
        if near { c.met = true }
        var rate = 1.0

        // she hissed at it: a stranger hisses back, then bolts the way it came
        if near && kiciAnim == "hiss" && friendship < 0.3 && c.phase != .flee {
            c.hissedAt = true
            c.phase = .flee
            c.dir = dk > 0 ? -1 : 1
            c.anim = "hiss"; c.poseUntil = now.addingTimeInterval(1.2)
        }

        switch c.phase {
        case .walkIn:
            c.anim = "run"; rate = 0.35
            step(&c, to: c.stopX, speed: tuning.walkSpeed, dt: dt)
            if abs(c.x - c.stopX) < 1 {
                c.phase = .settle
                c.settleUntil = now.addingTimeInterval(random(tuning.stay))
                events.append(.arrived(id: c.id))
            }
        case .settle:
            if near { c.dir = dk > 0 ? 1 : -1 }
            if near && abs(dk) < 70 && friendship >= 0.7 && kiciAnim == "headbump" && c.anim != "headbump" {
                c.poseUntil = now                                      // she's bumping: bump back right away
            }
            if now >= c.poseUntil {
                // what it does while it hangs about depends on how well they know each other
                let close = near && abs(dk) < 70
                if close && friendship >= 0.7 && kiciAnim == "headbump" {
                    c.anim = "headbump"; c.poseUntil = now.addingTimeInterval(2.0)
                } else if close && friendship >= 0.7 {
                    c.anim = "groom"; c.poseUntil = now.addingTimeInterval(3.0)
                } else if near && friendship >= 0.3 && abs(dk) < 200 {
                    c.anim = random(0...1) < 0.5 ? "slowblink" : "sit"; c.poseUntil = now.addingTimeInterval(2.0)
                } else if near && friendship < 0.3 {
                    c.anim = "sit"; c.poseUntil = now.addingTimeInterval(1.0)          // wary
                } else {
                    let r = random(0...1)
                    c.anim = r < 0.45 ? "groom" : r < 0.8 ? "sit" : "rest"
                    c.poseUntil = now.addingTimeInterval(random(2.5...5))
                }
            }
            if now >= c.settleUntil {
                c.phase = .walkOut
                c.dir = c.exitX > c.x ? 1 : -1
            }
        case .walkOut:
            c.anim = "run"; rate = 0.35
            step(&c, to: c.exitX, speed: tuning.walkSpeed, dt: dt)
        case .flee:
            if now >= c.poseUntil {
                c.anim = "run"; rate = 1.6
                let out = c.dir > 0 ? screen.maxX + 60 : screen.minX - 60
                step(&c, to: out, speed: tuning.fleeSpeed, dt: dt)
            }
        }
        let out = c.phase == .walkOut || c.phase == .flee
        if out && (c.x <= screen.minX - 55 || c.x >= screen.maxX + 55) {
            events.append(.left(id: c.id, metKici: c.met, hissedAt: c.hissedAt))
            cat = nil
            return (nil, nil, events)
        }
        cat = c
        let draw = VisitorOutput(position: CGPoint(x: c.x, y: screen.minY), facingRight: c.dir > 0, anim: c.anim,
                                 animRate: rate)
        let info = VisitorInfo(id: c.id, x: c.x, facingRight: c.dir > 0, settled: c.phase == .settle,
                               leaving: c.phase == .walkOut || c.phase == .flee)
        return (draw, info, events)
    }

    private func step(_ c: inout Cat, to x: CGFloat, speed: CGFloat, dt: CGFloat) {
        let dx = x - c.x
        let d = min(abs(dx), speed * dt)
        c.x += dx >= 0 ? d : -d
        if abs(dx) > 0.5 { c.dir = dx > 0 ? 1 : -1 }
    }
}
