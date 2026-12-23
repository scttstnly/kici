import Foundation
import CoreGraphics

/// Something the cat can stand on: the visible part of a window's top edge (if there's room above it for
/// her), the visible part of a window's bottom edge (a "ledge", see `SurfaceMap.ledge`), or the floor.
public struct Surface: Equatable, Sendable {
    public var windowID: Int          // 0 = the floor (bottom of the screen's visible frame)
    public var y: CGFloat
    public var x0: CGFloat
    public var x1: CGFloat
    public var isFloor: Bool { windowID == 0 }
    public var width: CGFloat { x1 - x0 }
    public func contains(_ x: CGFloat, margin: CGFloat = 0) -> Bool { x >= x0 + margin && x <= x1 - margin }
}

/// One step of a route. Every route alternates "walk to the take-off point" with an action.
public enum Move: Equatable, Sendable {
    case walk(x: CGFloat)
    /// Ballistic hop to `to`. `cornerX` is the near corner of the landing surface (a near miss hangs there).
    case jump(to: CGPoint, cornerX: CGFloat?, windowID: Int)
    /// Climb a window's side edge from `bottomY` (leaping up to it first if needed) to its top.
    case climb(wallX: CGFloat, catOnLeft: Bool, windowID: Int, bottomY: CGFloat, topY: CGFloat)
}

public struct NavTuning: Sendable {
    public var maxJumpUp: CGFloat = 170
    public var maxJumpDist: CGFloat = 380
    public var clearance: CGFloat = 46        // a window bottom closer than this above a top hides it
    public var minSurface: CGFloat = 44
    public var minWindowWidth: CGFloat = 120
    public var standoff: CGFloat = 20
    public var topInset: CGFloat = 36
    public var wallReachBelow: CGFloat = 160  // can leap this far up to the bottom of a floating window's side
    /// A window's top only counts as somewhere to stand if there's this much room above it (her height,
    /// ears and all) below the top of the screen's visible frame.
    public var headroom: CGFloat = 96
    /// A window's bottom edge counts as a ledge if it's at least this far above the floor.
    public var ledgeAboveFloor: CGFloat = 60
    public var runSpeed: CGFloat = 300
    public var climbSpeed: CGFloat = 260
    public init() {}
}

/// All surfaces on one screen, rebuilt from each window poll.
public struct SurfaceMap: Sendable {
    public let surfaces: [Surface]
    public let screen: CGRect
    public let rects: [Int: CGRect]
    public let cap: CGFloat
    /// Front-to-back index of each window (0 = frontmost). The floor is behind everything.
    public let z: [Int: Int]
    let t: NavTuning

    /// Bottom edges ("ledges") are surfaces too. They need their own id: the window's id plus this.
    public static let ledgeBase = 1 << 40
    public static func ledge(_ id: Int) -> Int { id + ledgeBase }
    public static func isLedge(_ id: Int) -> Bool { id >= ledgeBase }
    /// The real window behind a surface id (a ledge's window, or the id itself).
    public static func window(of id: Int) -> Int { id >= ledgeBase ? id - ledgeBase : id }
    /// Furniture (the cat tree's platforms, the step stool's steps) comes in as little windows with ids
    /// from here up: small, and never anything she'd sit inside or knock things off.
    public static let furnitureBase = 1 << 30
    public static func isFurniture(_ id: Int) -> Bool { window(of: id) >= furnitureBase }

    /// Where to go to be "on" window `id`: its top if she fits there, else its bottom edge.
    public func home(of id: Int) -> Int {
        if surfaces.contains(where: { $0.windowID == id }) { return id }
        let l = SurfaceMap.ledge(id)
        return surfaces.contains(where: { $0.windowID == l }) ? l : id
    }

