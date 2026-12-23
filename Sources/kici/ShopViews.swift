import AppKit
import SwiftUI
import QuartzCore
import KiciCore

/// The shop kiosk. It "falls upward" from below the bottom of the screen in separate pieces (counter,
/// posts, back wall, awning, sign, lantern), each tumbling into place and settling with a bounce; then
/// the shopkeeper pops up behind the counter. Click him and kici runs down to the counter.
final class ShopKiosk {
    private let panel: OverlayPanel
    private let root = CALayer()
    private var pieces: [(name: String, layer: CALayer)] = []
    private let keeper = CALayer()
    private let library: SpriteLibrary
    private let spec: SpriteManifest.Kiosk
    private let sizePt: CGFloat
    private let dropPt: CGFloat = 120          // extra panel below the ground line, for pieces to rise through
    private var keeperSheet: SpriteSheet?
    private var keeperAnim = "idle"
    private var keeperT: Double = 0
    private var keeperFrame = -1
    private var keeperUntil: Date?
    private(set) var isOpen = false
    private(set) var assembled = false
    var onKeeperClick: (() -> Void)?
    /// Where the kiosk stands (its centre on the floor).
    private(set) var groundPoint = CGPoint.zero

    init?(library: SpriteLibrary) {
        guard let spec = library.manifest.kiosk else { return nil }
        self.library = library
        self.spec = spec
        sizePt = CGFloat(Double(spec.frameSize) / library.manifest.scale)
        panel = OverlayPanel(size: CGSize(width: sizePt, height: sizePt + dropPt))
        panel.ignoresMouseEvents = true
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue - 1)
        let view = KioskView(frame: CGRect(x: 0, y: 0, width: sizePt, height: sizePt + dropPt))
        view.wantsLayer = true
        view.layer = root
        root.masksToBounds = true
        let none: [String: CAAction] = ["contents": NSNull(), "contentsRect": NSNull(), "position": NSNull(), "bounds": NSNull()]
        let frame = CGRect(x: 0, y: dropPt, width: sizePt, height: sizePt)
        for name in spec.layers {
            if name == "keeper" {
                let k = library.pointSize
                // his strip's bottom edge sits on the counter top
                let groundY = dropPt + sizePt * CGFloat(spec.anchor[1])
                keeper.frame = CGRect(x: sizePt / 2 + CGFloat(spec.keeperXPt) - k / 2, y: groundY + CGFloat(spec.counterTopPt), width: k, height: k)
                keeper.contentsGravity = .resize
                keeper.actions = none
                root.addSublayer(keeper)
                continue
            }
            guard let (img, _) = library.prop(name) else { continue }
            let l = CALayer()
            l.frame = frame
            l.contents = img
            l.contentsGravity = .resize
            l.actions = none
            root.addSublayer(l)
            pieces.append((name, l))
        }
        guard pieces.count >= 5 else { return nil }
        panel.contentView = view
        view.onDown = { [weak self] p in
            guard let self, self.hitsKeeper(p) else { return }
            self.onKeeperClick?()
        }
    }

    /// The appearance changed: the pieces' pictures again.
    func reloadImages() {
        for p in pieces { if let (img, _) = library.prop(p.name) { p.layer.contents = img } }
        keeperSheet = nil; keeperFrame = -1
    }

    /// Up it comes: each piece flies up from below the screen, tumbling, and lands with a bounce.
    func open(at ground: CGPoint) {
        guard !isOpen else { return }
        isOpen = true; assembled = false
        groundPoint = ground
        let ax = sizePt * CGFloat(spec.anchor[0]), ay = dropPt + sizePt * CGFloat(spec.anchor[1])
        panel.setFrameOrigin(CGPoint(x: (ground.x - ax).rounded(), y: (ground.y - ay).rounded()))
        root.removeAllAnimations()
        keeper.removeAllAnimations()
        keeper.opacity = 0
        // order they arrive in: the counter first, then the structure, then the trimmings
        let order = ["kioskcounter", "kioskpostl", "kioskpostr", "kioskback", "kioskawning", "kiosksign", "kiosklantern"]
        let sorted = pieces.sorted { (order.firstIndex(of: $0.name) ?? 99) < (order.firstIndex(of: $1.name) ?? 99) }
        let fall = sizePt + dropPt + 40
        for (i, p) in sorted.enumerated() {
            let l = p.layer
            l.removeAllAnimations()
            let begin = CACurrentMediaTime() + Double(i) * 0.13
            let y = CAKeyframeAnimation(keyPath: "transform.translation.y")
            y.values = [-fall, 26, -9, 3, 0]
            y.keyTimes = [0, 0.55, 0.75, 0.9, 1]
            y.timingFunctions = [CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .easeInEaseOut),
                                 CAMediaTimingFunction(name: .easeInEaseOut), CAMediaTimingFunction(name: .easeOut)]
            let spin = CAKeyframeAnimation(keyPath: "transform.rotation.z")
            let tilt = (i % 2 == 0 ? 1.0 : -1.0) * (0.5 + Double(i) * 0.06)
            spin.values = [tilt, tilt * 0.2, -tilt * 0.05, 0]
            spin.keyTimes = [0, 0.55, 0.8, 1]
            let g = CAAnimationGroup()
            g.animations = [y, spin]
            g.duration = 0.62
            g.beginTime = begin
            g.fillMode = .backwards
            l.add(g, forKey: "assemble")
        }
        panel.orderFrontRegardless()
        let total = Double(sorted.count) * 0.13 + 0.62
        DispatchQueue.main.asyncAfter(deadline: .now() + total) { [weak self] in
            guard let self, self.isOpen else { return }
            // and up pops the shopkeeper
            self.keeper.opacity = 1
            let pop = CAKeyframeAnimation(keyPath: "transform.translation.y")
            pop.values = [-70, 8, 0]; pop.keyTimes = [0, 0.7, 1]; pop.duration = 0.35
            self.keeper.add(pop, forKey: "pop")
            self.assembled = true
            self.play("wave", for: 1.6)
        }
    }

    /// Down it goes, piece by piece, the way it came.
    func close() {
        guard isOpen else { return }
        isOpen = false; assembled = false
        panel.ignoresMouseEvents = true
        let fall = sizePt + dropPt + 40
        let down = CABasicAnimation(keyPath: "transform.translation.y")
        down.fromValue = 0; down.toValue = -70; down.duration = 0.2
        down.isRemovedOnCompletion = false; down.fillMode = .forwards
        keeper.add(down, forKey: "drop")
        for (i, p) in pieces.reversed().enumerated() {
            let a = CABasicAnimation(keyPath: "transform.translation.y")
            a.fromValue = 0; a.toValue = -fall
            a.duration = 0.4
            a.beginTime = CACurrentMediaTime() + 0.15 + Double(i) * 0.08
            a.timingFunction = CAMediaTimingFunction(name: .easeIn)
            a.isRemovedOnCompletion = false; a.fillMode = .both
            p.layer.add(a, forKey: "drop")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15 + Double(pieces.count) * 0.08 + 0.45) { [weak self] in
            guard let self, !self.isOpen else { return }
            self.panel.orderOut(nil)
            for p in self.pieces { p.layer.removeAllAnimations() }
            self.keeper.removeAllAnimations()
        }
    }

    /// The shopkeeper: "idle", "wave" (come over), "sell" (a pleased nod).
    func play(_ anim: String, for seconds: Double) {
        keeperAnim = anim; keeperT = 0; keeperFrame = -1
        keeperUntil = Date().addingTimeInterval(seconds)
    }

    func update(dt: Double, mouse: CGPoint) {
        guard isOpen else { return }
        if let u = keeperUntil, Date() >= u { keeperUntil = nil; keeperAnim = "idle"; keeperT = 0; keeperFrame = -1 }
        if keeperSheet == nil || keeperFrame < 0 { keeperSheet = library.sheet("keeper_" + keeperAnim, variant: "") }
        guard let sheet = keeperSheet else { return }
        keeperT += dt
        let f = Int(keeperT * library.manifest.fps) % sheet.frames
        if f != keeperFrame {
            keeperFrame = f
            CATransaction.begin(); CATransaction.setDisableActions(true)
            keeper.contents = sheet.image
            keeper.contentsRect = sheet.contentsRect(f)
            CATransaction.commit()
        }
        let p = CGPoint(x: mouse.x - panel.frame.minX, y: mouse.y - panel.frame.minY)
        let over = assembled && hitsKeeper(p)
        if panel.ignoresMouseEvents == over { panel.ignoresMouseEvents = !over }
    }

    private func hitsKeeper(_ p: CGPoint) -> Bool {
        guard let sheet = keeperSheet, keeper.frame.contains(p) else { return false }
        let u = Double((p.x - keeper.frame.minX) / keeper.frame.width), v = Double((p.y - keeper.frame.minY) / keeper.frame.height)
        return sheet.alpha(frame: max(keeperFrame, 0), u: u, v: v) > 40
    }

    /// Top-centre of the kiosk on screen (the shop interface sits above it).
    var topPoint: CGPoint { CGPoint(x: groundPoint.x, y: groundPoint.y + CGFloat(spec.heightPt)) }
    var widthPt: CGFloat { CGFloat(spec.widthPt) }
    var window: NSWindow { panel }
    var snapshotLayer: CALayer { root }

    private final class KioskView: NSView {
        var onDown: ((CGPoint) -> Void)?
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { onDown?(convert(event.locationInWindow, from: nil)) }
    }
}

