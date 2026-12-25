import AppKit
import QuartzCore
import KiciCore

/// Rev 19: the things in her home that live on the floor (bought in the shop, put out from the Brain
/// view): the fountain, puzzle feeder, fish tank, plant, cat grass, bed, bin, step stool, cat tree,
/// blanket, wind-up mouse, and the birthday cake. Drag any of them to move it; where they are is saved.
final class HomeProps {
    static let floorItems = ["fountain", "feeder", "tank", "plant", "grass", "bed", "trash", "stool", "cattree", "blanket", "windup"]
    private let library: SpriteLibrary
    private let settings: UserDefaults
    private(set) var placed: [String: CGFloat]
    private var panels: [String: PoopPanel] = [:]
    private var screen: CGRect = .zero
    var onClick: ((String) -> Void)?
    /// Rev 20: you let go of it (where, how fast): the app decides where it lands, or if it's tossed away.
    var onDropped: ((String, CGVector) -> Void)?
    /// Where a thing's ground point is now (it may be up on a window): the app knows.
    var groundFor: ((String, CGFloat) -> CGPoint)?
    var trashDown = false { didSet { refresh() } }
    var plantStage = 1 { didSet { if oldValue != plantStage { refresh() } } }
    private var fish: [(layer: CALayer, x: CGFloat, z: CGFloat, v: CGFloat)] = []
    private let bump = CAShapeLayer()

    init(library: SpriteLibrary, settings: UserDefaults) {
        self.library = library
        self.settings = settings
        placed = (settings.dictionary(forKey: "homeProps") as? [String: Double])?.mapValues { CGFloat($0) } ?? [:]
    }

    func isOut(_ id: String) -> Bool { placed[id] != nil }

    /// The picture for a thing, given its state (the plant grows; the bin gets tipped over).
    private func art(_ id: String) -> String {
        switch id {
        case "plant": return "plant\(min(3, max(1, plantStage)))"
        case "trash": return trashDown ? "trashdown" : "trash"
        default: return id
        }
    }

    private func panel(_ id: String) -> PoopPanel? {
        let key = art(id)
        if let p = panels[key] { return p }
        guard let p = PoopPanel(library: library, prop: key) else { return nil }
        p.staysOnClick = true
        p.onClear = { [weak self] in self?.onClick?(id) }
        p.onDrag = { [weak p] pt in p?.move(to: pt) }                      // follows your pointer
        p.onThrow = { [weak self] v in self?.onDropped?(id, v) }
        if id == "tank" { setUpFish(in: p) }
        if id == "blanket" { setUpBump(in: p) }
        panels[key] = p
        return p
    }

    func toggle(_ id: String, screen: CGRect, near x: CGFloat) {
        self.screen = screen
        if placed[id] != nil { placed[id] = nil } else { placed[id] = min(max(x, screen.minX + 70), screen.maxX - 70) }
        save(); refresh()
    }
    func put(_ id: String, at x: CGFloat?) { if let x { placed[id] = x } else { placed[id] = nil }; save(); refresh() }

    func move(_ id: String, to x: CGFloat) {
        placed[id] = min(max(x, screen.minX + 30), screen.maxX - 30)
        save()
        refresh()
    }
    /// A thing's panel, if it's out (to fly it off when it's tossed away).
    func shownPanel(_ id: String) -> PoopPanel? { placed[id] != nil ? panel(id) : nil }
    private func save() { settings.set(placed.mapValues { Double($0) }, forKey: "homeProps") }

    func layout(screen: CGRect) { self.screen = screen; refresh() }

    /// Show what's out, hide what isn't (and old pictures of things that have changed).
    func refresh() {
        var showing = Set<String>()
        for (id, x) in placed {
            guard let p = panel(id) else { continue }
            showing.insert(art(id))
            let g = groundFor?(id, x) ?? CGPoint(x: x, y: screen.minY)
            if !p.isShown { p.show(at: g) } else if !PoopPanel.dragging && !p.isFalling { p.move(to: g) }
        }
        for (key, p) in panels where !showing.contains(key) && p.isShown { p.hide() }
    }

