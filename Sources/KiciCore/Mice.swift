import Foundation
import CoreGraphics

/// What kici can see of a mouse.
public struct MouseInfo: Equatable, Sendable {
    public var id: Int
    public var position: CGPoint
    public var windowID: Int        // 0 = floor
    public var visible: Bool        // out in the open (not still rising, not mid-escape)
    /// A friend (sharing her dish): she doesn't chase it, and it doesn't run from her.
    public var friendly = false
    public init(id: Int, position: CGPoint, windowID: Int, visible: Bool, friendly: Bool = false) {
        self.id = id; self.position = position; self.windowID = windowID; self.visible = visible; self.friendly = friendly
    }
}

/// What the renderer draws for a mouse.
public struct MouseOutput: Equatable, Sendable {
    public var id: Int
    public var anim: String         // mouse_<anim>
    public var position: CGPoint    // feet
    public var facingRight: Bool
    public var clipBelow: CGFloat?  // hide anything below this y: behind a window top / the screen bottom
}

public enum MouseEvent: Equatable, Sendable {
    case startled(id: Int, at: CGPoint)
}

/// Spawns and scripts the mice. They pop up from behind a window top (or the bottom of the screen),
/// scurry about, mug for the camera, tease kici, and leave by dropping back behind the window or
/// running off screen. They are not bound by the screen edges, and kici never catches one: they
/// startle and bolt whenever she gets close or pounces.
public final class MouseDirector {
    public struct Tuning: Sendable {
        public var spawnEvery: ClosedRange<Double> = 150...420
        public var scurrySpeed: CGFloat = 380
        public var fleeSpeed: CGFloat = 480
        public var fleeRadius: CGFloat = 170
        public var pounceRadius: CGFloat = 280
        public var maxMice = 2
        public init() {}
    }

    enum Beat: Equatable {
        case rise
        case pose(String, Double)                 // look, tease, butt, sniff, dance, wave, startle
        case scurry(to: CGFloat, speed: CGFloat)  // x in surface coordinates (offset)
        case sink
        case runOff(dir: CGFloat)
    }

    final class Mouse {
        let id: Int
        var windowID: Int
        var offset: CGFloat                      // x: from window minX (or absolute on the floor)
        var dy: CGFloat = -40                    // height above the surface (negative = hidden behind it)
        var facingRight = true
        var beats: [Beat] = []
        var beatEnds: Date?
        var anim = "peek"
        var fleeing = false
        var friendly = false
        var done = false
        var x0: CGFloat, x1: CGFloat             // walkable range in offset coordinates
        var edgeLeft: Bool, edgeRight: Bool      // that end of the surface is the screen edge
        init(id: Int, windowID: Int, offset: CGFloat, x0: CGFloat, x1: CGFloat, edgeLeft: Bool, edgeRight: Bool) {
            self.id = id; self.windowID = windowID; self.offset = offset
            self.x0 = x0; self.x1 = x1; self.edgeLeft = edgeLeft; self.edgeRight = edgeRight
        }
    }

    public var tuning = Tuning()
    private var mice: [Mouse] = []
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

    /// A mouse comes up beside her bowl (on the floor, at `x`) and shares what's left. She lets it.
    public func shareDish(x: CGFloat, now: Date) {
        guard mice.count < tuning.maxMice + 1 else { return }
        let m = Mouse(id: nextID, windowID: 0, offset: x, x0: x - 30, x1: x + 30, edgeLeft: false, edgeRight: false)
        nextID += 1
        m.friendly = true
        m.facingRight = random(0...1) < 0.5
        m.beats = [.rise, .pose("sniff", 2.0), .pose("look", 1.2), .pose("sniff", 2.5), .pose("dance", 1.4),
                   .pose("sniff", 2.0), .pose("wave", 1.0), .sink]
        mice.append(m)
    }
    public var count: Int { mice.count }

    public func update(dt rawDT: Double, now: Date, world: WorldSnapshot, kici: CGPoint, kiciAirborne: Bool,
                       enabled: Bool = true) -> (draw: [MouseOutput], seen: [MouseInfo], events: [MouseEvent]) {
        let dt = CGFloat(min(max(rawDT, 0), 0.1))
        let map: SurfaceMap
        if let c = cachedMap, cachedWindows == world.windows, c.screen == world.screen { map = c } else {
            map = SurfaceMap(world: world, tuning: NavTuning()); cachedMap = map; cachedWindows = world.windows
        }
        var events: [MouseEvent] = []

        if nextSpawnAt == nil { nextSpawnAt = now.addingTimeInterval(random(tuning.spawnEvery)) }
        if mice.count < tuning.maxMice, forceSpawn || (enabled && now >= nextSpawnAt!) {
            forceSpawn = false
            nextSpawnAt = now.addingTimeInterval(random(tuning.spawnEvery))
            spawn(map: map, kici: kici)
        }

        var draw: [MouseOutput] = []
        var seen: [MouseInfo] = []
        for m in mice {
            guard let base = surfaceY(m, map), let left = surfaceLeft(m, map) else { m.done = true; continue }
            var pos = CGPoint(x: left + m.offset, y: base + m.dy)

            // kici close, or pouncing nearby: startle and bolt
            let d = hypot(kici.x - pos.x, (kici.y - pos.y) * 1.4)
            if !m.fleeing && !m.friendly && m.dy > -20 && (d < tuning.fleeRadius || (kiciAirborne && d < tuning.pounceRadius)) {
                m.fleeing = true
                events.append(.startled(id: m.id, at: pos))
                m.beats = [.pose("startle", 0.3), escape(m, from: kici.x - left, map: map)]
                m.beatEnds = nil
            }
            step(m, dt: dt, now: now, kiciX: kici.x - left)
            pos = CGPoint(x: left + m.offset, y: base + m.dy)
            let clip: CGFloat? = m.dy < 0 ? base : nil
            draw.append(MouseOutput(id: m.id, anim: m.anim, position: pos, facingRight: m.facingRight, clipBelow: clip))
            seen.append(MouseInfo(id: m.id, position: pos, windowID: m.windowID, visible: m.dy > -4 && !m.fleeing, friendly: m.friendly))
            if pos.x < map.screen.minX - 140 || pos.x > map.screen.maxX + 140 { m.done = true }
        }
        mice.removeAll { $0.done }
        return (draw.filter { o in mice.contains { $0.id == o.id } }, seen.filter { s in mice.contains { $0.id == s.id } }, events)
    }

