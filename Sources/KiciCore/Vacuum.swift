import Foundation
import CoreGraphics

/// What the renderer draws for the robot vacuum.
public struct VacuumOutput: Equatable, Sendable {
    public var position: CGPoint       // centre of its base, on the floor
    public var facingRight: Bool
}

/// What kici knows about it.
public struct VacuumInfo: Equatable, Sendable {
    public var id: Int
    public var x: CGFloat
    /// Where she sits: the middle of its lid.
    public var seatY: CGFloat
    public var facingRight: Bool
    public var speed: CGFloat
    /// Stopped and turning round (she spins with it).
    public var turning: Bool
    /// On its way out: the last leg, heading for the side it came in on.
    public var leaving: Bool
    /// The screen edge it will leave by.
    public var exitEdge: CGFloat
    public init(id: Int, x: CGFloat, seatY: CGFloat, facingRight: Bool, speed: CGFloat, turning: Bool,
                leaving: Bool, exitEdge: CGFloat) {
        self.id = id; self.x = x; self.seatY = seatY; self.facingRight = facingRight; self.speed = speed
        self.turning = turning; self.leaving = leaving; self.exitEdge = exitEdge
    }
}

public enum VacuumEvent: Equatable, Sendable {
    case turned(id: Int)
}

/// Now and then a robot vacuum trundles along the bottom of the screen. It comes in from a random side,
/// turns round once or three times, and leaves by the side it came in on.
public final class VacuumDirector {
    public struct Tuning: Sendable {
        public var spawnEvery: ClosedRange<Double> = 600...1500
        public var speed: CGFloat = 100
        /// Lid centre above the floor (art/vacuum_render.py TOP_Z * 80).
        public var seatHeight: CGFloat = 14.4
        public var turnTime: Double = 0.8
        public init() {}
    }

    struct Vac {
        let id: Int
        var x: CGFloat
        var dir: CGFloat
        var waypoints: [CGFloat]
        let exitX: CGFloat
        let exitEdge: CGFloat
        var turnUntil: Date?
        var flipAt: Date?
    }

    public var tuning = Tuning()
    private var vac: Vac?
    private var nextID = 1
    private var nextSpawnAt: Date?
    private var forceSpawn = false
    private let random: (ClosedRange<Double>) -> Double

    public init(random: @escaping (ClosedRange<Double>) -> Double = { Double.random(in: $0) }) {
        self.random = random
    }

    public func spawnSoon() { forceSpawn = true }
    public var isOut: Bool { vac != nil }

    public func update(dt rawDT: Double, now: Date, screen: CGRect, enabled: Bool = true)
        -> (draw: VacuumOutput?, info: VacuumInfo?, events: [VacuumEvent]) {
        let dt = CGFloat(rawDT < 0 ? 0 : min(rawDT, 0.1))
        var events: [VacuumEvent] = []
        if nextSpawnAt == nil { nextSpawnAt = now.addingTimeInterval(random(tuning.spawnEvery)) }
        if vac == nil, forceSpawn || (enabled && now >= nextSpawnAt!) {
            forceSpawn = false
            nextSpawnAt = now.addingTimeInterval(random(tuning.spawnEvery))
            vac = spawn(screen: screen)
        }
        guard var v = vac else { return (nil, nil, events) }

        if let until = v.turnUntil {
            if let f = v.flipAt, now >= f { v.dir = -v.dir; v.flipAt = nil }
            if now >= until { v.turnUntil = nil }
        } else {
            let target = v.waypoints.first ?? v.exitX
            let dx = target - v.x
            let step = min(abs(dx), tuning.speed * dt)
            v.x += dx >= 0 ? step : -step
            if abs(target - v.x) < 0.5 {
                if v.waypoints.isEmpty { vac = nil; return (nil, nil, events) }      // gone
                v.waypoints.removeFirst()
                v.turnUntil = now.addingTimeInterval(tuning.turnTime)
                v.flipAt = now.addingTimeInterval(tuning.turnTime / 2)
                events.append(.turned(id: v.id))
            }
        }
        vac = v
        let draw = VacuumOutput(position: CGPoint(x: v.x, y: screen.minY), facingRight: v.dir > 0)
        let info = VacuumInfo(id: v.id, x: v.x, seatY: screen.minY + tuning.seatHeight, facingRight: v.dir > 0,
                              speed: v.turnUntil == nil ? tuning.speed : 0, turning: v.turnUntil != nil,
                              leaving: v.waypoints.isEmpty && v.turnUntil == nil, exitEdge: v.exitEdge)
        return (draw, info, events)
    }

    /// In from a random side; turn points as fractions of the width measured from that side. One turn,
    /// or three (in, back, in again, then out), so it always leaves the way it came.
    private func spawn(screen s: CGRect) -> Vac {
        let fromLeft = random(0...1) < 0.5
        let w = s.width
        func at(_ f: Double) -> CGFloat { fromLeft ? s.minX + w * CGFloat(f) : s.maxX - w * CGFloat(f) }
        var fr = [random(0.55...0.9)]
        if random(0...1) < 0.4 {
            let back = random(0.2...max(0.21, fr[0] - 0.25))
            fr += [back, random(min(back + 0.2, 0.94)...0.95)]
        }
        let start = fromLeft ? s.minX - 40 : s.maxX + 40
        defer { nextID += 1 }
        return Vac(id: nextID, x: start, dir: fromLeft ? 1 : -1, waypoints: fr.map(at), exitX: start,
                   exitEdge: fromLeft ? s.minX : s.maxX)
    }
}
