import AppKit
import QuartzCore

/// Paw prints across the floor in wet weather: little marks that fade over twenty seconds.
final class PrintsPanel {
    private let panel: OverlayPanel
    private let ink: NSColor
    private var left = false
    private var shownFor: CGRect = .zero

    init(ink: NSColor) {
        self.ink = ink
        panel = OverlayPanel(size: CGSize(width: 10, height: 10))
        let v = NSView(frame: .zero); v.wantsLayer = true
        panel.contentView = v
    }

    func step(at p: CGPoint, screen: CGRect, snow: Bool) {
        if shownFor != screen {
            shownFor = screen
            panel.setFrame(CGRect(x: screen.minX, y: screen.minY - 2, width: screen.width, height: 14), display: false)
            panel.contentView?.frame = CGRect(origin: .zero, size: CGSize(width: screen.width, height: 14))
        }
        if !panel.isVisible { panel.orderFrontRegardless() }
        guard let host = panel.contentView?.layer else { return }
        left.toggle()
        let print = CALayer()
        print.frame = CGRect(x: p.x - screen.minX - 4 + (left ? -5 : 5), y: left ? 3 : 6, width: 8, height: 6)
        print.cornerRadius = 3
        print.backgroundColor = (snow ? NSColor.white.withAlphaComponent(0.9) : ink.withAlphaComponent(0.28)).cgColor
        if snow { print.borderColor = ink.withAlphaComponent(0.25).cgColor; print.borderWidth = 0.8 }
        host.addSublayer(print)
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1; fade.toValue = 0; fade.duration = 20
        fade.isRemovedOnCompletion = false; fade.fillMode = .forwards
        CATransaction.begin(); CATransaction.setCompletionBlock { print.removeFromSuperlayer() }
        print.add(fade, forKey: "fade"); CATransaction.commit()
    }

    func tick() {}
}

/// "Where's kici?" (⌃⌥W): a ring that pings out from where she is.
final class PingRing {
    private let panel: OverlayPanel
    private let ring = CAShapeLayer()
    init(ink: NSColor) {
        panel = OverlayPanel(size: CGSize(width: 240, height: 240))
        panel.isChrome = true
        let v = NSView(frame: CGRect(x: 0, y: 0, width: 240, height: 240)); v.wantsLayer = true
        panel.contentView = v
        ring.path = CGPath(ellipseIn: CGRect(x: -20, y: -20, width: 40, height: 40), transform: nil)
        ring.position = CGPoint(x: 120, y: 120)
        ring.fillColor = nil
        ring.strokeColor = NSColor(red: 0.81, green: 0.55, blue: 0.93, alpha: 1).cgColor
        ring.lineWidth = 4
        v.layer?.addSublayer(ring)
    }
    func ping(at p: CGPoint) {
        panel.setFrameOrigin(CGPoint(x: p.x - 120, y: p.y - 120))
        panel.orderFrontRegardless()
        let grow = CABasicAnimation(keyPath: "transform.scale"); grow.fromValue = 0.4; grow.toValue = 5
        let fade = CABasicAnimation(keyPath: "opacity"); fade.fromValue = 1; fade.toValue = 0
        let g = CAAnimationGroup(); g.animations = [grow, fade]; g.duration = 0.9; g.repeatCount = 2
        g.isRemovedOnCompletion = false; g.fillMode = .forwards
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in self?.panel.orderOut(nil) }
        ring.add(g, forKey: "ping")
        CATransaction.commit()
    }
}
