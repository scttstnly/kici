import AppKit
import simd
import QuartzCore

/// Borderless, transparent, non-activating floating panel. It never takes focus; clicks reach it only
/// while the pointer is over an opaque sprite pixel (see PetController.updateHitTest).
final class OverlayPanel: NSPanel {
    init(size: CGSize) {
        super.init(contentRect: CGRect(origin: .zero, size: size),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .floating
        isFloatingPanel = true
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        ignoresMouseEvents = true
        isMovable = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    /// Controls (the put-away button, the laser's click catcher): never faded or hidden by Appearance.
    var isChrome = false
    /// While everything is hidden, nothing of hers takes a click.
    override var ignoresMouseEvents: Bool {
        get { super.ignoresMouseEvents }
        set { super.ignoresMouseEvents = newValue || (Appearance.shared.hidden && !isChrome) }
    }
}

/// Layer-hosting view: anchorLayer sits at the pet's anchor point (squash/shake pivot there);
/// spriteLayer inside it shows the current frame and mirrors for facing.
final class PetView: NSView {
    let anchorLayer = CALayer()
    let spriteLayer = CALayer()
    let clipLayer = CALayer()           // masks her when she's behind a window or inside a small one
    let clipMask = CAShapeLayer()
    let fxLayer = CALayer()
    /// Rev 19: what she's wearing (a hat or bow on her head, a collar or bandana at her neck).
    let headWear = CALayer()
    let neckWear = CALayer()
    var onMouseDown: (() -> Void)?          // press: squash feedback
    var onClick: (() -> Void)?              // released without dragging: a pet
    var onDrag: ((CGPoint) -> Void)?        // dragging; screen point
    var onDragEnd: ((CGVector) -> Void)?    // let go; velocity pt/s
    private var downAt: CGPoint?
    private var dragging = false
    private var samples: [(CGPoint, TimeInterval)] = []

    init(size: CGSize, anchor: CGPoint, spriteSize: CGFloat) {
        super.init(frame: CGRect(origin: .zero, size: size))
        let root = CALayer()
        layer = root
        wantsLayer = true
        root.masksToBounds = false
        anchorLayer.bounds = .zero
        anchorLayer.position = anchor
        spriteLayer.bounds = CGRect(x: 0, y: 0, width: spriteSize, height: spriteSize)
        spriteLayer.position = .zero
        spriteLayer.contentsGravity = .resize
        spriteLayer.contentsScale = 2
        spriteLayer.magnificationFilter = .linear
        spriteLayer.minificationFilter = .trilinear
        anchorLayer.addSublayer(spriteLayer)
        for w in [neckWear, headWear] {
            w.contentsGravity = .resize; w.contentsScale = 2; w.isHidden = true
            w.actions = ["contents": NSNull(), "position": NSNull(), "transform": NSNull(), "bounds": NSNull(), "anchorPoint": NSNull(), "hidden": NSNull()]
            anchorLayer.addSublayer(w)
        }
        clipLayer.frame = bounds
        clipLayer.addSublayer(anchorLayer)
        root.addSublayer(clipLayer)
        clipMask.fillRule = .evenOdd
        clipMask.actions = ["path": NSNull()]
        fxLayer.frame = bounds
        root.addSublayer(fxLayer)
        // nothing here should animate implicitly
        let none: [String: CAAction] = ["contents": NSNull(), "contentsRect": NSNull(), "position": NSNull(),
                                        "transform": NSNull(), "anchorPoint": NSNull(), "bounds": NSNull()]
        spriteLayer.actions = none
        anchorLayer.actions = none
    }

    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    var isDragging: Bool { dragging }

    override func mouseDown(with event: NSEvent) {
        downAt = NSEvent.mouseLocation
        dragging = false
        samples = []
        onMouseDown?()
    }

    override func mouseDragged(with event: NSEvent) {
        let p = NSEvent.mouseLocation
        guard let d = downAt else { return }
        if !dragging && hypot(p.x - d.x, p.y - d.y) > 6 { dragging = true }
        guard dragging else { return }
        samples.append((p, event.timestamp))
        if samples.count > 6 { samples.removeFirst() }
        onDrag?(p)
    }

    override func mouseUp(with event: NSEvent) {
        defer { downAt = nil; dragging = false }
        guard dragging else { onClick?(); return }
        var v = CGVector.zero
        if let a = samples.first, let b = samples.last, b.1 - a.1 > 0.005 {
            v = CGVector(dx: (b.0.x - a.0.x) / (b.1 - a.1), dy: (b.0.y - a.0.y) / (b.1 - a.1))
        }
        onDragEnd?(v)
    }
    override func rightMouseDown(with event: NSEvent) {}
}

/// How everything kici puts on the screen looks: so the art never gets in the way of your work.
/// (Saved in the app's settings; the menu's Appearance section edits it.)
final class Appearance {
    static let shared = Appearance()
    /// 0.15...1: how opaque her, the guests, the props and the kiosk are.
    var opacity: Double = 1
    /// 0...1: how strong the ink outlines are (1 = as drawn; lower fades them out).
    var outline: Double = 1
    /// Inverted colours.
    var inverted = false
    /// Fade anything of hers right down while the pointer is near it.
    var fadeNearPointer = false
    /// Everything hidden and click-through (she carries on, unseen).
    var hidden = false

    /// The pixel adjustments the sprites need right now (nil: none).
    var pixelFilter: ((UnsafeMutablePointer<UInt8>, Int) -> Void)? {
        let k = Float(1 - max(0, min(1, outline)))
        let inv = inverted
        guard k > 0.001 || inv else { return nil }
        return { px, count in
            let ink = SIMD3<Float>(58, 35, 24), light = SIMD3<Float>(236, 226, 214)
            for i in 0..<count {
                let o = i * 4
                let a = Float(px[o + 3])
                if a < 4 { continue }
                var p = SIMD3(Float(px[o]), Float(px[o + 1]), Float(px[o + 2])) * (255 / a)
                if k > 0 {
                    // how much of this pixel is ink (the outline, and its antialiased edges)
                    let w = max(0, 1 - simd_length(p - ink) / 120)
                    p += (light - ink) * (w * k)
                }
                if inv { p = SIMD3(repeating: 255) - p }
                let q = simd_clamp(p, SIMD3(repeating: 0), SIMD3(repeating: 255)) * (a / 255)
                px[o] = UInt8(q.x); px[o + 1] = UInt8(q.y); px[o + 2] = UInt8(q.z)
            }
        }
    }

    /// A code-drawn picture with the current outline / invert settings applied.
    func filtered(_ img: CGImage?) -> CGImage? {
        guard let img, let f = pixelFilter,
              let ctx = CGContext(data: nil, width: img.width, height: img.height, bitsPerComponent: 8, bytesPerRow: img.width * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return img }
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height))
        if let d = ctx.data { f(d.assumingMemoryBound(to: UInt8.self), img.width * img.height) }
        return ctx.makeImage() ?? img
    }

    /// Apply opacity, fading and hiding to every overlay panel. `focus`: panels to treat as "hers" for fading.
    func apply(mouse: CGPoint) {
        for case let p as OverlayPanel in NSApp.windows where p.isVisible && !p.isChrome {
            var a = hidden ? 0 : opacity
            if fadeNearPointer && !hidden && p.frame.insetBy(dx: -40, dy: -40).contains(mouse) { a *= 0.22 }
            if abs(p.alphaValue - a) > 0.01 { p.alphaValue = a }
            if hidden && !p.ignoresMouseEvents { p.ignoresMouseEvents = true }
        }
    }
}