/// The shop interface: what's for sale, in a card in the game's colours.
final class ShopWindowController {
    private var panel: NSPanel?

    func show(pet: PetController, above point: CGPoint) {
        if panel == nil {
            let p = KeyPanel(contentRect: CGRect(x: 0, y: 0, width: 400, height: 440),
                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = true
            p.level = .floating
            p.isMovableByWindowBackground = true
            p.contentViewController = NSHostingController(rootView: ShopView(pet: pet))
            panel = p
        }
        guard let p = panel else { return }
        let screen = NSScreen.main?.visibleFrame ?? .zero
        let x = min(max(point.x - 200, screen.minX + 8), screen.maxX - 408)
        let y = min(point.y + 10, screen.maxY - 448)
        p.setFrame(CGRect(x: x, y: y, width: 400, height: 440), display: true)
        p.orderFrontRegardless()
        p.makeKey()
    }

    func hide() { panel?.orderOut(nil) }
    var isShown: Bool { panel?.isVisible ?? false }

    private final class KeyPanel: NSPanel { override var canBecomeKey: Bool { true } }
}

struct ShopView: View {
    @ObservedObject var pet: PetController
    @State private var tab: Economy.Category = .toys
    private let ink = Color(red: 0.23, green: 0.14, blue: 0.09)
    private let cream = Color(red: 1.0, green: 0.96, blue: 0.92)
    private let lilac = Color(red: 0.81, green: 0.78, blue: 0.93)
    private let pink = Color(red: 1.0, green: 0.72, blue: 0.65)

