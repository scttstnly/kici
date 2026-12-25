import AppKit
import QuartzCore

/// A small clickable prop in its own panel: the poop (click to scoop) or a gift toy (click to accept).
final class PoopPanel {
    /// Rev 20: toys and props let clicks through to what's underneath, unless this is on (holding ⌥,
    /// or "Toys take clicks"). Every prop panel follows it.
    private static let all = NSHashTable<PoopPanel>.weakObjects()
    static var interactive = false {
        didSet { guard oldValue != interactive else { return }; for p in all.allObjects { p.panel.ignoresMouseEvents = !interactive } }
    }
    /// A prop is being dragged (keep taking clicks until it's let go).
    static var dragging = false
    private(set) var isFading = false
    private(set) var isFalling = false

    private let panel: OverlayPanel
    private let view: ClickView
    var onClear: (() -> Void)?
    /// Set these to make it draggable (the toy): a drag moves it, letting go throws it (pt/s).
    var onDrag: ((CGPoint) -> Void)?
    var onThrow: ((CGVector) -> Void)?
    /// Keep it around after a click (the box): no fade-out.
    var staysOnClick = false

    private let library: SpriteLibrary
    private let propName: String

    /// Re-make the picture (the appearance settings changed).
    func reloadImage() { if let (img, _) = library.prop(propName) { image.contents = img } }

    init?(library: SpriteLibrary, prop: String = "poop") {
        guard let (img, meta) = library.prop(prop) else { return nil }
        self.library = library
        self.propName = prop
        let size = CGFloat(Double(img.width) / library.manifest.scale)
        panel = OverlayPanel(size: CGSize(width: size, height: size))
        panel.ignoresMouseEvents = !PoopPanel.interactive
        view = ClickView(frame: CGRect(x: 0, y: 0, width: size, height: size))
        view.wantsLayer = true
        image.frame = view.bounds
        image.contents = img
        image.contentsScale = library.manifest.scale
        image.contentsGravity = .resize
        image.actions = ["transform": NSNull()]
        view.layer?.addSublayer(image)
        view.anchor = CGPoint(x: meta.anchor[0] * size, y: meta.anchor[1] * size)
        panel.contentView = view
        view.onClick = { [weak self] in
            guard let self else { return }
            if self.staysOnClick { self.onClear?() } else { self.clear() }
        }
        view.onDrag = { [weak self] p in self?.onDrag?(p) }
        view.onThrow = { [weak self] v in self?.onThrow?(v) }
        view.draggable = { [weak self] in self?.onDrag != nil }
        PoopPanel.all.add(self)
    }

    var isShown: Bool { panel.isVisible }
    var snapshotLayer: CALayer? { view.layer }
    /// The prop's ground point, in its own panel's points.
    var anchorPoint: CGPoint { view.anchor }
    /// Grow or shrink the picture (the melting ice cube).
    func setScale(_ s: CGFloat) { image.transform = CATransform3DMakeScale(s, s, 1) }
    private let image = CALayer()

    // the mirror: her reflection, clipped to the glass
    private var glass: CALayer?
    private let reflection = CALayer()
    /// `rect` in the prop's own points (from its bottom-left).
    func enableReflection(glass rect: CGRect) {
        let g = CALayer()
        g.frame = rect
        g.masksToBounds = true
        reflection.contentsGravity = .resize
        reflection.contentsScale = 2
        reflection.actions = ["contents": NSNull(), "contentsRect": NSNull(), "position": NSNull(),
                              "transform": NSNull(), "bounds": NSNull(), "opacity": NSNull(), "anchorPoint": NSNull()]
        g.addSublayer(reflection)
        view.layer?.addSublayer(g)
        glass = g
    }
    /// Her current frame, seen in the glass: `dx` across from the glass's centre, `size` tall, facing the
    /// other way from her (it's a reflection). Nil contents hides it.
    func setReflection(contents: Any?, rect: CGRect, anchor: CGPoint, size: CGFloat, dx: CGFloat, facingRight: Bool) {
        guard let g = glass else { return }
        reflection.isHidden = contents == nil
        guard let contents else { return }
        reflection.contents = contents
        reflection.contentsRect = rect
        reflection.bounds = CGRect(x: 0, y: 0, width: size, height: size)
        reflection.anchorPoint = anchor
        reflection.position = CGPoint(x: g.bounds.midX + dx, y: 3)
        reflection.transform = CATransform3DMakeScale(facingRight ? -1 : 1, 1, 1)
        reflection.opacity = 0.8
    }

    /// Spin the picture about its centre (the rolling ball).
    func setRotation(_ radians: CGFloat) {
        image.transform = CATransform3DMakeRotation(radians, 0, 0, 1)
    }

