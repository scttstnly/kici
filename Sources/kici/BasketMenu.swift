import AppKit
import SwiftUI
import QuartzCore
import KiciCore

// MARK: - the basket on its hook

/// The basket on a hook at the right of the screen. Pick kici up and it swings out; put her in and the
/// menu assembles beside it. Two panels: the back (bracket, rope, the inside of the basket) behind her,
/// and the basket's front lip in front of her, so she sits *in* it.
final class BasketRig {
    private let back: OverlayPanel
    private let front: OverlayPanel
    private let arm = CALayer()
    private let rope = CAShapeLayer()
    private let basketBack = CALayer()
    private let basketFront = CALayer()
    private let sign = CALayer()
    private let signStrings = CAShapeLayer()
    private let signSize = CGSize(width: 70, height: 34)
    private var hovering = false
    /// A kitten sits lower in it: lift her seat so she still sees over the rim.
    var seatLift: CGFloat = 0
    private let size = CGSize(width: 260, height: 380)
    private let basketSize = CGSize(width: 120, height: 96)
    private let ropeLength: CGFloat = 130
    private let library: SpriteLibrary
    private let ink: NSColor

    /// 0 = tucked away off the right edge, 1 = out.
    private var out: CGFloat = 0
    private var outTarget: CGFloat = 0
    private var outVel: CGFloat = 0
    /// The swing (radians from straight down) and how fast.
    private var angle: CGFloat = 0
    private var spin: CGFloat = 0
    private var hideAt: Date?
    private(set) var isOut = false

    init(library: SpriteLibrary) {
        self.library = library
        ink = library.palette.line
        back = OverlayPanel(size: size)
        front = OverlayPanel(size: size)
        for p in [back, front] {
            let v = NSView(frame: CGRect(origin: .zero, size: size))
            v.wantsLayer = true
            v.layer?.masksToBounds = false
            p.contentView = v
        }
        let none: [String: CAAction] = ["position": NSNull(), "transform": NSNull(), "path": NSNull(), "bounds": NSNull(), "contents": NSNull()]
        for l in [arm, rope, basketBack, basketFront] as [CALayer] { l.actions = none; l.contentsScale = 2; l.contentsGravity = .resize }
        rope.strokeColor = ink.cgColor
        rope.fillColor = nil
        rope.lineWidth = 2.5
        rope.lineCap = .round
        back.contentView?.layer?.addSublayer(rope)
        back.contentView?.layer?.addSublayer(arm)
        back.contentView?.layer?.addSublayer(basketBack)
        front.contentView?.layer?.addSublayer(basketFront)
        signStrings.strokeColor = ink.cgColor; signStrings.fillColor = nil; signStrings.lineWidth = 1.5
        signStrings.actions = none; sign.actions = none; sign.contentsScale = 2; sign.contentsGravity = .resize
        front.contentView?.layer?.addSublayer(signStrings)
        front.contentView?.layer?.addSublayer(sign)
        reloadImages()
    }

    func reloadImages() {
        if let (img, _) = library.prop("hookarm") { arm.contents = img } else { arm.contents = Self.drawnArm(ink: ink) }
        if let (img, _) = library.prop("basketback") { basketBack.contents = img } else { basketBack.contents = Self.drawnBasket(front: false, ink: ink) }
        if let (img, _) = library.prop("basketfront") { basketFront.contents = img } else { basketFront.contents = Self.drawnBasket(front: true, ink: ink) }
        sign.contents = Self.drawnSign(signSize, ink: ink, board: nil, lit: hovering)
    }

    // where it hangs (screen points)
    private var screen: CGRect { NSScreen.main?.visibleFrame ?? .zero }
    private var origin: CGPoint {
        let s = screen
        return CGPoint(x: s.maxX - size.width + (1 - out) * (size.width + 20), y: s.minY + s.height * 0.42 - size.height / 2)
    }
    /// The hook, in the panel's own points.
    private var hook: CGPoint { CGPoint(x: size.width - 74, y: size.height - 46) }
    /// The basket's centre (its handle hangs from the rope).
    private var basketCentre: CGPoint {
        CGPoint(x: hook.x + sin(angle) * ropeLength, y: hook.y - cos(angle) * ropeLength - basketSize.height / 2 + 8)
    }