    /// The cat tree's platforms and the stool's steps, as little windows she can stand on (and climb).
    func furniture() -> [TrackedWindow] {
        var out: [TrackedWindow] = []
        let floor = screen.minY
        if let x = placed["stool"] {
            out.append(TrackedWindow(id: SurfaceMap.furnitureBase + 1, frame: CGRect(x: x - 27, y: floor, width: 26, height: 20.5)))
            out.append(TrackedWindow(id: SurfaceMap.furnitureBase + 2, frame: CGRect(x: x + 1, y: floor, width: 26, height: 40.5)))
        }
        if let x = placed["cattree"] {
            out.append(TrackedWindow(id: SurfaceMap.furnitureBase + 11, frame: CGRect(x: x - 60, y: floor, width: 60, height: 70)))
            out.append(TrackedWindow(id: SurfaceMap.furnitureBase + 12, frame: CGRect(x: x - 5, y: floor, width: 60, height: 135)))
            out.append(TrackedWindow(id: SurfaceMap.furnitureBase + 13, frame: CGRect(x: x - 55, y: floor, width: 60, height: 205)))
        }
        return out
    }

    // MARK: the fish tank: three fish, swimming

    private func setUpFish(in p: PoopPanel) {
        guard let host = p.snapshotLayer, let (img, _) = library.prop("fishsprite") else { return }
        for i in 0..<3 {
            let l = CALayer()
            l.contents = img; l.contentsScale = 2
            l.bounds = CGRect(x: 0, y: 0, width: 14, height: 8)
            l.actions = ["position": NSNull(), "transform": NSNull()]
            host.addSublayer(l)
            fish.append((l, CGFloat(i * 24 - 24), CGFloat(32 + i * 10), CGFloat(i % 2 == 0 ? 14 : -11)))
        }
    }

    /// Once a frame: the fish swim.
    func tick(dt: Double) {
        guard let p = panels["tank"], p.isShown else { return }
        let a = p.anchorPoint
        for i in fish.indices {
            fish[i].x += fish[i].v * CGFloat(dt)
            if abs(fish[i].x) > 34 { fish[i].v = -fish[i].v; fish[i].x = max(-34, min(34, fish[i].x)) }
            if Double.random(in: 0...1) < 0.01 { fish[i].z = max(27, min(60, fish[i].z + CGFloat.random(in: -6...6))) }
            CATransaction.begin(); CATransaction.setDisableActions(true)
            fish[i].layer.position = CGPoint(x: a.x + fish[i].x, y: a.y + fish[i].z)
            fish[i].layer.transform = CATransform3DMakeScale(fish[i].v > 0 ? 1 : -1, 1, 1)
            CATransaction.commit()
        }
    }

    // MARK: the blanket: a bump where your pointer is under it

    private func setUpBump(in p: PoopPanel) {
        bump.fillColor = NSColor(red: 0.81, green: 0.78, blue: 0.93, alpha: 1).cgColor
        bump.strokeColor = library.palette.line.cgColor
        bump.lineWidth = 1.5
        bump.actions = ["path": NSNull(), "position": NSNull()]
        p.snapshotLayer?.addSublayer(bump)
    }
    /// Where the bump is (screen x), from the pointer, or nil.
    func blanketBump(mouse m: CGPoint) -> CGFloat? {
        guard let x = placed["blanket"], let p = panels["blanket"], p.isShown else { bump.path = nil; return nil }
        let inside = abs(m.x - x) < 68 && m.y >= screen.minY - 4 && m.y <= screen.minY + 26
        guard inside else { bump.path = nil; return nil }
        let a = p.anchorPoint
        let cx = a.x + (m.x - x)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: cx - 14, y: a.y + 10))
        path.addQuadCurve(to: CGPoint(x: cx + 14, y: a.y + 10), control: CGPoint(x: cx, y: a.y + 34))
        CATransaction.begin(); CATransaction.setDisableActions(true); bump.path = path; CATransaction.commit()
        return m.x
    }
}

/// A screen-wide, click-through layer for things that float about anywhere: bubbles, and the yarn's
/// strand.
final class FloatField {
    private let panel: OverlayPanel
    private let library: SpriteLibrary
    private(set) var bubbles: [(layer: CALayer, p: CGPoint, v: CGVector, until: Date)] = []
    private let strand = CAShapeLayer()
    private var strandPoints: [CGPoint] = []
    private var origin = CGPoint.zero

    init(library: SpriteLibrary) {
        self.library = library
        panel = OverlayPanel(size: CGSize(width: 10, height: 10))
        let v = NSView(frame: .zero); v.wantsLayer = true
        panel.contentView = v
        strand.strokeColor = NSColor(red: 1.0, green: 0.72, blue: 0.65, alpha: 1).cgColor
        strand.fillColor = nil; strand.lineWidth = 2; strand.lineCap = .round; strand.lineJoin = .round
        strand.actions = ["path": NSNull()]
        v.layer?.addSublayer(strand)
    }

