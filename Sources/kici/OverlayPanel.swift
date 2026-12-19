import AppKit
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
}

/// Layer-hosting view: anchorLayer sits at the pet's anchor point (squash/shake pivot there);
/// spriteLayer inside it shows the current frame and mirrors for facing.
final class PetView: NSView {
    let anchorLayer = CALayer()
    let spriteLayer = CALayer()
    let clipLayer = CALayer()           // masks her when she's behind a window or inside a small one
    let clipMask = CAShapeLayer()
    let fxLayer = CALayer()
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