    /// Where her paws go, in screen points.
    var seat: CGPoint {
        let c = basketCentre, o = origin
        return CGPoint(x: o.x + c.x, y: o.y + c.y - basketSize.height * 0.30 + seatLift)
    }
    /// Where you can drop her in: a big area round the basket (most of the right side of the screen
    /// around it), so you can't miss.
    var dropRect: CGRect {
        let c = basketCentre, o = origin, s = screen
        let r = CGRect(x: o.x + c.x - 230, y: o.y + c.y - 200, width: 460, height: 460)
        return r.intersection(s.insetBy(dx: -40, dy: 0))
    }

    /// She's being carried over the drop area: the sign lights up and the basket gives a little jiggle.
    func hover(_ over: Bool) {
        guard over != hovering else { return }
        hovering = over
        if over { spin += 0.35 }
        sign.contents = Self.drawnSign(signSize, ink: ink, board: nil, lit: over)
    }
    /// The basket on screen, for placing the menu beside it.
    var basketFrame: CGRect {
        let c = basketCentre, o = origin
        return CGRect(x: o.x + c.x - basketSize.width / 2, y: o.y + c.y - basketSize.height / 2, width: basketSize.width, height: basketSize.height)
    }

    /// (debug probe) the basket's two panels, composited.
    func snapshot(to url: URL) { Self.save([back.contentView, front.contentView].compactMap { $0 }, to: url) }
    static func save(_ views: [NSView], to url: URL) {
        guard let first = views.first, let rep = first.bitmapImageRepForCachingDisplay(in: first.bounds) else { return }
        for v in views { v.cacheDisplay(in: v.bounds, to: rep) }
        if let png = rep.representation(using: .png, properties: [:]) { try? png.write(to: url) }
    }

    func swingOut() {
        hideAt = nil
        guard !isOut else { return }
        isOut = true
        outTarget = 1
        spin = 1.6                                       // it swings as it comes out
        back.orderFrontRegardless(); front.orderFrontRegardless()
    }

    /// Back off the edge (after `delay`, unless something brings it out again first).
    func swingAway(after delay: Double = 0) { hideAt = Date().addingTimeInterval(delay) }

    /// She landed in it: a bump.
    func bump() { spin += 0.9 }

    /// Stack the panels round hers: the back behind her, the front lip in front.
    func order(around kici: NSWindow) {
        guard isOut else { return }
        back.order(.below, relativeTo: kici.windowNumber)
        front.order(.above, relativeTo: kici.windowNumber)
    }

    func update(dt: Double) {
        if let h = hideAt, Date() >= h { hideAt = nil; isOut = false; outTarget = 0 }
        guard isOut || out > 0.001 else { if back.isVisible { back.orderOut(nil); front.orderOut(nil) }; return }
        let k = CGFloat(dt)
        // the slide: a spring with a little overshoot
        outVel += ((outTarget - out) * 90 - outVel * 13) * k
        out += outVel * k
        if !isOut && out < 0.01 { out = 0; outVel = 0 }
        // the swing: a damped pendulum
        spin += (-9.8 / 1.3 * sin(angle) - spin * 1.4) * k
        angle += spin * k
        let o = origin
        back.setFrameOrigin(o); front.setFrameOrigin(o)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        arm.frame = CGRect(x: hook.x - 6, y: hook.y - 20, width: size.width - hook.x + 30, height: 44)
        let c = basketCentre
        let handle = CGPoint(x: c.x, y: c.y + basketSize.height / 2 - 6)
        let path = CGMutablePath(); path.move(to: hook); path.addLine(to: handle)
        rope.path = path
        let r = CGRect(x: c.x - basketSize.width / 2, y: c.y - basketSize.height / 2, width: basketSize.width, height: basketSize.height)
        for l in [basketBack, basketFront] {
            l.bounds = CGRect(origin: .zero, size: r.size)
            l.position = CGPoint(x: r.midX, y: r.midY)
            l.setAffineTransform(CGAffineTransform(rotationAngle: angle))
        }
        // the sign hangs from the bottom of the basket on two strings, and swings a little more than it
        let rot = CGAffineTransform(rotationAngle: angle)
        func onBasket(_ dx: CGFloat, _ dy: CGFloat) -> CGPoint {
            let v = CGPoint(x: dx, y: dy).applying(rot); return CGPoint(x: c.x + v.x, y: c.y + v.y)
        }
        let a1 = onBasket(-22, -basketSize.height / 2 + 14), a2 = onBasket(22, -basketSize.height / 2 + 14)
        let signTop = CGPoint(x: (a1.x + a2.x) / 2 + sin(angle * 1.4) * 14, y: (a1.y + a2.y) / 2 - 22)
        sign.bounds = CGRect(origin: .zero, size: signSize)
        sign.anchorPoint = CGPoint(x: 0.5, y: 1)
        sign.position = signTop
        sign.setAffineTransform(CGAffineTransform(rotationAngle: angle * 1.4))
        let sp = CGMutablePath()
        sp.move(to: a1); sp.addLine(to: CGPoint(x: signTop.x - 22, y: signTop.y - 4))
        sp.move(to: a2); sp.addLine(to: CGPoint(x: signTop.x + 22, y: signTop.y - 4))
        signStrings.path = sp
        CATransaction.commit()
    }