    private func fit() {
        guard let s = NSScreen.main?.frame, panel.frame != s else { return }
        panel.setFrame(s, display: false)
        panel.contentView?.frame = CGRect(origin: .zero, size: s.size)
        origin = s.origin
        strand.frame = CGRect(origin: .zero, size: s.size)
    }
    private func show() { fit(); if !panel.isVisible { panel.orderFrontRegardless() } }

    /// A puff of bubbles from `p`.
    func blow(at p: CGPoint) {
        show()
        guard let host = panel.contentView?.layer, let (img, _) = library.prop("bubble") else { return }
        for _ in 0..<5 {
            let l = CALayer()
            l.contents = img; l.contentsScale = 2
            let r = CGFloat.random(in: 14...24)
            l.bounds = CGRect(x: 0, y: 0, width: r, height: r)
            l.actions = ["position": NSNull()]
            host.addSublayer(l)
            bubbles.append((l, p, CGVector(dx: CGFloat.random(in: -60...60), dy: CGFloat.random(in: -10...50)), Date().addingTimeInterval(Double.random(in: 5...8))))
        }
    }
    /// Pop the bubble nearest `p` (if one's close).
    @discardableResult
    func pop(near p: CGPoint) -> CGPoint? {
        guard let i = bubbles.indices.min(by: { hypot(bubbles[$0].p.x - p.x, bubbles[$0].p.y - p.y) < hypot(bubbles[$1].p.x - p.x, bubbles[$1].p.y - p.y) }),
              hypot(bubbles[i].p.x - p.x, bubbles[i].p.y - p.y) < 60 else { return nil }
        let b = bubbles.remove(at: i)
        b.layer.removeFromSuperlayer()
        return b.p
    }
    var points: [CGPoint] { bubbles.map(\.p) }

    /// The yarn's strand: where the yarn has rolled since you last wound it.
    func yarn(at p: CGPoint?) {
        guard let p else { if !strandPoints.isEmpty { strandPoints = []; strand.path = nil }; return }
        show()
        if let l = strandPoints.last, hypot(l.x - p.x, l.y - p.y) < 4 { return }
        strandPoints.append(p)
        // a strand of fixed length trails behind it (the oldest end drops away)
        var length: CGFloat = 0
        for i in stride(from: strandPoints.count - 1, to: 0, by: -1) {
            length += hypot(strandPoints[i].x - strandPoints[i - 1].x, strandPoints[i].y - strandPoints[i - 1].y)
            if length > 900 { strandPoints.removeFirst(i - 1); break }
        }
        let path = CGMutablePath()
        path.addLines(between: strandPoints.map { CGPoint(x: $0.x - origin.x, y: $0.y - origin.y + 2) })
        strand.path = path
    }
    /// All unravelled: the strand fades away.
    func fadeStrand() {
        let a = CABasicAnimation(keyPath: "opacity")
        a.fromValue = 1; a.toValue = 0; a.duration = 1.4
        a.isRemovedOnCompletion = false; a.fillMode = .forwards
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            self?.strand.path = nil; self?.strandPoints = []; self?.strand.removeAnimation(forKey: "fade")
        }
        strand.add(a, forKey: "fade")
        CATransaction.commit()
    }

    /// Wind it back up.
    func rewind() {
        let a = CABasicAnimation(keyPath: "strokeEnd")
        a.fromValue = 1; a.toValue = 0; a.duration = 0.6
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in self?.strand.path = nil; self?.strandPoints = [] }
        strand.add(a, forKey: "rewind")
        CATransaction.commit()
    }

    /// Once a frame: bubbles drift down, wobbling, and pop when their time's up.
    func tick(dt: Double, floor: CGFloat) {
        let now = Date()
        for i in bubbles.indices.reversed() {
            var b = bubbles[i]
            b.v.dy -= 30 * CGFloat(dt)
            b.v.dx += CGFloat.random(in: -20...20) * CGFloat(dt)
            b.p.x += b.v.dx * CGFloat(dt); b.p.y += b.v.dy * CGFloat(dt)
            if b.p.y < floor + 8 || now >= b.until { b.layer.removeFromSuperlayer(); bubbles.remove(at: i); continue }
            CATransaction.begin(); CATransaction.setDisableActions(true)
            b.layer.position = CGPoint(x: b.p.x - origin.x, y: b.p.y - origin.y)
            CATransaction.commit()
            bubbles[i] = b
        }
    }
}
