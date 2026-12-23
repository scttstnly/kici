import AppKit
import QuartzCore
import KiciCore

/// One mouse or bird on screen: a small click-through panel playing a sprite strip at 24 fps, flipped
/// for facing, with an optional clip line (to look like it's behind a window top) and its own particles.
final class CritterPanel {
    private let panel: OverlayPanel
    private let clip = CALayer()
    private let sprite = CALayer()
    private let clipMask = CAShapeLayer()
    let fx = CALayer()
    private let library: SpriteLibrary
    private let size: CGFloat
    private let anchor: CGPoint
    private var animName = ""
    private var sheet: SpriteSheet?
    private var t: Double = 0
    private var frame = -1
    let particles: ParticleEmitter

    init(library: SpriteLibrary, art: ParticleArt, spritePt: CGFloat = 64) {
        self.library = library
        size = spritePt
        let panelSize = CGSize(width: spritePt * 2, height: spritePt * 2)
        anchor = CGPoint(x: panelSize.width / 2, y: spritePt * 0.4)
        panel = OverlayPanel(size: panelSize)
        panel.ignoresMouseEvents = true
        let view = CritterView(frame: CGRect(origin: .zero, size: panelSize))
        view.wantsLayer = true
        let root = CALayer()
        view.layer = root
        clip.frame = CGRect(origin: .zero, size: panelSize)
        sprite.bounds = CGRect(x: 0, y: 0, width: spritePt, height: spritePt)
        sprite.position = anchor
        sprite.contentsGravity = .resize
        sprite.contentsScale = 2
        let none: [String: CAAction] = ["contents": NSNull(), "contentsRect": NSNull(), "position": NSNull(),
                                        "transform": NSNull(), "anchorPoint": NSNull(), "path": NSNull()]
        sprite.actions = none
        clipMask.actions = none
        clip.addSublayer(sprite)
        root.addSublayer(clip)
        fx.frame = clip.frame
        root.addSublayer(fx)
        panel.contentView = view
        particles = ParticleEmitter(art: art, host: fx)
    }

    func show() { panel.orderFrontRegardless() }
    func close() { panel.orderOut(nil) }
    var layer: CALayer? { panel.contentView?.layer }
    var lastAnim: String { animName }

    /// kind: "mouse" or "bird"; anim without the prefix.
    /// With `variant` (the visitor cat), `anim` is one of kici's own strips in that colour variant.
    func update(kind: String, anim: String, position: CGPoint, facingRight: Bool, clipBelow: CGFloat?, dt: Double,
                variant: String? = nil, rate: Double = 1, guest: GuestCat? = nil, age: Mind.Stage = .adult) {
        let name = guest.map { "\(anim)#\($0.name)#\(age)" } ?? (variant.map { "\(anim)_\($0)" } ?? "\(kind)_\(anim)")
        if name != animName {
            animName = name
            if let g = guest { sheet = library.guestSheet(anim, guest: g, age: age) }
            else { sheet = variant.map { library.sheet(anim, variant: $0) } ?? library.sheet("\(kind)_\(anim)", variant: "") }
            t = 0; frame = -1
        }
        lastFacingRight = facingRight
        t += dt * rate
        let origin = CGPoint(x: (position.x - anchor.x).rounded(), y: (position.y - anchor.y).rounded())
        panel.setFrameOrigin(origin)
        guard let sheet else { return }
        let f = Int(t * library.manifest.fps) % sheet.frames
        CATransaction.begin(); CATransaction.setDisableActions(true)
        if f != frame {
            frame = f
            sprite.contents = sheet.image
            sprite.contentsRect = sheet.contentsRect(f)
            sprite.anchorPoint = sheet.anchor
        }
        sprite.transform = CATransform3DMakeScale(facingRight ? 1 : -1, 1, 1)
        if let c = clipBelow {
            let y = c - origin.y
            clipMask.path = CGPath(rect: CGRect(x: 0, y: y, width: clip.bounds.width, height: max(0, clip.bounds.height - y)),
                                   transform: nil)
            clip.mask = clipMask
        } else {
            clip.mask = nil
        }
        CATransaction.commit()
    }

    /// Point above the critter's head, in panel coordinates.
    var headPoint: CGPoint { CGPoint(x: anchor.x, y: anchor.y + size * 0.62) }

    /// Out of sight (a guest hiding in the bag).
    func setHidden(_ h: Bool) {
        let a: Float = h ? 0 : 1
        if clip.opacity != a { CATransaction.begin(); CATransaction.setDisableActions(true); clip.opacity = a; CATransaction.commit() }
    }

    /// The appearance changed: fetch this strip again next frame.
    func forceReload() { animName = ""; frame = -1 }

    // clicks (the guest cats): taken only over the critter's own pixels
    var onClick: (() -> Void)? { didSet { (panel.contentView as? CritterView)?.onDown = onClick } }
    private var lastFacingRight = true

    func updateHit(mouse: CGPoint) {
        guard onClick != nil, let sheet else { return }
        let px = mouse.x - (panel.frame.minX + anchor.x), py = mouse.y - (panel.frame.minY + anchor.y)
        let u = Double(px / size) * (lastFacingRight ? 1 : -1) + Double(sheet.anchor.x)
        let v = Double(py / size) + Double(sheet.anchor.y)
        let over = sheet.alpha(frame: max(frame, 0), u: u, v: v) > 40
        if panel.ignoresMouseEvents == over { panel.ignoresMouseEvents = !over }
    }

