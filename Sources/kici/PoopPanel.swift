import AppKit
import QuartzCore

/// A small clickable prop in its own panel: the poop (click to scoop) or a gift toy (click to accept).
final class PoopPanel {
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
        panel.ignoresMouseEvents = false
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
    }

    var isShown: Bool { panel.isVisible }
    private let image = CALayer()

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