    var body: some View {
        let e = pet.economy
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Junior's").font(.system(size: 20, weight: .heavy, design: .rounded))
                Spacer()
                fish(e.fish, size: 15, weight: .bold)
                Button { pet.closeShop() } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 16)) }
                    .buttonStyle(.plain).help("Close the shop")
            }
            // the tabs
            HStack(spacing: 5) {
                ForEach(Economy.Category.allCases, id: \.self) { c in
                    Button { tab = c; if c == .treats { pet.treatsShown() } } label: {
                        Text(c.rawValue).font(.system(size: 11, weight: .bold, design: .rounded))
                            .padding(.horizontal, 7).padding(.vertical, 4)
                            .background(Capsule().fill(tab == c ? pink : Color.white.opacity(0.7)))
                            .overlay(Capsule().strokeBorder(ink.opacity(tab == c ? 1 : 0.3), lineWidth: 1.5))
                    }
                    .buttonStyle(.plain)
                }
            }
            if tab == .treats {
                Text("She fancies \(e.craving) today.").font(.system(size: 11, design: .rounded)).opacity(0.7)
            }
            ScrollView {
                VStack(spacing: 7) {
                    // cheapest first: the obvious first buy is always at the top
                    ForEach(Economy.catalog.filter { $0.category == tab }.sorted { $0.price < $1.price }, id: \.id) { item in
                        row(item, e)
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .foregroundStyle(ink)
        .padding(14)
        .frame(width: 400, height: 440)
        .background(RoundedRectangle(cornerRadius: 18).fill(cream))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(ink, lineWidth: 2.5))
    }

    private func fish(_ n: Int, size: CGFloat, weight: Font.Weight) -> some View {
        HStack(spacing: 3) {
            if let img = pet.fishImage { Image(nsImage: img).resizable().interpolation(.high).frame(width: size * 1.5, height: size * 1.5) }
            Text("\(n)").font(.system(size: size, weight: weight, design: .rounded).monospacedDigit())
        }
    }

    private func row(_ item: Economy.Item, _ e: Economy) -> some View {
        let ownedForGood = item.uses == 0 && e.owned.contains(item.id)
        let left = e.stock[item.id] ?? 0
        return HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(item.name).font(.system(size: 13, weight: .bold, design: .rounded))
                    if item.uses > 0 && left > 0 {
                        Text("×\(left)").font(.system(size: 11, weight: .semibold, design: .rounded)).opacity(0.6)
                    }
                }
                Text(item.blurb).font(.system(size: 10.5, design: .rounded)).opacity(0.72)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            if ownedForGood {
                Text(item.kind == .guest ? "Visits" : "Hers").font(.system(size: 11, weight: .bold, design: .rounded))
                    .padding(.horizontal, 9).padding(.vertical, 5)
                    .background(Capsule().fill(pink.opacity(0.55)))
            } else if e.tooYoung(item.id, age: pet.mind.age) {
                // a milestone: not until she's older
                HStack(spacing: 3) { Image(systemName: "lock.fill"); Text("age \(item.minAge)") }
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .padding(.horizontal, 9).padding(.vertical, 5)
                    .background(Capsule().fill(Color.white.opacity(0.8)))
                    .overlay(Capsule().strokeBorder(ink.opacity(0.4), lineWidth: 1))
                    .help("She's \(pet.mind.age): this one's for when she's \(item.minAge)")
            } else {
                Button { pet.buyInShop(item.id) } label: {
                    fish(item.price, size: 12, weight: .bold)
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(Capsule().fill(lilac))
                        .overlay(Capsule().strokeBorder(ink, lineWidth: 1.5))
                }
                .buttonStyle(.plain)
                .disabled(!e.canBuy(item.id))
                .opacity(e.canBuy(item.id) ? 1 : 0.4)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 11).fill(Color.white.opacity(0.7)))
        .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(ink.opacity(0.25), lineWidth: 1))
    }
}
