import AppKit
import QuartzCore

/// The droppable mess: its own tiny panel on the floor near the pet. Click it to clear it.
final class PoopPanel {
    private let panel: OverlayPanel
    private let view: ClickView
    var onClear: (() -> Void)?

    init?(library: SpriteLibrary) {
        guard let (img, meta) = library.prop("poop") else { return nil }
        let size = CGFloat(Double(img.width) / library.manifest.scale)
        panel = OverlayPanel(size: CGSize(width: size, height: size))
        panel.ignoresMouseEvents = false
        view = ClickView(frame: CGRect(x: 0, y: 0, width: size, height: size))
        view.wantsLayer = true
        view.layer?.contents = img
        view.layer?.contentsScale = library.manifest.scale
        view.layer?.contentsGravity = .resize
        view.anchor = CGPoint(x: meta.anchor[0] * size, y: meta.anchor[1] * size)
        panel.contentView = view
        view.onClick = { [weak self] in self?.clear() }
    }

    var isShown: Bool { panel.isVisible }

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

    private final class ClickView: NSView {
        var onClick: (() -> Void)?
        var anchor: CGPoint = .zero
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { onClick?() }
    }
}
