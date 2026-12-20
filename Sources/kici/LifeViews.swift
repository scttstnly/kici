import AppKit
import QuartzCore

/// Feather wand: a string hanging from the cursor with a feather on the end that swings (a damped
/// pendulum), drawn in a click-through panel. `tip` is the feather, for the brain.
final class FeatherToy {
    private let panel: OverlayPanel
    private let line = CAShapeLayer()
    private let feather = CALayer()
    private let size = CGSize(width: 220, height: 220)
    private var angle: CGFloat = 0          // radians from straight down
    private var spin: CGFloat = 0
    private var lastCursor: CGPoint?
    private let length: CGFloat = 80
    private(set) var tip = CGPoint.zero
    /// While she's caught it, the feather stays at this point (the string stretches).
    var heldAt: CGPoint?

    init(ink: NSColor) {
        panel = OverlayPanel(size: size)
        panel.ignoresMouseEvents = true
        panel.level = .statusBar
        let view = NSView(frame: CGRect(origin: .zero, size: size))
        view.wantsLayer = true
        let root = CALayer()
        view.layer = root
        line.strokeColor = ink.withAlphaComponent(0.85).cgColor
        line.fillColor = nil
        line.lineWidth = 1.5
        line.actions = ["path": NSNull()]
        root.addSublayer(line)
        feather.bounds = CGRect(x: 0, y: 0, width: 28, height: 40)
        feather.contents = FeatherToy.featherImage(ink: ink)
        feather.contentsScale = 2
        feather.anchorPoint = CGPoint(x: 0.5, y: 1)          // hangs from the top of the quill
        feather.actions = ["position": NSNull(), "transform": NSNull()]
        root.addSublayer(feather)
        panel.contentView = view
    }

    func show() { panel.orderFrontRegardless(); lastCursor = nil; angle = 0; spin = 0 }
    func hide() { panel.orderOut(nil) }

    /// Swing under the cursor. Moving the hand sideways kicks the pendulum.
    func update(cursor c: CGPoint, dt: Double) {
        let dt = CGFloat(min(dt, 0.05))
        if let l = lastCursor, dt > 0 {
            let ax = (c.x - l.x) / dt
            spin -= ax * 0.0009
        }
        lastCursor = c
        spin += -9.0 * sin(angle) * dt * 6
        spin *= pow(0.25, dt)
        angle = max(-1.3, min(1.3, angle + spin * dt))
        var t = CGPoint(x: c.x + sin(angle) * length, y: c.y - cos(angle) * length)
        if let h = heldAt { t = h }
        tip = t
        let origin = CGPoint(x: (c.x - size.width / 2).rounded(), y: (c.y - size.height + 20).rounded())
        panel.setFrameOrigin(origin)
        let a = CGPoint(x: c.x - origin.x, y: c.y - origin.y), b = CGPoint(x: t.x - origin.x, y: t.y - origin.y + 2)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        let p = CGMutablePath()
        p.move(to: a)
        p.addQuadCurve(to: b, control: CGPoint(x: (a.x + b.x) / 2 - spin * 4, y: (a.y + b.y) / 2))
        line.path = p
        feather.position = b
        feather.transform = CATransform3DMakeRotation(heldAt == nil ? angle * 0.6 : 0.9, 0, 0, 1)
        CATransaction.commit()
    }

    static func featherImage(ink: NSColor) -> CGImage? {
        CursorToy.drawImage(CGSize(width: 28, height: 40)) { ctx, r in
            ctx.setLineWidth(1.6); ctx.setStrokeColor(ink.cgColor); ctx.setLineJoin(.round)
            // vane: a soft pink leaf shape with a lilac tip
            let vane = CGMutablePath()
            vane.move(to: CGPoint(x: 14, y: 36))
            vane.addCurve(to: CGPoint(x: 14, y: 3), control1: CGPoint(x: 27, y: 28), control2: CGPoint(x: 23, y: 8))
            vane.addCurve(to: CGPoint(x: 14, y: 36), control1: CGPoint(x: 5, y: 8), control2: CGPoint(x: 1, y: 28))
            ctx.setFillColor(NSColor(srgbRed: 1.0, green: 0.72, blue: 0.66, alpha: 1).cgColor)
            ctx.addPath(vane); ctx.fillPath()
            ctx.setFillColor(NSColor(srgbRed: 0.81, green: 0.78, blue: 0.93, alpha: 1).cgColor)
            ctx.fillEllipse(in: CGRect(x: 9, y: 2, width: 10, height: 12))
            ctx.addPath(vane); ctx.strokePath()
            // quill
            ctx.move(to: CGPoint(x: 14, y: 40)); ctx.addLine(to: CGPoint(x: 14, y: 6)); ctx.strokePath()
            for i in 0..<4 {
                let y = CGFloat(12 + i * 6)
                ctx.move(to: CGPoint(x: 14, y: y)); ctx.addLine(to: CGPoint(x: 8 + CGFloat(i), y: y - 4))
                ctx.move(to: CGPoint(x: 14, y: y)); ctx.addLine(to: CGPoint(x: 20 - CGFloat(i), y: y - 4))
            }
            ctx.setLineWidth(1); ctx.strokePath()
        }
    }
}