    // MARK: - script

    private func surfaceY(_ m: Mouse, _ map: SurfaceMap) -> CGFloat? {
        m.windowID == 0 ? map.screen.minY : map.perchY(m.windowID)
    }

    private func surfaceLeft(_ m: Mouse, _ map: SurfaceMap) -> CGFloat? {
        m.windowID == 0 ? 0 : map.rects[m.windowID]?.minX
    }

    private func spawn(map: SurfaceMap, kici: CGPoint) {
        // candidate surfaces: visible window tops wide enough, and the floor (from the bottom edge)
        var cands = map.surfaces.filter { !$0.isFloor && $0.width >= 150 }
        if random(0...1) < 0.25 || cands.isEmpty { cands = [map.surfaces[0]] }
        // prefer a spot away from kici
        var best: (Surface, CGFloat)?
        for _ in 0..<8 {
            let s = cands[Int(random(0...Double(cands.count) - 0.001))]
            let x = CGFloat(random(Double(s.x0 + 30)...Double(max(s.x0 + 31, s.x1 - 30))))
            let d = hypot(x - kici.x, s.y - kici.y)
            if best == nil || d > hypot(best!.1 - kici.x, best!.0.y - kici.y) { best = (s, x) }
            if d > 320 { break }
        }
        guard let (s, x) = best else { return }
        let left = s.isFloor ? 0 : (map.rects[s.windowID]?.minX ?? 0)
        let m = Mouse(id: nextID, windowID: s.windowID, offset: x - left, x0: s.x0 - left + 10, x1: s.x1 - left - 10,
                      edgeLeft: s.x0 <= map.screen.minX + 2, edgeRight: s.x1 >= map.screen.maxX - 2)
        nextID += 1
        m.facingRight = random(0...1) < 0.5
        var beats: [Beat] = [.rise, .pose("look", random(0.9...1.5))]
        let n = Int(random(2...4.99))
        for i in 0..<n {
            if i % 2 == 0 {
                let tx = CGFloat(random(Double(m.x0)...Double(max(m.x0 + 1, m.x1))))
                beats.append(.scurry(to: tx, speed: tuning.scurrySpeed))
            }
            let pick = ["look", "tease", "butt", "sniff", "dance", "tease"][Int(random(0...5.999))]
            beats.append(.pose(pick, random(1.0...1.8)))
        }
        // exit: run off a screen-edge end, or wave and drop back behind the window
        if (m.edgeLeft || m.edgeRight) && random(0...1) < 0.6 {
            beats.append(.runOff(dir: m.edgeRight && (!m.edgeLeft || random(0...1) < 0.5) ? 1 : -1))
        } else {
            beats.append(.pose("wave", random(0.8...1.2)))
            beats.append(.sink)
        }
        m.beats = beats
        mice.append(m)
    }

    private func escape(_ m: Mouse, from kx: CGFloat, map: SurfaceMap) -> Beat {
        let away: CGFloat = kx < m.offset ? 1 : -1
        if (away > 0 && m.edgeRight) || (away < 0 && m.edgeLeft) { return .runOff(dir: away) }
        return .sink
    }

    private func step(_ m: Mouse, dt: CGFloat, now: Date, kiciX: CGFloat) {
        guard let beat = m.beats.first else { m.done = true; return }
        func next() { m.beats.removeFirst(); m.beatEnds = nil }
        switch beat {
        case .rise:
            m.anim = "peek"
            m.dy = min(0, m.dy + 90 * dt)
            if m.dy >= 0 { next() }
        case .pose(let name, let secs):
            if m.beatEnds == nil { m.beatEnds = now.addingTimeInterval(secs) }
            m.anim = name
            switch name {
            case "tease", "look", "dance": m.facingRight = kiciX >= m.offset     // play to her
            case "butt": m.facingRight = kiciX < m.offset                         // rump toward her
            default: break
            }
            if now >= m.beatEnds! { next() }
        case .scurry(let to, let speed):
            m.anim = "scurry"
            let dx = to - m.offset
            m.facingRight = dx >= 0
            m.offset += (dx > 0 ? 1 : -1) * min(abs(dx), speed * dt)
            if abs(to - m.offset) < 1 { next() }
        case .runOff(let dir):
            m.anim = "scurry"
            m.facingRight = dir > 0
            m.offset += dir * (m.fleeing ? tuning.fleeSpeed : tuning.scurrySpeed) * dt
            // keep running; update() retires it once it's well past the screen edge
        case .sink:
            m.anim = "peek"
            m.dy -= (m.fleeing ? 260 : 120) * dt
            if m.dy <= -48 { m.done = true }
        }
    }
}
