import AppKit
import QuartzCore
import KiciCore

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
    private var ink: NSColor = .black
    func refresh() { feather.contents = FeatherToy.featherImage(ink: ink) }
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
        self.ink = ink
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

    /// Where the sunbeam lies, `progress` (0...1) of the way through a sunny spell: it crosses the floor
    /// from right to left.
    func beam(progress: Double, screen: CGRect) -> ClosedRange<CGFloat>? {
        let k = CGFloat(min(1, max(0, progress)))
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
    private var ink: NSColor = .black
    func refresh() { bubble.contents = BubblePanel.bubbleImage(size, ink: ink) }

    init(ink: NSColor) {
        panel = OverlayPanel(size: size)
        panel.ignoresMouseEvents = true
        let view = NSView(frame: CGRect(origin: .zero, size: size))
        view.wantsLayer = true
        let root = CALayer()
        view.layer = root
        bubble.frame = root.bounds.insetBy(dx: 0, dy: 0)
        bubble.contents = BubblePanel.bubbleImage(size, ink: ink)
        self.ink = ink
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

/// The little window she watches the weather through: a framed pane on the floor showing the game world's
/// sky (day or night, and the weather). It only comes up when there's something to see. Like the shop, it
/// arrives from below the screen in pieces (sill, frame, sky, glazing bars, two curtains) that fly up,
/// tumble into place and settle; it leaves the same way.
final class SkyWindowPanel {
    private let panel: OverlayPanel
    private let root = CALayer()
    private let ink: NSColor
    private let size = CGSize(width: 66, height: 78)
    private let dropPt: CGFloat = 60
    private var parts: [(name: String, layer: CALayer)] = []
    private var shownKey = ""
    private(set) var isUp = false
    /// Where it stands (centre x on the floor).
    private(set) var x: CGFloat = 0

    init(ink: NSColor) {
        self.ink = ink
        panel = OverlayPanel(size: CGSize(width: size.width + 24, height: size.height + dropPt))
        panel.ignoresMouseEvents = true
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue - 1)
        let view = NSView(frame: CGRect(x: 0, y: 0, width: size.width + 24, height: size.height + dropPt))
        view.wantsLayer = true
        view.layer = root
        root.masksToBounds = true
        let frame = CGRect(x: 12, y: dropPt, width: size.width, height: size.height)
        for name in ["sky", "frame", "bars", "curtainl", "curtainr", "sill"] {
            let l = CALayer()
            l.frame = frame
            l.contentsScale = 2
            l.actions = ["contents": NSNull()]
            root.addSublayer(l)
            parts.append((name, l))
        }
        panel.contentView = view
        drawStatic()
    }

    var snapshotLayer: CALayer { root }

    /// Up it comes, at `floor` (the floor point to stand on).
    func appear(at floor: CGPoint, clock: WorldClock) {
        x = floor.x
        panel.setFrameOrigin(CGPoint(x: (floor.x - size.width / 2 - 12).rounded(), y: (floor.y - dropPt).rounded()))
        update(clock: clock, t: 0)
        guard !isUp else { return }
        isUp = true
        let order = ["sill", "frame", "sky", "bars", "curtainl", "curtainr"]
        let fall = size.height + dropPt + 20
        for (i, name) in order.enumerated() {
            guard let l = parts.first(where: { $0.name == name })?.layer else { continue }
            l.removeAllAnimations()
            let y = CAKeyframeAnimation(keyPath: "transform.translation.y")
            y.values = [-fall, 10, -4, 0]
            y.keyTimes = [0, 0.6, 0.82, 1]
            y.timingFunctions = [CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .easeInEaseOut),
                                 CAMediaTimingFunction(name: .easeOut)]
            let spin = CAKeyframeAnimation(keyPath: "transform.rotation.z")
            let tilt = (i % 2 == 0 ? 1.0 : -1.0) * (0.5 + Double(i) * 0.08)
            spin.values = [tilt, tilt * 0.15, 0]
            spin.keyTimes = [0, 0.6, 1]
            let g = CAAnimationGroup()
            g.animations = [y, spin]
            g.duration = 0.5
            g.beginTime = CACurrentMediaTime() + Double(i) * 0.11
            g.fillMode = .backwards
            l.add(g, forKey: "assemble")
        }
        panel.orderFrontRegardless()
    }

    /// Down it goes, piece by piece.
    func disappear() {
        guard isUp else { return }
        isUp = false
        let fall = size.height + dropPt + 20
        let order = ["curtainr", "curtainl", "bars", "sky", "frame", "sill"]
        for (i, name) in order.enumerated() {
            guard let l = parts.first(where: { $0.name == name })?.layer else { continue }
            let a = CABasicAnimation(keyPath: "transform.translation.y")
            a.fromValue = 0; a.toValue = -fall
            a.duration = 0.32
            a.beginTime = CACurrentMediaTime() + Double(i) * 0.07
            a.timingFunction = CAMediaTimingFunction(name: .easeIn)
            a.isRemovedOnCompletion = false; a.fillMode = .both
            l.add(a, forKey: "drop")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(order.count) * 0.07 + 0.4) { [weak self] in
            guard let self, !self.isUp else { return }
            self.panel.orderOut(nil)
            for p in self.parts { p.layer.removeAllAnimations() }
        }
    }

    /// Redraw the sky when it changes; rain, snow and storms animate (a few steps a second).
    func update(clock: WorldClock, t: TimeInterval) {
        let moving = clock.weather == .rain || clock.weather == .snow || clock.weather == .storm
        let step = moving ? Int(t * 3) % 6 : 0
        let key = "\(clock.night)-\(clock.weather.rawValue)-\(step)"
        guard key != shownKey, let sky = parts.first(where: { $0.name == "sky" })?.layer else { return }
        shownKey = key
        sky.contents = SkyWindowPanel.skyImage(size, clock: clock, step: step)
    }

    // geometry shared by the pieces
    private static func frameRect(_ r: CGRect) -> CGRect { CGRect(x: 4, y: 8, width: r.width - 8, height: r.height - 12) }
    private static func paneRect(_ r: CGRect) -> CGRect { frameRect(r).insetBy(dx: 6, dy: 6) }

    /// The appearance changed: draw the pieces again.
    func refresh() { drawStatic(); shownKey = "" }

    private func drawStatic() {
        func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { NSColor(srgbRed: r, green: g, blue: b, alpha: a).cgColor }
        let ink = self.ink
        let images: [String: CGImage?] = [
            "sill": CursorToy.drawImage(size) { ctx, r in
                ctx.setFillColor(c(0.91, 0.78, 0.60)); ctx.setStrokeColor(ink.cgColor); ctx.setLineWidth(2)
                let sill = CGPath(roundedRect: CGRect(x: 1, y: 3, width: r.width - 2, height: 8), cornerWidth: 3, cornerHeight: 3, transform: nil)
                ctx.addPath(sill); ctx.fillPath(); ctx.addPath(sill); ctx.strokePath()
            },
            "frame": CursorToy.drawImage(size) { ctx, r in
                let f = SkyWindowPanel.frameRect(r), pane = SkyWindowPanel.paneRect(r)
                let fp = CGMutablePath()
                fp.addPath(CGPath(roundedRect: f, cornerWidth: 5, cornerHeight: 5, transform: nil))
                fp.addRect(pane)
                ctx.setFillColor(c(1.0, 0.96, 0.92)); ctx.addPath(fp); ctx.fillPath(using: .evenOdd)
                ctx.setStrokeColor(ink.cgColor); ctx.setLineWidth(2.4)
                ctx.addPath(CGPath(roundedRect: f, cornerWidth: 5, cornerHeight: 5, transform: nil)); ctx.strokePath()
            },
            "bars": CursorToy.drawImage(size) { ctx, r in
                let pane = SkyWindowPanel.paneRect(r)
                ctx.setStrokeColor(ink.cgColor); ctx.setLineWidth(2)
                ctx.stroke(pane)
                ctx.move(to: CGPoint(x: pane.midX, y: pane.minY)); ctx.addLine(to: CGPoint(x: pane.midX, y: pane.maxY))
                ctx.move(to: CGPoint(x: pane.minX, y: pane.midY)); ctx.addLine(to: CGPoint(x: pane.maxX, y: pane.midY))
                ctx.strokePath()
            },
            "curtainl": SkyWindowPanel.curtain(size, left: true, ink: ink),
            "curtainr": SkyWindowPanel.curtain(size, left: false, ink: ink),
        ]
        for p in parts { if let img = images[p.name] { p.layer.contents = img } }
    }

    /// A little pink curtain, tied back at the side of the pane.
    private static func curtain(_ size: CGSize, left: Bool, ink: NSColor) -> CGImage? {
        CursorToy.drawImage(size) { ctx, r in
            let pane = paneRect(r)
            let x0 = left ? pane.minX - 1 : pane.maxX + 1
            let d: CGFloat = left ? 1 : -1
            let p = CGMutablePath()
            p.move(to: CGPoint(x: x0, y: pane.maxY + 1))
            p.addLine(to: CGPoint(x: x0 + d * 13, y: pane.maxY + 1))
            p.addQuadCurve(to: CGPoint(x: x0 + d * 4, y: pane.midY - 4), control: CGPoint(x: x0 + d * 12, y: pane.midY + 6))
            p.addQuadCurve(to: CGPoint(x: x0 + d * 9, y: pane.minY + 1), control: CGPoint(x: x0 + d * 2, y: pane.minY + 10))
            p.addLine(to: CGPoint(x: x0, y: pane.minY + 1))
            p.closeSubpath()
            ctx.setFillColor(NSColor(srgbRed: 1.0, green: 0.76, blue: 0.80, alpha: 1).cgColor)
            ctx.addPath(p); ctx.fillPath()
            ctx.setStrokeColor(ink.cgColor); ctx.setLineWidth(1.6)
            ctx.addPath(p); ctx.strokePath()
            // the tie
            ctx.setFillColor(NSColor(srgbRed: 0.81, green: 0.78, blue: 0.93, alpha: 1).cgColor)
            let tie = CGRect(x: x0 + d * 4 - 3, y: pane.midY - 7, width: 6, height: 5)
            ctx.fillEllipse(in: tie); ctx.strokeEllipse(in: tie)
        }
    }

    /// The moon as a sphere: lit from the upper left, shading to its limb, a soft shadow across one side,
    /// a few craters, a faint glow and a thin outline (the game's ink).
    static func drawMoon(_ ctx: CGContext, at p: CGPoint, radius r: CGFloat) {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { NSColor(srgbRed: r, green: g, blue: b, alpha: a).cgColor }
        // a faint glow
        if let glow = CGGradient(colorsSpace: space, colors: [c(1, 0.96, 0.82, 0.38), c(1, 0.96, 0.82, 0)] as CFArray, locations: [0, 1]) {
            ctx.drawRadialGradient(glow, startCenter: p, startRadius: r * 0.8, endCenter: p, endRadius: r * 2.2, options: [])
        }
        let disc = CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)
        ctx.saveGState()
        ctx.addEllipse(in: disc); ctx.clip()
        // the sphere: brightest toward the light (upper left), greying out toward the limb
        let light = CGPoint(x: p.x - r * 0.35, y: p.y + r * 0.35)
        if let body = CGGradient(colorsSpace: space, colors: [c(1.0, 0.99, 0.90), c(0.94, 0.90, 0.76), c(0.68, 0.66, 0.70)] as CFArray,
                                 locations: [0, 0.55, 1]) {
            ctx.drawRadialGradient(body, startCenter: light, startRadius: 0, endCenter: p, endRadius: r * 1.15, options: [.drawsAfterEndLocation])
        }
        // craters: a darker dip with a lit lower rim
        for (dx, dy, cr) in [(-0.25, 0.30, 0.22), (0.30, -0.15, 0.17), (-0.05, -0.45, 0.13)] as [(CGFloat, CGFloat, CGFloat)] {
            let cp = CGPoint(x: p.x + dx * r, y: p.y + dy * r), rr = cr * r
            ctx.setFillColor(c(0.78, 0.74, 0.66, 0.65)); ctx.fillEllipse(in: CGRect(x: cp.x - rr, y: cp.y - rr, width: rr * 2, height: rr * 2))
            ctx.setFillColor(c(1, 0.98, 0.9, 0.55)); ctx.fillEllipse(in: CGRect(x: cp.x - rr * 0.6, y: cp.y - rr, width: rr * 1.2, height: rr * 0.6))
        }
        // the night side: a soft-edged shadow across the right (a waxing gibbous)
        if let shade = CGGradient(colorsSpace: space, colors: [c(0.16, 0.18, 0.34, 0), c(0.16, 0.18, 0.34, 0.55), c(0.16, 0.18, 0.34, 0.85)] as CFArray,
                                  locations: [0, 0.45, 1]) {
            ctx.drawLinearGradient(shade, start: CGPoint(x: p.x + r * 0.15, y: p.y), end: CGPoint(x: p.x + r, y: p.y), options: [.drawsAfterEndLocation])
        }
        ctx.restoreGState()
        // a thin outline, like the rest of the art
        ctx.setStrokeColor(c(0.23, 0.14, 0.09, 0.45)); ctx.setLineWidth(0.9)
        ctx.strokeEllipse(in: disc)
    }

    /// The sky through the pane (only the pane area is drawn; the frame covers the rest).
    static func skyImage(_ size: CGSize, clock: WorldClock, step: Int) -> CGImage? {
        CursorToy.drawImage(size) { ctx, r in
            func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { NSColor(srgbRed: r, green: g, blue: b, alpha: a).cgColor }
            let pane = paneRect(r)
            let n = clock.night
            let sky: CGColor
            switch clock.weather {
            case .clear: sky = n ? c(0.23, 0.26, 0.45) : c(0.66, 0.85, 0.94)
            case .cloudy: sky = n ? c(0.30, 0.32, 0.42) : c(0.78, 0.84, 0.90)
            case .rain: sky = n ? c(0.25, 0.28, 0.38) : c(0.66, 0.72, 0.80)
            case .storm: sky = n ? c(0.18, 0.19, 0.28) : c(0.45, 0.48, 0.58)
            case .snow: sky = n ? c(0.36, 0.40, 0.55) : c(0.88, 0.92, 0.97)
            case .heat: sky = n ? c(0.36, 0.26, 0.40) : c(1.0, 0.86, 0.60)
            }
            ctx.clip(to: pane)
            ctx.setFillColor(sky); ctx.fill(pane)
            if clock.weather == .clear || clock.weather == .heat || clock.weather == .cloudy {
                let big: CGFloat = clock.weather == .heat ? 11 : 8
                // (the moon sits in the top-right pane, clear of the bar and the curtain)
                let centre = n ? CGPoint(x: pane.midX + 10, y: pane.maxY - 19) : CGPoint(x: pane.maxX - 14, y: pane.maxY - 14)
                if n {
                    SkyWindowPanel.drawMoon(ctx, at: centre, radius: 6.5)
                    ctx.setFillColor(c(1, 1, 1, 0.9))
                    for (sx, sy) in [(10.0, 20.0), (22.0, 34.0), (14.0, 44.0), (30.0, 18.0)] {
                        ctx.fillEllipse(in: CGRect(x: pane.minX + sx, y: pane.minY + sy, width: 2, height: 2))
                    }
                } else {
                    ctx.setFillColor(c(1.0, 0.88, 0.45)); ctx.fillEllipse(in: CGRect(x: centre.x - big, y: centre.y - big, width: big * 2, height: big * 2))
                }
            }
            if clock.weather != .clear && clock.weather != .heat {
                ctx.setFillColor(n ? c(0.55, 0.58, 0.68) : (clock.weather == .storm ? c(0.36, 0.38, 0.46) : c(1, 1, 1, 0.95)))
                for (cx, cy, w) in [(pane.minX + 4, pane.maxY - 20, 26.0), (pane.minX + 22, pane.maxY - 30, 24.0)] {
                    ctx.fillEllipse(in: CGRect(x: cx, y: cy, width: w, height: 12))
                    ctx.fillEllipse(in: CGRect(x: cx + 6, y: cy + 5, width: w * 0.6, height: 11))
                }
            }
            if clock.weather == .rain || clock.weather == .storm {
                ctx.setStrokeColor(c(0.80, 0.90, 1.0, 0.95)); ctx.setLineWidth(1.4)
                for i in 0..<7 {
                    let x = pane.minX + CGFloat(i) * 8 + 2
                    let y = pane.maxY - CGFloat((i * 13 + step * 9) % Int(pane.height))
                    ctx.move(to: CGPoint(x: x, y: y)); ctx.addLine(to: CGPoint(x: x - 3, y: y - 8))
                }
                ctx.strokePath()
                if clock.weather == .storm && step == 2 {
                    ctx.setFillColor(c(1.0, 0.95, 0.55))
                    ctx.move(to: CGPoint(x: pane.midX + 4, y: pane.maxY - 22)); ctx.addLine(to: CGPoint(x: pane.midX - 4, y: pane.midY))
                    ctx.addLine(to: CGPoint(x: pane.midX + 2, y: pane.midY)); ctx.addLine(to: CGPoint(x: pane.midX - 5, y: pane.minY + 8))
                    ctx.addLine(to: CGPoint(x: pane.midX + 8, y: pane.midY + 4)); ctx.addLine(to: CGPoint(x: pane.midX + 2, y: pane.midY + 4))
                    ctx.closePath(); ctx.fillPath()
                }
            } else if clock.weather == .snow {
                ctx.setFillColor(c(1, 1, 1))
                for i in 0..<9 {
                    let x = pane.minX + CGFloat((i * 17) % Int(pane.width - 4)) + 2
                    let y = pane.maxY - CGFloat((i * 11 + step * 6) % Int(pane.height))
                    ctx.fillEllipse(in: CGRect(x: x, y: y, width: 3, height: 3))
                }
                ctx.fill(CGRect(x: pane.minX, y: pane.minY, width: pane.width, height: 6))
            } else if clock.weather == .heat && !n {
                ctx.setStrokeColor(c(1, 1, 1, 0.6)); ctx.setLineWidth(1.2)
                for i in 0..<3 {
                    let y = pane.minY + 8 + CGFloat(i) * 9
                    ctx.move(to: CGPoint(x: pane.minX + 4, y: y))
                    ctx.addCurve(to: CGPoint(x: pane.maxX - 4, y: y), control1: CGPoint(x: pane.midX - 6, y: y + 4),
                                 control2: CGPoint(x: pane.midX + 6, y: y - 4))
                }
                ctx.strokePath()
            }
        }
    }
}
