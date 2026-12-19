import Foundation
import CoreGraphics

public struct BirdOutput: Equatable, Sendable {
    public var id: Int
    public var anim: String          // bird_<anim>
    public var position: CGPoint     // feet
    public var facingRight: Bool
}

public enum BirdEvent: Equatable, Sendable {
    case mocked(id: Int, at: CGPoint)    // laughing at her (draw notes)
    case flushed(id: Int, at: CGPoint)   // took off in a hurry (draw a feather puff)
}

/// Birds fly in from above the screen, perch on a window top, hop about and preen, laugh at kici, and
/// fly off again (they ignore the screen edges). She never catches one: when she gets close or
/// pounces they take off, sometimes just to another window, where they turn round and mock her.
public final class BirdDirector {
    public struct Tuning: Sendable {
        public var spawnEvery: ClosedRange<Double> = 240...600
        public var stay: ClosedRange<Double> = 10...25
        public var flySpeed: CGFloat = 520
        public var fleeRadius: CGFloat = 200
        public var pounceRadius: CGFloat = 320
        public var relocateChance = 0.55
        public var mockRange: ClosedRange<CGFloat> = 200...700   // she's watching from here: laugh at her
        public init() {}
    }

    enum Beat: Equatable { case pose(String, Double), hop(CGFloat) }

    final class Bird {
        let id: Int
        var windowID = 0
        var offset: CGFloat = 0
        var perched = false
        var facingRight = true
        // flight (absolute coordinates; the landing point is re-aimed each frame at a moving window)
        var from = CGPoint.zero
        var to = CGPoint.zero
        var t: Double = 0
        var duration: Double = 1
        var leaving = false
        var beats: [Beat] = []
        var beatEnds: Date?
        var hopFrom: CGFloat = 0
        var leaveAt = Date.distantFuture
        var anim = "fly"
        var mockedAt = Date.distantPast
        var escapes = 0
        var done = false
        init(id: Int) { self.id = id }
    }

    public var tuning = Tuning()
    private var birds: [Bird] = []
    private var nextID = 1
    private var nextSpawnAt: Date?
    private var forceSpawn = false
    private var cachedMap: SurfaceMap?
    private var cachedWindows: [TrackedWindow] = []
    private let random: (ClosedRange<Double>) -> Double

    public init(random: @escaping (ClosedRange<Double>) -> Double = { Double.random(in: $0) }) {
        self.random = random
    }

    public func spawnSoon() { forceSpawn = true }
    public var count: Int { birds.count }

    public func update(dt rawDT: Double, now: Date, world: WorldSnapshot, kici: CGPoint, kiciAirborne: Bool,
                       enabled: Bool = true) -> (draw: [BirdOutput], seen: [MouseInfo], events: [BirdEvent]) {
        let dt = rawDT < 0 ? 0 : min(rawDT, 0.1)
        let map: SurfaceMap
        if let c = cachedMap, cachedWindows == world.windows, c.screen == world.screen { map = c } else {
            map = SurfaceMap(world: world, tuning: NavTuning()); cachedMap = map; cachedWindows = world.windows
        }
        var events: [BirdEvent] = []
        if nextSpawnAt == nil { nextSpawnAt = now.addingTimeInterval(random(tuning.spawnEvery)) }
        if birds.count < 2, forceSpawn || (enabled && now >= nextSpawnAt!) {
            forceSpawn = false
            nextSpawnAt = now.addingTimeInterval(random(tuning.spawnEvery))
            let b = Bird(id: nextID); nextID += 1
            let fromLeft = random(0...1) < 0.5
            b.from = CGPoint(x: fromLeft ? map.screen.minX - 80 : map.screen.maxX + 80,
                             y: map.screen.maxY + CGFloat(random(40...160)))
            if pickPerch(b, map: map, avoid: kici) { birds.append(b) }
        }

        var draw: [BirdOutput] = []
        var seen: [MouseInfo] = []
        for b in birds {
            if b.perched {
                guard let r = map.rects[b.windowID], let top = map.perchY(b.windowID) else { takeOff(b, map: map, flee: false); continue }
                let pos = CGPoint(x: r.minX + b.offset, y: top)
                let d = hypot(kici.x - pos.x, (kici.y - pos.y) * 1.3)
                if d < tuning.fleeRadius || (kiciAirborne && d < tuning.pounceRadius) {
                    events.append(.flushed(id: b.id, at: pos))
                    b.escapes += 1
                    if b.escapes <= 2 && random(0...1) < tuning.relocateChance {
                        b.from = pos
                        if !pickPerch(b, map: map, avoid: kici, minDistance: 350) { takeOff(b, map: map, flee: true) }
                        else { b.beats.insert(.pose("mock", 1.6), at: 0) }      // landed somewhere safe: laugh
                    } else {
                        takeOff(b, map: map, flee: true)
                    }
                } else {
                    perchStep(b, now: now, dt: dt, kici: kici, pos: pos, events: &events)
                }
            } else {
                // flying: re-aim at the perch (the window may move), arc a little
                if !b.leaving, let r = map.rects[b.windowID], let top = map.perchY(b.windowID) {
                    b.to = CGPoint(x: r.minX + b.offset, y: top)
                } else if !b.leaving {
                    takeOff(b, map: map, flee: false)
                }
                b.t += dt / b.duration
                b.anim = "fly"
                b.facingRight = b.to.x >= b.from.x
                if b.t >= 1 {
                    if b.leaving { b.done = true }
                    else {
                        b.perched = true
                        b.anim = "perch"
                        b.leaveAt = now.addingTimeInterval(random(tuning.stay))
                    }
                }
            }
            let p = position(b, map: map)
            draw.append(BirdOutput(id: b.id, anim: b.anim, position: p, facingRight: b.facingRight))
            seen.append(MouseInfo(id: 1000 + b.id, position: p, windowID: b.windowID, visible: b.perched))
        }
        birds.removeAll { $0.done }
        let alive = Set(birds.map(\.id))
        return (draw.filter { alive.contains($0.id) }, seen.filter { alive.contains($0.id - 1000) }, events)
    }