    // stand-ins until the art's in (same ink, the shop's colours)
    static func drawnArm(ink: NSColor) -> CGImage? {
        draw(CGSize(width: 220, height: 44)) { ctx in
            ctx.setFillColor(NSColor(red: 0.91, green: 0.79, blue: 0.64, alpha: 1).cgColor)
            ctx.setStrokeColor(ink.cgColor); ctx.setLineWidth(2.5)
            let bar = CGPath(roundedRect: CGRect(x: 6, y: 26, width: 200, height: 12), cornerWidth: 5, cornerHeight: 5, transform: nil)
            ctx.addPath(bar); ctx.drawPath(using: .fillStroke)
            ctx.addArc(center: CGPoint(x: 10, y: 20), radius: 8, startAngle: .pi * 0.1, endAngle: .pi * 1.2, clockwise: true)
            ctx.strokePath()
        }
    }
    static func drawnBasket(front: Bool, ink: NSColor) -> CGImage? {
        draw(CGSize(width: 120, height: 96)) { ctx in
            ctx.setStrokeColor(ink.cgColor); ctx.setLineWidth(2.5)
            if front {
                ctx.setFillColor(NSColor(red: 0.93, green: 0.80, blue: 0.62, alpha: 1).cgColor)
                let body = CGPath(roundedRect: CGRect(x: 4, y: 4, width: 112, height: 44), cornerWidth: 16, cornerHeight: 16, transform: nil)
                ctx.addPath(body); ctx.drawPath(using: .fillStroke)
                ctx.setStrokeColor(ink.withAlphaComponent(0.35).cgColor); ctx.setLineWidth(1.5)
                for i in 1..<7 { ctx.move(to: CGPoint(x: 4 + CGFloat(i) * 16, y: 8)); ctx.addLine(to: CGPoint(x: 4 + CGFloat(i) * 16, y: 44)) }
                ctx.strokePath()
            } else {
                ctx.setFillColor(NSColor(red: 0.81, green: 0.78, blue: 0.93, alpha: 1).cgColor)
                ctx.addEllipse(in: CGRect(x: 10, y: 34, width: 100, height: 22)); ctx.drawPath(using: .fillStroke)
                ctx.setLineWidth(3)
                ctx.addArc(center: CGPoint(x: 60, y: 44), radius: 46, startAngle: 0.15, endAngle: .pi - 0.15, clockwise: false)
                ctx.strokePath()
            }
        }
    }
    /// The little "menu" sign: a plank (the board art if it's in) with the word on it.
    static func drawnSign(_ s: CGSize, ink: NSColor, board: CGImage?, lit: Bool) -> CGImage? {
        draw(s) { ctx in
            let r = CGRect(origin: .zero, size: s).insetBy(dx: 2, dy: 2)
            if let board, !lit {
                ctx.draw(board, in: r)
            } else {
                let path = CGPath(roundedRect: r, cornerWidth: 7, cornerHeight: 7, transform: nil)
                ctx.setFillColor((lit ? NSColor(red: 0.81, green: 0.78, blue: 0.93, alpha: 1) : NSColor(red: 0.93, green: 0.82, blue: 0.66, alpha: 1)).cgColor)
                ctx.addPath(path); ctx.fillPath()
                ctx.setStrokeColor(ink.cgColor); ctx.setLineWidth(2)
                ctx.addPath(path); ctx.strokePath()
            }
            let f = NSFont.systemFont(ofSize: 15, weight: .heavy)
            let font = f.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: 15) } ?? f
            let text = NSAttributedString(string: "menu", attributes: [.font: font, .foregroundColor: ink])
            let ns = NSGraphicsContext(cgContext: ctx, flipped: false)
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = ns
            let z = text.size()
            text.draw(at: CGPoint(x: (s.width - z.width) / 2, y: (s.height - z.height) / 2 + 1))
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    private static func draw(_ s: CGSize, _ f: (CGContext) -> Void) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: Int(s.width * 2), height: Int(s.height * 2), bitsPerComponent: 8,
                                  bytesPerRow: Int(s.width * 2) * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.scaleBy(x: 2, y: 2)
        f(ctx)
        return Appearance.shared.filtered(ctx.makeImage())
    }
}

