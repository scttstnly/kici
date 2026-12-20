import AppKit
import QuartzCore

/// An analog countdown: a face with a red wedge for the time left (it shrinks round the dial as the
/// break runs down), minute ticks, a hand, and the time in small type.
enum AnalogTimer {
    static func image(size: CGFloat, remaining: TimeInterval, total: TimeInterval, ink: NSColor) -> CGImage? {
        CursorToy.drawImage(CGSize(width: size, height: size)) { ctx, r in
            let c = CGPoint(x: r.midX, y: r.midY)
            let rad = size / 2 - 3
            // face
            ctx.setFillColor(NSColor.white.cgColor)
            ctx.fillEllipse(in: CGRect(x: c.x - rad, y: c.y - rad, width: rad * 2, height: rad * 2))
            // time left: a wedge from 12 o'clock, clockwise
            let k = CGFloat(max(0, min(1, remaining / max(total, 1))))
            if k > 0 {
                ctx.setFillColor(NSColor(srgbRed: 1, green: 0.42, blue: 0.45, alpha: 0.9).cgColor)
                ctx.move(to: c)
                ctx.addArc(center: c, radius: rad * 0.86, startAngle: .pi / 2, endAngle: .pi / 2 - k * 2 * .pi, clockwise: true)
                ctx.closePath(); ctx.fillPath()
            }
            // ticks: 12 around the dial
            ctx.setStrokeColor(ink.cgColor)
            for i in 0..<12 {
                let a = CGFloat(i) / 12 * 2 * .pi
                let long = i % 3 == 0
                let r0 = rad * (long ? 0.78 : 0.84), r1 = rad * 0.94
                ctx.setLineWidth(long ? max(2, size / 60) : max(1, size / 110))
                ctx.move(to: CGPoint(x: c.x + sin(a) * r0, y: c.y + cos(a) * r0))
                ctx.addLine(to: CGPoint(x: c.x + sin(a) * r1, y: c.y + cos(a) * r1))
                ctx.strokePath()
            }
            // hand at the edge of the wedge
            let ha = k * 2 * .pi
            ctx.setLineWidth(max(2, size / 50)); ctx.setLineCap(.round)
            ctx.move(to: c)
            ctx.addLine(to: CGPoint(x: c.x + sin(ha) * rad * 0.8, y: c.y + cos(ha) * rad * 0.8))
            ctx.strokePath()
            // rim and knob
            ctx.setLineWidth(max(2.5, size / 36))
            ctx.strokeEllipse(in: CGRect(x: c.x - rad, y: c.y - rad, width: rad * 2, height: rad * 2))
            ctx.setFillColor(ink.cgColor)
            let kn = max(4, size / 18)
            ctx.fillEllipse(in: CGRect(x: c.x - kn / 2, y: c.y - kn / 2, width: kn, height: kn))
            // time left, small, under the knob
            let s = max(0, Int(remaining.rounded(.up)))
            let text = String(format: "%d:%02d", s / 60, s % 60) as NSString
            let font = NSFont.monospacedDigitSystemFont(ofSize: max(9, size / 9), weight: .semibold)
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: ink]
            let ts = text.size(withAttributes: attrs)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            text.draw(at: CGPoint(x: c.x - ts.width / 2, y: c.y - rad * 0.55), withAttributes: attrs)
            NSGraphicsContext.restoreGraphicsState()
        }
    }
}

/// Break time: kici's big head and paws pop up from the bottom of the screen, in front of everything,
/// 45% of the screen wide. Meowing (silently) until you click her; then she holds up the countdown.
final class BigKiciPanel {
    private let panel: OverlayPanel
    private let root = CALayer()
    private let sprite = CALayer()
    private let timer = CALayer()
    private let library: SpriteLibrary
    private let ink: NSColor
    private var sheet: SpriteSheet?
    private var t: Double = 0
    private var frame = -1
    private var fps: Double = 10
    private(set) var isUp = false
    private(set) var holdingTimer = false
    var onClickHer: (() -> Void)?
    var onClickTimer: (() -> Void)?
    /// Where the countdown sits in her paws, as fractions of the frame (centre x, centre y, size).
    static let timerSpot = (x: 0.5, y: 0.135, size: 0.22)      // art/big_render.py TIMER_CENTRE, TIMER_D