    private func position(_ b: Bird, map: SurfaceMap) -> CGPoint {
        if b.perched, let r = map.rects[b.windowID], let top = map.perchY(b.windowID) {
            return CGPoint(x: r.minX + b.offset, y: top)
        }
        let k = CGFloat(min(b.t, 1))
        let e = k * k * (3 - 2 * k)
        let arc = sin(.pi * k) * (b.leaving ? 40 : 90)
        return CGPoint(x: b.from.x + (b.to.x - b.from.x) * e, y: b.from.y + (b.to.y - b.from.y) * e + arc)
    }

    /// Choose a visible window top away from kici and fly there. False if there's nowhere to go.
    @discardableResult
    private func pickPerch(_ b: Bird, map: SurfaceMap, avoid kici: CGPoint, minDistance: CGFloat = 250) -> Bool {
        let cands = map.surfaces.filter { !$0.isFloor && $0.width >= 90 }
        guard !cands.isEmpty else { return false }
        var best: (Surface, CGFloat)?
        for _ in 0..<10 {
            let s = cands[Int(random(0...Double(cands.count) - 0.001))]
            let x = CGFloat(random(Double(s.x0 + 25)...Double(max(s.x0 + 26, s.x1 - 25))))
            let d = hypot(x - kici.x, s.y - kici.y)
            if best == nil || d > hypot(best!.1 - kici.x, best!.0.y - kici.y) { best = (s, x) }
            if d > minDistance { break }
        }
        guard let (s, x) = best, let r = map.rects[s.windowID] else { return false }
        b.windowID = s.windowID
        b.offset = x - r.minX
        b.to = CGPoint(x: x, y: s.y)
        b.t = 0
        b.duration = Double(max(0.6, hypot(b.to.x - b.from.x, b.to.y - b.from.y) / tuning.flySpeed))
        b.perched = false
        b.leaving = false
        b.beats = []
        b.beatEnds = nil
        return true
    }

    private func takeOff(_ b: Bird, map: SurfaceMap, flee: Bool) {
        let p = position(b, map: map)
        b.from = p
        let dir: CGFloat = random(0...1) < 0.5 ? -1 : 1
        b.to = CGPoint(x: p.x + dir * CGFloat(random(300...700)), y: map.screen.maxY + 200)
        b.t = 0
        b.duration = Double(max(0.6, hypot(b.to.x - p.x, b.to.y - p.y) / (tuning.flySpeed * (flee ? 1.4 : 1))))
        b.perched = false
        b.leaving = true
    }

    private func perchStep(_ b: Bird, now: Date, dt: Double, kici: CGPoint, pos: CGPoint, events: inout [BirdEvent]) {
        if now >= b.leaveAt && b.beats.isEmpty { takeOff(b, map: cachedMap!, flee: false); return }
        // she's watching from a distance and can't get at us: laugh at her now and then
        let d = hypot(kici.x - pos.x, kici.y - pos.y)
        if b.beats.isEmpty && tuning.mockRange.contains(d) && now.timeIntervalSince(b.mockedAt) > 6 && random(0...1) < 0.5 {
            b.beats.append(.pose("mock", random(1.2...2.0)))
        }
        if b.beats.isEmpty {
            switch Int(random(0...3.999)) {
            case 0: b.beats.append(.pose("preen", random(1.5...3)))
            case 1: b.beats.append(.hop(CGFloat(random(-45...45))))
            case 2: b.beats.append(.pose("look", random(1...2)))
            default: b.beats.append(.pose("perch", random(1...2.5)))
            }
        }
        switch b.beats[0] {
        case .pose(let name, let secs):
            if b.beatEnds == nil {
                b.beatEnds = now.addingTimeInterval(secs)
                if name == "mock" { b.mockedAt = now; events.append(.mocked(id: b.id, at: pos)) }
            }
            b.anim = name
            if name == "mock" || name == "look" { b.facingRight = kici.x >= pos.x }
            if now >= b.beatEnds! { b.beats.removeFirst(); b.beatEnds = nil }
        case .hop(let dx):
            if b.beatEnds == nil { b.beatEnds = now.addingTimeInterval(0.5); b.hopFrom = b.offset; b.facingRight = dx >= 0 }
            b.anim = "hop"
            b.offset += dx * CGFloat(dt / 0.5)
            if let r = cachedMap?.rects[b.windowID] { b.offset = min(max(b.offset, 12), r.width - 12) }
            if now >= b.beatEnds! { b.beats.removeFirst(); b.beatEnds = nil }
        }
    }
}