/// Which way she's looking from the basket: the frame of the "basket" strip, from where the pointer is.
/// The strip is 15 frames: three rows (up, level, down) of five (far left ... far right).
func basketFrame(head: CGPoint, mouse: CGPoint, frames: Int) -> Int {
    guard frames >= 15 else { return 0 }
    let dx = mouse.x - head.x, dy = mouse.y - head.y
    let col = Int((max(-2, min(2, dx / 160))).rounded()) + 2
    let row = dy > 90 ? 0 : dy < -90 ? 2 : 1
    return row * 5 + col
}

// MARK: - the signboards

/// The menu, as signboards hanging on strings above and to the left of the basket. One board per section
/// (the tabs swap them), a header board with her name, and a close button.
final class BoardsController {
    private var panel: NSPanel?
    private let model = BoardsModel()
    private weak var pet: PetController?
    var isShown: Bool { panel?.isVisible ?? false }
    /// Last time you did anything with the boards (for closing after an idle time).
    var lastActivity = Date()
    var frame: CGRect { panel?.frame ?? .zero }

    init(pet: PetController) { self.pet = pet }

    func assemble(beside basket: CGRect) {
        guard let pet else { return }
        if panel == nil {
            let p = KeyPanel(contentRect: CGRect(x: 0, y: 0, width: 380, height: 560),
                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = false
            p.level = .floating
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            p.contentViewController = NSHostingController(rootView: BoardsView(pet: pet, model: model,
                                                                               touched: { [weak self] in self?.lastActivity = Date() }))
            panel = p
        }
        guard let p = panel else { return }
        let s = NSScreen.main?.visibleFrame ?? .zero
        let w: CGFloat = 380, h: CGFloat = 560
        let x = max(s.minX + 8, basket.minX - w + 30)
        let y = min(max(s.minY + 8, basket.midY - 60), s.maxY - h)
        p.setFrame(CGRect(x: x, y: y, width: w, height: h), display: true)
        lastActivity = Date()
        model.assembled = false
        p.orderFrontRegardless()
        p.makeKey()
        DispatchQueue.main.async { self.model.assembled = true }          // and down they come
    }

    /// Up and away (the boards fly back up), then gone.
    func disassemble() {
        guard isShown else { return }
        model.assembled = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { [weak self] in
            if self?.model.assembled == false { self?.panel?.orderOut(nil) }
        }
    }

    /// (debug probe) what the boards look like right now.
    func snapshot(to url: URL) {
        guard let v = panel?.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        v.cacheDisplay(in: v.bounds, to: rep)
        if let png = rep.representation(using: .png, properties: [:]) { try? png.write(to: url) }
    }
    func show(_ s: MenuSection) { model.section = s }

    private final class KeyPanel: NSPanel { override var canBecomeKey: Bool { true } }
}

final class BoardsModel: ObservableObject {
    @Published var assembled = false
    @Published var section: MenuSection = .status
}

/// Board colours: the shop's.
enum Board {
    static let ink = Color(red: 0.23, green: 0.14, blue: 0.09)
    static let wood = Color(red: 0.93, green: 0.82, blue: 0.66)
    static let woodLight = Color(red: 0.98, green: 0.90, blue: 0.77)
    static let cream = Color(red: 1.0, green: 0.96, blue: 0.92)
    static let lilac = Color(red: 0.81, green: 0.78, blue: 0.93)
    static let pink = Color(red: 1.0, green: 0.72, blue: 0.65)
}

/// A plank: the rendered board if there is one, otherwise drawn (same ink and colours).
struct Plank: View {
    var light = false
    var body: some View {
        if let img = SpriteLibrary.shared?.propImage("board") {
            Image(nsImage: img).resizable(capInsets: EdgeInsets(top: 28, leading: 28, bottom: 28, trailing: 28), resizingMode: .stretch)
        } else {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(light ? Board.woodLight : Board.wood)
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Board.ink, lineWidth: 2.5))
                .overlay(alignment: .top) {
                    HStack { Nail(); Spacer(); Nail() }.padding(.horizontal, 14).padding(.top, 8)
                }
        }
    }
}