/// The patch of sunlight on the floor: a soft warm glow that moves with the time of day.
final class SunbeamPanel {
    private let panel: OverlayPanel
    let width: CGFloat = 300
    private let height: CGFloat = 46

    init() {
        panel = OverlayPanel(size: CGSize(width: width, height: height))
        panel.ignoresMouseEvents = true
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue - 1)
        let view = NSView(frame: CGRect(x: 0, y: 0, width: width, height: height))
        view.wantsLayer = true
        let g = CAGradientLayer()
        g.type = .radial
        g.frame = view.bounds
        g.colors = [NSColor(srgbRed: 1.0, green: 0.88, blue: 0.54, alpha: 0.42).cgColor,
                    NSColor(srgbRed: 1.0, green: 0.88, blue: 0.54, alpha: 0.0).cgColor]
        g.startPoint = CGPoint(x: 0.5, y: 0.25)
        g.endPoint = CGPoint(x: 1.0, y: 1.0)
        view.layer = g
        panel.contentView = view
    }

    /// Where the sun is for a given hour (nil outside 7:00-19:00): morning on the right, evening on the left.
    func beam(hour: Double, screen: CGRect) -> ClosedRange<CGFloat>? {
        guard hour >= 7, hour < 19 else { return nil }
        let k = CGFloat((hour - 7) / 12)
        let mid = screen.maxX - 160 - (screen.width - 320) * k
        return (mid - width * 0.35)...(mid + width * 0.35)
    }

    func show(_ beam: ClosedRange<CGFloat>?, floor: CGFloat) {
        guard let b = beam else { panel.orderOut(nil); return }
        panel.setFrameOrigin(CGPoint(x: ((b.lowerBound + b.upperBound) / 2 - width / 2).rounded(), y: floor - height * 0.28))
        if !panel.isVisible { panel.orderBack(nil); panel.orderFrontRegardless() }
    }

    var window: NSWindow { panel }
}

/// A thought bubble over her head with a small picture in it (dreams, wishes).
final class BubblePanel {
    private let panel: OverlayPanel
    private let bubble = CALayer()
    private let icon = CALayer()
    private let size = CGSize(width: 96, height: 86)

    init(ink: NSColor) {
        panel = OverlayPanel(size: size)
        panel.ignoresMouseEvents = true
        let view = NSView(frame: CGRect(origin: .zero, size: size))
        view.wantsLayer = true
        let root = CALayer()
        view.layer = root
        bubble.frame = root.bounds.insetBy(dx: 0, dy: 0)
        bubble.contents = BubblePanel.bubbleImage(size, ink: ink)
        bubble.contentsScale = 2
        root.addSublayer(bubble)
        icon.frame = CGRect(x: 26, y: 30, width: 50, height: 46)
        icon.contentsGravity = .resizeAspect
        icon.contentsScale = 2
        root.addSublayer(icon)
        panel.contentView = view
    }

    /// Show `image` (with an optional sub-rect of a strip) above `head` for a few seconds.
    func show(_ image: CGImage, rect: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1), above head: CGPoint,
              flipped: Bool) {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        icon.contents = image
        icon.contentsRect = rect
        icon.transform = CATransform3DMakeScale(flipped ? -1 : 1, 1, 1)
        CATransaction.commit()
        panel.setFrameOrigin(CGPoint(x: (head.x - 18).rounded(), y: (head.y + 4).rounded()))
        guard let l = panel.contentView?.layer else { return }
        l.removeAllAnimations()
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0, 1, 1, 0]; fade.keyTimes = [0, 0.12, 0.8, 1]; fade.duration = 2.8
        let rise = CABasicAnimation(keyPath: "transform.translation.y")
        rise.fromValue = -6; rise.toValue = 6; rise.duration = 2.8
        l.opacity = 0
        l.add(fade, forKey: "fade"); l.add(rise, forKey: "rise")
        panel.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.85) { [weak self] in self?.panel.orderOut(nil) }
    }

    private static func bubbleImage(_ size: CGSize, ink: NSColor) -> CGImage? {
        CursorToy.drawImage(size) { ctx, r in
            ctx.setLineWidth(2); ctx.setStrokeColor(ink.cgColor)
            ctx.setFillColor(NSColor.white.withAlphaComponent(0.96).cgColor)
            let main = CGRect(x: 16, y: 22, width: 76, height: 60)
            let p = CGPath(roundedRect: main, cornerWidth: 28, cornerHeight: 28, transform: nil)
            ctx.addPath(p); ctx.fillPath(); ctx.addPath(p); ctx.strokePath()
            for (c, rad) in [(CGPoint(x: 16, y: 14), 6.0), (CGPoint(x: 8, y: 5), 3.5)] {
                let e = CGRect(x: c.x - rad, y: c.y - rad, width: rad * 2, height: rad * 2)
                ctx.fillEllipse(in: e); ctx.strokeEllipse(in: e)
            }
        }
    }
}