    final class CritterView: NSView {
        var onDown: (() -> Void)?
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { onDown?() }
    }
}

/// A small click-through panel that follows the cursor: the laser dot or the grooming brush.
final class CursorToy {
    private let panel: OverlayPanel
    private let layer = CALayer()
    private let hot: CGPoint

    init(image: CGImage, size: CGSize, hotSpot: CGPoint) {
        panel = OverlayPanel(size: size)
        panel.ignoresMouseEvents = true
        panel.level = .statusBar
        let view = NSView(frame: CGRect(origin: .zero, size: size))
        view.wantsLayer = true
        layer.frame = view.bounds
        layer.contents = image
        layer.contentsScale = 2
        view.layer = layer
        panel.contentView = view
        hot = hotSpot
    }

    var isShown: Bool { panel.isVisible }
    func show() { panel.orderFrontRegardless() }
    func setImage(_ img: CGImage?) { layer.contents = img }
    func hide() { panel.orderOut(nil) }
    func move(to p: CGPoint) { panel.setFrameOrigin(CGPoint(x: (p.x - hot.x).rounded(), y: (p.y - hot.y).rounded())) }

    static func laserImage() -> CGImage? {
        drawImage(CGSize(width: 24, height: 24)) { ctx, r in
            for (rad, a) in [(11.0, 0.18), (8.0, 0.35), (5.0, 1.0)] {
                ctx.setFillColor(NSColor(srgbRed: 1, green: 0.23, blue: 0.23, alpha: a).cgColor)
                ctx.fillEllipse(in: CGRect(x: r.midX - rad, y: r.midY - rad, width: rad * 2, height: rad * 2))
            }
            ctx.setFillColor(NSColor.white.withAlphaComponent(0.8).cgColor)
            ctx.fillEllipse(in: CGRect(x: r.midX - 1.5, y: r.midY, width: 3, height: 3))
        }
    }

    static func brushImage(ink: NSColor) -> CGImage? {
        drawImage(CGSize(width: 34, height: 34)) { ctx, _ in
            ctx.setLineWidth(2); ctx.setStrokeColor(ink.cgColor); ctx.setLineJoin(.round)
            // handle
            ctx.setFillColor(NSColor(srgbRed: 0.82, green: 0.62, blue: 0.45, alpha: 1).cgColor)
            let handle = CGPath(roundedRect: CGRect(x: 14, y: 16, width: 7, height: 16), cornerWidth: 3, cornerHeight: 3, transform: nil)
            ctx.addPath(handle); ctx.fillPath(); ctx.addPath(handle); ctx.strokePath()
            // head with bristles
            ctx.setFillColor(NSColor(srgbRed: 0.66, green: 0.85, blue: 0.92, alpha: 1).cgColor)
            let head = CGPath(roundedRect: CGRect(x: 5, y: 8, width: 25, height: 10), cornerWidth: 4, cornerHeight: 4, transform: nil)
            ctx.addPath(head); ctx.fillPath(); ctx.addPath(head); ctx.strokePath()
            for i in 0..<6 {
                let x = 8 + CGFloat(i) * 4
                ctx.move(to: CGPoint(x: x, y: 8)); ctx.addLine(to: CGPoint(x: x, y: 2))
            }
            ctx.strokePath()
        }
    }

    static func drawImage(_ size: CGSize, _ body: (CGContext, CGRect) -> Void) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: Int(size.width * 2), height: Int(size.height * 2), bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.scaleBy(x: 2, y: 2)
        body(ctx, CGRect(origin: .zero, size: size))
        return Appearance.shared.filtered(ctx.makeImage())
    }
}

/// While the laser pointer is in hand: an invisible panel over the desktop (below kici and her props)
/// that swallows clicks, so clicking switches the dot on and off instead of clicking other apps.
/// Right-click puts the pointer away. The menu bar stays reachable (it covers the visible frame only).
final class ClickCatcher {
    private let panel: OverlayPanel
    private let view = CatcherView()

    init(onClick: @escaping () -> Void, onRightClick: @escaping () -> Void) {
        panel = OverlayPanel(size: CGSize(width: 10, height: 10))
        panel.isChrome = true
        panel.ignoresMouseEvents = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue - 1)
        // fully transparent pixels let clicks through: keep a 1/255 alpha (imperceptible)
        panel.backgroundColor = NSColor(white: 0, alpha: 1.0 / 255.0)
        view.onClick = onClick
        view.onRightClick = onRightClick
        panel.contentView = view
    }

    func show() {
        panel.setFrame(NSScreen.main?.visibleFrame ?? .zero, display: false)
        panel.orderFrontRegardless()
    }
    func hide() { panel.orderOut(nil) }

    private final class CatcherView: NSView {
        var onClick: (() -> Void)?
        var onRightClick: (() -> Void)?
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { onClick?() }
        override func rightMouseDown(with event: NSEvent) { onRightClick?() }
    }
}