struct Nail: View {
    var body: some View { Circle().fill(Board.lilac).overlay(Circle().strokeBorder(Board.ink, lineWidth: 1.5)).frame(width: 8, height: 8) }
}

/// Strings from the top of the panel down to a board's nails.
struct Strings: View {
    var inset: CGFloat = 24
    var body: some View {
        GeometryReader { g in
            Path { p in
                p.move(to: CGPoint(x: inset, y: 0)); p.addLine(to: CGPoint(x: inset, y: g.size.height))
                p.move(to: CGPoint(x: g.size.width - inset, y: 0)); p.addLine(to: CGPoint(x: g.size.width - inset, y: g.size.height))
            }
            .stroke(Board.ink.opacity(0.8), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
        }
    }
}

/// Buttons on a board: little wooden pegs.
struct BoardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .foregroundStyle(Board.ink)
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(Capsule().fill(configuration.isPressed ? Board.pink : Board.cream))
            .overlay(Capsule().strokeBorder(Board.ink, lineWidth: 1.5))
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
    }
}

/// Where a section's controls are drawn (the popover, or a board): the toggles look the part.
private struct OnBoardKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues { var onBoard: Bool { get { self[OnBoardKey.self] } set { self[OnBoardKey.self] = newValue } } }

/// A toggle that's a system switch / checkbox / button in the popover, and a wooden one on a board.
struct KiciToggleStyle: ToggleStyle {
    enum Kind { case button, toggle, checkbox }
    let kind: Kind
    @Environment(\.onBoard) private var onBoard

    func makeBody(configuration: Configuration) -> some View {
        if onBoard {
            switch kind {
            case .button:
                Button { configuration.isOn.toggle() } label: { configuration.label }
                    .buttonStyle(BoardPegStyle(on: configuration.isOn))
            case .toggle, .checkbox:
                Button { configuration.isOn.toggle() } label: {
                    HStack(spacing: 6) {
                        ZStack {
                            Capsule().fill(configuration.isOn ? Board.lilac : Board.cream).frame(width: 26, height: 15)
                            Capsule().strokeBorder(Board.ink, lineWidth: 1.5).frame(width: 26, height: 15)
                            Image(systemName: "pawprint.fill").font(.system(size: 8)).foregroundStyle(Board.ink)
                                .offset(x: configuration.isOn ? 6 : -6)
                        }
                        configuration.label
                    }
                }
                .buttonStyle(.plain)
            }
        } else {
            switch kind {
            case .button: Toggle(configuration).toggleStyle(.button)
            case .toggle: Toggle(configuration).toggleStyle(.switch)
            case .checkbox: Toggle(configuration).toggleStyle(.checkbox)
            }
        }
    }
}

struct BoardPegStyle: ButtonStyle {
    let on: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .foregroundStyle(Board.ink)
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(Capsule().fill(on ? Board.lilac : (configuration.isPressed ? Board.pink : Board.cream)))
            .overlay(Capsule().strokeBorder(Board.ink, lineWidth: on ? 2.2 : 1.5))
    }
}