    init(library: SpriteLibrary, ink: NSColor) {
        self.library = library
        self.ink = ink
        panel = OverlayPanel(size: CGSize(width: 100, height: 100))
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.ignoresMouseEvents = true
        let view = ClickThroughView(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        view.wantsLayer = true
        view.layer = root
        root.masksToBounds = true
        sprite.contentsGravity = .resize
        sprite.actions = ["contents": NSNull(), "contentsRect": NSNull(), "bounds": NSNull(), "position": NSNull()]
        timer.actions = ["contents": NSNull(), "frame": NSNull()]
        timer.contentsScale = 2
        root.addSublayer(sprite)
        root.addSublayer(timer)
        panel.contentView = view
        view.onDown = { [weak self] p in self?.clicked(at: p) }
    }

    private var size: CGFloat = 100
    private var timerRect: CGRect {
        let s = BigKiciPanel.timerSpot
        let d = size * CGFloat(s.size)
        return CGRect(x: size * CGFloat(s.x) - d / 2, y: size * CGFloat(s.y) - d / 2, width: d, height: d)
    }

    /// The countdown's place on screen (for leaving it behind when she drops down).
    var timerScreenRect: CGRect { timerRect.offsetBy(dx: panel.frame.minX, dy: panel.frame.minY) }

    func rise(meowing: Bool) {
        guard let scr = NSScreen.main?.frame else { return }
        size = (scr.width * 0.45).rounded()
        panel.setFrame(CGRect(x: (scr.midX - size / 2).rounded(), y: scr.minY, width: size, height: size), display: false)
        root.frame = CGRect(x: 0, y: 0, width: size, height: size)
        sprite.frame = root.bounds
        holdingTimer = false
        timer.isHidden = true
        setMeowing(meowing)
        isUp = true
        panel.orderFrontRegardless()
        let up = CABasicAnimation(keyPath: "transform.translation.y")
        up.fromValue = -size; up.toValue = 0; up.duration = 0.55
        up.timingFunction = CAMediaTimingFunction(name: .easeOut)
        sprite.add(up, forKey: "rise")
    }

    func setMeowing(_ meowing: Bool) {
        sheet = library.sheet(meowing ? "bigmeow" : "bigidle", variant: "normal")
        fps = meowing ? 10 : 8
        t = 0; frame = -1
    }

    /// She holds up the countdown.
    func holdTimer(remaining: TimeInterval, total: TimeInterval) {
        holdingTimer = true
        setMeowing(false)
        timer.isHidden = false
        timer.frame = timerRect
        updateTimer(remaining: remaining, total: total)
    }

    func updateTimer(remaining: TimeInterval, total: TimeInterval) {
        guard holdingTimer else { return }
        timer.contents = AnalogTimer.image(size: timerRect.width, remaining: remaining, total: total, ink: ink)
    }

    /// Down she goes.
    func drop() {
        guard isUp else { return }
        isUp = false
        holdingTimer = false
        timer.isHidden = true
        panel.ignoresMouseEvents = true
        let down = CABasicAnimation(keyPath: "transform.translation.y")
        down.fromValue = 0; down.toValue = -size; down.duration = 0.4
        down.timingFunction = CAMediaTimingFunction(name: .easeIn)
        down.isRemovedOnCompletion = false; down.fillMode = .forwards
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            guard let self, !self.isUp else { return }
            self.panel.orderOut(nil); self.sprite.removeAllAnimations()
        }
        sprite.add(down, forKey: "drop")
        CATransaction.commit()
    }

    /// Advance the animation; take clicks only over her own pixels (and the timer).
    func update(dt: Double, mouse: CGPoint) {
        guard isUp, let sheet else { return }
        t += dt
        let f = Int(t * fps) % sheet.frames
        if f != frame {
            frame = f
            CATransaction.begin(); CATransaction.setDisableActions(true)
            sprite.contents = sheet.image
            sprite.contentsRect = sheet.contentsRect(f)
            CATransaction.commit()
        }
        let p = CGPoint(x: mouse.x - panel.frame.minX, y: mouse.y - panel.frame.minY)
        let over = hit(p)
        if panel.ignoresMouseEvents == over { panel.ignoresMouseEvents = !over }
    }

    private func overTimer(_ p: CGPoint) -> Bool {
        holdingTimer && hypot(p.x - timerRect.midX, p.y - timerRect.midY) <= timerRect.width / 2
    }

    private func hit(_ p: CGPoint) -> Bool {
        guard let sheet, p.x >= 0, p.y >= 0, p.x < size, p.y < size else { return false }
        if overTimer(p) { return true }
        return sheet.alpha(frame: max(frame, 0), u: Double(p.x / size), v: Double(p.y / size)) > 40
    }

    private func clicked(at p: CGPoint) {
        if overTimer(p) { onClickTimer?() } else if hit(p) { onClickHer?() }
    }

    private final class ClickThroughView: NSView {
        var onDown: ((CGPoint) -> Void)?
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { onDown?(convert(event.locationInWindow, from: nil)) }
    }
}

/// The countdown on its own, left behind when she drops down. Click it to get back to work.
final class TimerPanel {
    private let panel: OverlayPanel
    private let view: TapView
    private let ink: NSColor
    private var size: CGFloat = 150
    var onClick: (() -> Void)?

    init(ink: NSColor) {
        self.ink = ink
        panel = OverlayPanel(size: CGSize(width: 150, height: 150))
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.ignoresMouseEvents = false
        view = TapView(frame: CGRect(x: 0, y: 0, width: 150, height: 150))
        view.wantsLayer = true
        view.layer?.contentsScale = 2
        panel.contentView = view
        view.onTap = { [weak self] in self?.onClick?() }
    }

    var isShown: Bool { panel.isVisible }

    func show(in rect: CGRect, remaining: TimeInterval, total: TimeInterval) {
        size = rect.width
        panel.setFrame(rect, display: false)
        view.frame = CGRect(x: 0, y: 0, width: size, height: size)
        update(remaining: remaining, total: total)
        panel.orderFrontRegardless()
    }

    func update(remaining: TimeInterval, total: TimeInterval) {
        view.layer?.contents = AnalogTimer.image(size: size, remaining: remaining, total: total, ink: ink)
    }

    func hide() { panel.orderOut(nil) }

    private final class TapView: NSView {
        var onTap: (() -> Void)?
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { onTap?() }
    }
}