    /// `ground` is the point on the floor where the poop's base should sit.
    func show(at ground: CGPoint) {
        panel.setFrameOrigin(CGPoint(x: ground.x - view.anchor.x, y: ground.y - view.anchor.y))
        view.layer?.removeAllAnimations()
        view.layer?.opacity = 1
        panel.orderFrontRegardless()
        let pop = CAKeyframeAnimation(keyPath: "transform.scale")
        pop.values = [0.3, 1.15, 1.0]
        pop.duration = 0.25
        view.layer?.add(pop, forKey: "pop")
    }

    func hide() { panel.orderOut(nil) }

    /// Fade away (the yarn, all unravelled).
    func fadeOut(_ seconds: Double = 1.2) {
        guard panel.isVisible, !isFading else { return }
        isFading = true
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1; fade.toValue = 0; fade.duration = seconds
        fade.isRemovedOnCompletion = false; fade.fillMode = .forwards
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            self?.panel.orderOut(nil); self?.view.layer?.removeAnimation(forKey: "fadeout"); self?.view.layer?.opacity = 1; self?.isFading = false
        }
        view.layer?.add(fade, forKey: "fadeout")
        CATransaction.commit()
    }

    /// Let go in mid-air: it drops (under gravity) onto `ground`.
    func fall(to ground: CGPoint) {
        let end = CGPoint(x: (ground.x - view.anchor.x).rounded(), y: (ground.y - view.anchor.y).rounded())
        let h = max(0, panel.frame.origin.y - end.y)
        guard panel.isVisible, h > 4 || abs(panel.frame.origin.x - end.x) > 4 else { move(to: ground); return }
        isFalling = true
        NSAnimationContext.runAnimationGroup({ c in
            c.duration = min(0.7, max(0.12, sqrt(2 * Double(h) / 2600)))
            c.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().setFrameOrigin(end)
        }, completionHandler: { [weak self] in self?.isFalling = false })
    }

    /// Tossed off the screen: off it flies (then `done`).
    func flyOff(_ v: CGVector, done: @escaping () -> Void) {
        let dir: CGFloat = v.dx >= 0 ? 1 : -1
        let start = panel.frame.origin
        let end = CGPoint(x: start.x + dir * 700, y: start.y + max(-200, min(300, v.dy * 0.3)))
        NSAnimationContext.runAnimationGroup({ c in
            c.duration = 0.35
            c.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().setFrameOrigin(end)
        }, completionHandler: { [weak self] in self?.panel.orderOut(nil); done() })
    }

    /// Follow a moving base point without the pop-in animation.
    func move(to ground: CGPoint) {
        if !panel.isVisible { show(at: ground); return }
        panel.setFrameOrigin(CGPoint(x: (ground.x - view.anchor.x).rounded(), y: (ground.y - view.anchor.y).rounded()))
    }

    private func clear() {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1; fade.toValue = 0; fade.duration = 0.2
        fade.isRemovedOnCompletion = false; fade.fillMode = .forwards
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in self?.panel.orderOut(nil) }
        view.layer?.add(fade, forKey: "fade")
        CATransaction.commit()
        onClear?()
    }

    /// The panel's frame (screen coordinates), for keeping other panels in front of / behind it.
    var window: NSWindow { panel }

    private final class ClickView: NSView {
        var onClick: (() -> Void)?
        var onDrag: ((CGPoint) -> Void)?
        var onThrow: ((CGVector) -> Void)?
        var draggable: () -> Bool = { false }
        var anchor: CGPoint = .zero
        private var downAt: CGPoint?
        private var dragging = false
        private var samples: [(CGPoint, TimeInterval)] = []
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) {
            downAt = NSEvent.mouseLocation; dragging = false; samples = []
            PoopPanel.dragging = true
            if !draggable() { onClick?() }
        }
        override func mouseDragged(with event: NSEvent) {
            guard draggable(), let d = downAt else { return }
            let p = NSEvent.mouseLocation
            if !dragging && hypot(p.x - d.x, p.y - d.y) > 4 { dragging = true }
            guard dragging else { return }
            samples.append((p, event.timestamp)); if samples.count > 6 { samples.removeFirst() }
            onDrag?(p)
        }
        override func mouseUp(with event: NSEvent) {
            PoopPanel.dragging = false
            guard draggable() else { return }
            if dragging, let a = samples.first, let b = samples.last, b.1 > a.1 {
                onThrow?(CGVector(dx: (b.0.x - a.0.x) / (b.1 - a.1), dy: (b.0.y - a.0.y) / (b.1 - a.1)))
            } else if !dragging {
                onClick?()
            }
            dragging = false; downAt = nil
        }
    }
}