    public init(world: WorldSnapshot, tuning: NavTuning) {
        t = tuning
        screen = world.screen
        cap = world.screen.maxY - tuning.headroom
        var out = [Surface(windowID: 0, y: world.screen.minY, x0: world.screen.minX, x1: world.screen.maxX)]
        var rects: [Int: CGRect] = [:]
        var z: [Int: Int] = [:]
        let ws = world.windows
        for (i, w) in ws.enumerated() where z[w.id] == nil { z[w.id] = i }
        self.z = z
        for (i, w) in ws.enumerated() {
            let r = w.frame
            rects[w.id] = r
            rects[SurfaceMap.ledge(w.id)] = r
            let furniture = SurfaceMap.isFurniture(w.id)
            guard r.intersects(world.screen), furniture || r.width >= tuning.minWindowWidth,
                  r.maxY > world.screen.minY + (furniture ? 10 : 30) else { continue }
            // the parts of the edge at height y not covered by windows in front of this one
            func visible(at y: CGFloat) -> [(CGFloat, CGFloat)] {
                var segs = [(max(r.minX, world.screen.minX), min(r.maxX, world.screen.maxX))]
                for f in ws[0..<i] {
                    let fr = f.frame
                    guard fr.minY < y + tuning.clearance, fr.maxY > y - 2 else { continue }
                    segs = segs.flatMap { s -> [(CGFloat, CGFloat)] in
                        if fr.maxX <= s.0 || fr.minX >= s.1 { return [s] }
                        var parts: [(CGFloat, CGFloat)] = []
                        if fr.minX > s.0 { parts.append((s.0, fr.minX)) }
                        if fr.maxX < s.1 { parts.append((fr.maxX, s.1)) }
                        return parts
                    }
                }
                return segs.filter { $0.1 - $0.0 >= (furniture ? 16 : tuning.minSurface) }
            }
            // the top, if she fits under the top of the screen standing on it
            if r.maxY <= cap {
                for s in visible(at: r.maxY) { out.append(Surface(windowID: w.id, y: r.maxY, x0: s.0, x1: s.1)) }
            }
            // the bottom edge, as a ledge, if it's up off the floor
            if !furniture && r.minY >= world.screen.minY + tuning.ledgeAboveFloor && r.minY <= cap {
                for s in visible(at: r.minY) {
                    out.append(Surface(windowID: SurfaceMap.ledge(w.id), y: r.minY, x0: s.0, x1: s.1))
                }
            }
        }
        for (id, f) in world.frames where rects[id] == nil { rects[id] = f }
        surfaces = out
        self.rects = rects
    }

    /// Standing height on surface `id`: a ledge's bottom edge, or a top (nil if she doesn't fit there).
    public func perchY(_ id: Int) -> CGFloat? {
        guard let r = rects[id] else { return nil }
        if SurfaceMap.isLedge(id) { return r.minY }
        return r.maxY <= cap ? r.maxY : nil
    }

    /// Surface under a standing point (tolerance in pt), highest first.
    public func standing(at p: CGPoint, tolerance: CGFloat = 6) -> Surface? {
        surfaces.filter { abs($0.y - p.y) <= tolerance && $0.contains(p.x, margin: -4) }.max { $0.y < $1.y }
    }

    /// Highest surface crossed when falling from y0 to y1 at x.
    public func landing(x: CGFloat, from y0: CGFloat, to y1: CGFloat) -> Surface? {
        surfaces.filter { $0.y <= y0 + 0.5 && $0.y >= y1 && $0.contains(x, margin: -2) }.max { $0.y < $1.y }
    }

    // MARK: planning

    struct Edge { var to: Int; var cost: Double; var moves: [Move]; var exitX: CGFloat }

    /// Cheapest route (by estimated time) from `start` at `x` to any visible top of `windowID`.
    /// `downOnly`: no climbing and no upward jumps (a sick cat working her way to the floor).
    public func plan(from start: Surface, x: CGFloat, toWindow windowID: Int, speedK: CGFloat = 1,
                     downOnly: Bool = false) -> [Move]? {
        if start.windowID == windowID { return [] }
        let nodes = [start] + surfaces
        var dist = [Double](repeating: .infinity, count: nodes.count)
        var entryX = [CGFloat](repeating: 0, count: nodes.count)
        var prev = [(Int, [Move])?](repeating: nil, count: nodes.count)
        var done = [Bool](repeating: false, count: nodes.count)
        dist[0] = 0; entryX[0] = x
        while true {
            var u = -1
            var best = Double.infinity
            for i in nodes.indices where !done[i] && dist[i] < best { best = dist[i]; u = i }
            if u < 0 { return nil }
            done[u] = true
            if u != 0 && nodes[u].windowID == windowID {
                var moves: [Move] = []
                var v = u
                while let (p, m) = prev[v] { moves = m + moves; v = p }
                return moves
            }
            for e in edges(from: nodes[u], x: entryX[u], nodes: nodes, speedK: speedK, downOnly: downOnly)
            where !done[e.to] {
                let c = dist[u] + e.cost
                if c < dist[e.to] { dist[e.to] = c; entryX[e.to] = e.exitX; prev[e.to] = (u, e.moves) }
            }
        }
    }

    func zIndex(_ id: Int) -> Int { id == 0 ? Int.max : (z[SurfaceMap.window(of: id)] ?? Int.max - 1) }

    /// Is window `id`'s vertical edge at x visible (not covered by any window in front) from y0 to y1?
    public func edgeVisible(_ id: Int, x: CGFloat, from y0: CGFloat, to y1: CGFloat) -> Bool {
        let mine = zIndex(id)
        for (other, r) in rects where other != id && zIndex(other) < mine {
            if r.minX - 2 < x && x < r.maxX + 2 && r.minY < y1 - 4 && r.maxY > y0 + 4 { return false }
        }
        return true
    }