extension ToggleStyle where Self == KiciToggleStyle {
    static var kiciButton: KiciToggleStyle { KiciToggleStyle(kind: .button) }
    static var kiciSwitch: KiciToggleStyle { KiciToggleStyle(kind: .toggle) }
    static var kiciCheckbox: KiciToggleStyle { KiciToggleStyle(kind: .checkbox) }
}

struct BoardsView: View {
    @ObservedObject var pet: PetController
    @ObservedObject var model: BoardsModel
    let touched: () -> Void

    private func drop(_ i: Int) -> Animation { .spring(response: 0.5, dampingFraction: 0.62).delay(Double(i) * 0.08) }

    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            // the header board, on its strings
            Strings(inset: 30).frame(height: 18)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(pet.activeCat).font(.system(size: 20, weight: .heavy, design: .rounded))
                Text("age \(pet.mind.age) · \(pet.economy.fish) fish").font(.system(size: 12, design: .rounded)).opacity(0.75)
                Spacer()
                Button { pet.openBrain(); touched() } label: { Image(systemName: "brain") }.help("Her brain")
                Button { pet.toggleShop(); touched() } label: { Image(systemName: "bag") }.help("Junior's shop")
                Button { pet.closeBasketMenu(); touched() } label: { Image(systemName: "xmark") }.help("Close")
            }
            .padding(.horizontal, 18).padding(.top, 20).padding(.bottom, 12)
            .background(Plank())
            .rotationEffect(.degrees(model.assembled ? -1 : -14), anchor: .topTrailing)
            .offset(y: model.assembled ? 0 : -700)
            .animation(drop(0), value: model.assembled)

            // the tabs: small boards, two rows
            Strings(inset: 60).frame(height: 10)
            VStack(alignment: .trailing, spacing: 6) {
                ForEach([Array(MenuSection.allCases.prefix(4)), Array(MenuSection.allCases.dropFirst(4))], id: \.self) { row in
                    HStack(spacing: 6) {
                        ForEach(row, id: \.self) { s in
                            Button { model.section = s; touched() } label: { Text(s.rawValue) }
                                .buttonStyle(BoardPegStyle(on: model.section == s))
                                .offset(y: model.section == s ? 3 : 0)
                        }
                    }
                }
            }
            .padding(10)
            .background(Plank(light: true))
            .rotationEffect(.degrees(model.assembled ? 1 : 18), anchor: .top)
            .offset(y: model.assembled ? 0 : -700)
            .animation(drop(1), value: model.assembled)

            // the section's board
            Strings(inset: 40).frame(height: 10)
            ScrollView {
                MenuSectionView(pet: pet, section: model.section)
                    .environment(\.onBoard, true)
                    .buttonStyle(BoardButtonStyle())
                    .tint(Board.lilac)
                    .fontDesign(.rounded)
                    .foregroundStyle(Board.ink)
                    .padding(.horizontal, 18).padding(.top, 26).padding(.bottom, 18)
            }
            .frame(width: 340)
            .frame(maxHeight: 360)
            .fixedSize(horizontal: false, vertical: true)
            .background(Plank())
            .rotationEffect(.degrees(model.assembled ? 0 : -10), anchor: .top)
            .offset(y: model.assembled ? 0 : -700)
            .animation(drop(2), value: model.assembled)
            Spacer(minLength: 0)
        }
        .buttonStyle(BoardButtonStyle())
        .foregroundStyle(Board.ink)
        .environment(\.colorScheme, .light)
        .padding(.horizontal, 10)
        .frame(width: 380, height: 560, alignment: .topTrailing)
        .contentShape(Rectangle())
        .onHover { _ in touched() }
        .opacity(model.assembled ? 1 : 0.0001)
        .animation(.easeOut(duration: 0.25), value: model.assembled)
    }
}

extension SpriteLibrary {
    /// The library the app is using (for SwiftUI views that draw props).
    static weak var shared: SpriteLibrary?
    /// A prop as an image, at its size in points.
    func propImage(_ name: String) -> NSImage? {
        guard let (img, _) = prop(name) else { return nil }
        return NSImage(cgImage: img, size: CGSize(width: Double(img.width) / manifest.scale, height: Double(img.height) / manifest.scale))
    }
}