    func edges(from s: Surface, x: CGFloat, nodes: [Surface], speedK: CGFloat, downOnly: Bool = false) -> [Edge] {
        var out: [Edge] = []
        let run = Double(t.runSpeed * speedK), climb = Double(t.climbSpeed * speedK)
        func walkCost(_ to: CGFloat) -> Double { Double(abs(to - x)) / run }

        for (j, tg) in nodes.enumerated() where j != 0 && tg != s {
            let dy = tg.y - s.y
            // jumps
            if dy <= (downOnly ? 8 : t.maxJumpUp) {
                var cands: [(take: CGFloat, land: CGFloat, corner: CGFloat?)] = []
                if tg.x0 >= s.x1 - 1 {                                    // target to the right
                    cands.append((s.x1 - 10, tg.x0 + min(22, tg.width / 2), tg.x0))
                } else if tg.x1 <= s.x0 + 1 {                             // to the left
                    cands.append((s.x0 + 10, tg.x1 - min(22, tg.width / 2), tg.x1))
                } else if dy > 8 {                                        // above, overlapping: straight up
                    let lo = max(s.x0, tg.x0) + 12, hi = min(s.x1, tg.x1) - 12
                    if hi >= lo { let p = min(max(x, lo), hi); cands.append((p, p, nil)) }
                } else if dy < -8 {                                       // below
                    if zIndex(tg.windowID) < zIndex(s.windowID) {
                        // its top is in front of ours: hop straight down onto it
                        let lo = max(s.x0, tg.x0) + 14, hi = min(s.x1, tg.x1) - 14
                        if hi >= lo { let p = min(max(x, lo), hi); cands.append((p, p, nil)) }
                    }
                    // otherwise (or as well) hop off one of our ends
                    if tg.contains(s.x0 - 28, margin: 6) { cands.append((s.x0 + 8, s.x0 - 28, nil)) }
                    if tg.contains(s.x1 + 28, margin: 6) { cands.append((s.x1 - 8, s.x1 + 28, nil)) }
                } else {                                                  // level and touching
                    let p = min(max(x, tg.x0 + 12), tg.x1 - 12)
                    cands.append((p, p, nil))
                }
                for c in cands {
                    guard s.contains(c.take, margin: -1) else { continue }
                    let d = abs(c.land - c.take)
                    let reach = t.maxJumpDist + (dy < 0 ? min(-dy, 500) * 0.6 : 0)
                    guard d <= reach else { continue }
                    var moves: [Move] = []
                    if abs(c.take - x) > 1 { moves.append(.walk(x: c.take)) }
                    moves.append(.jump(to: CGPoint(x: c.land, y: tg.y), cornerX: c.corner, windowID: tg.windowID))
                    out.append(Edge(to: j, cost: walkCost(c.take) + 0.45 + Double(d) / 1100, moves: moves, exitX: c.land))
                }
            }
            // climbs up a window's side
            if !downOnly, !tg.isFloor, !SurfaceMap.isLedge(tg.windowID), dy > 30, let r = rects[tg.windowID] {
                for left in [true, false] {
                    let cornerOK = left ? tg.x0 <= r.minX + 4 : tg.x1 >= r.maxX - 4
                    guard cornerOK else { continue }
                    let wallX = left ? r.minX : r.maxX
                    var standX = left ? wallX - t.standoff : wallX + t.standoff
                    var catOnLeft = left
                    if standX < screen.minX + 30 || standX > screen.maxX - 30 {   // climb the inside instead
                        standX = left ? wallX + t.standoff + 30 : wallX - t.standoff - 30
                        catOnLeft = !left
                    }
                    // she only climbs a frame edge she can see: it starts at the window's bottom (a
                    // leap of up to wallReachBelow gets her onto it) and must be uncovered to the top
                    guard s.contains(standX, margin: 2), s.y >= r.minY - t.wallReachBelow else { continue }
                    let bottom = max(s.y, r.minY)
                    guard edgeVisible(tg.windowID, x: wallX, from: bottom, to: tg.y) else { continue }
                    var moves: [Move] = []
                    if abs(standX - x) > 1 { moves.append(.walk(x: standX)) }
                    moves.append(.climb(wallX: wallX, catOnLeft: catOnLeft, windowID: tg.windowID,
                                        bottomY: bottom, topY: tg.y))
                    let exit = wallX + (left ? t.topInset : -t.topInset)   // always hop onto the top
                    out.append(Edge(to: j, cost: walkCost(standX) + 0.6 + Double(tg.y - bottom) / climb,
                                    moves: moves, exitX: exit))
                }
            }
        }
        return out
    }
}
