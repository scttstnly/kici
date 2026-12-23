import AppKit
import QuartzCore

/// Silent feedback: hearts, sweat drops, smoke puffs, scribble clouds, vein marks, Zs and sparkles,
/// drawn as vector art in the same manga style as the sprites (flat pastel fill, dark-brown 2 pt ink).
enum ParticleKind: CaseIterable {
    case heart, sweat, smoke, scribble, vein, zzz, sparkle, exclaim, note, purr

    var size: CGSize {
        switch self {
        case .heart: return CGSize(width: 22, height: 20)
        case .sweat: return CGSize(width: 13, height: 18)
        case .smoke: return CGSize(width: 28, height: 22)
        case .scribble: return CGSize(width: 44, height: 30)
        case .vein: return CGSize(width: 24, height: 24)
        case .zzz: return CGSize(width: 16, height: 16)
        case .sparkle: return CGSize(width: 22, height: 22)
        case .exclaim: return CGSize(width: 12, height: 26)
        case .note: return CGSize(width: 16, height: 20)
        case .purr: return CGSize(width: 22, height: 14)
        }
    }

    var paletteKey: String {
        switch self {
        case .heart: return "heart"; case .sweat: return "sweat"; case .smoke: return "smoke"
        case .scribble: return "scribble"; case .vein: return "vein"; case .zzz: return "zzz"
        case .sparkle: return "sparkle"
        case .exclaim: return "exclaim"; case .note: return "note"; case .purr: return "purr"
        }
    }
}

final class ParticleArt {
    private var images: [ParticleKind: CGImage] = [:]
    let palette: Palette

    init(palette: Palette) {
        self.palette = palette
        for k in ParticleKind.allCases { images[k] = render(k) }
    }

    func image(_ k: ParticleKind) -> CGImage? { images[k] }
    /// The appearance changed: draw them all again.
    func rebuild() { for k in ParticleKind.allCases { images[k] = render(k) } }

    private func render(_ k: ParticleKind) -> CGImage? {
        let scale: CGFloat = 2
        let s = k.size
        guard let ctx = CGContext(data: nil, width: Int(s.width * scale), height: Int(s.height * scale),
                                  bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.scaleBy(x: scale, y: scale)
        ctx.setLineWidth(2)
        ctx.setLineJoin(.round)
        ctx.setLineCap(.round)
        let ink = palette.line.cgColor
        let fill = palette.particle(k.paletteKey).cgColor
        ctx.setStrokeColor(ink)
        ctx.setFillColor(fill)
        let r = CGRect(origin: .zero, size: s).insetBy(dx: 1.5, dy: 1.5)
        let p = CGMutablePath()
        switch k {
        case .heart:
            let w = r.width, h = r.height, x = r.minX, y = r.minY
            p.move(to: CGPoint(x: x + w / 2, y: y))
            p.addCurve(to: CGPoint(x: x, y: y + h * 0.68), control1: CGPoint(x: x + w * 0.3, y: y + h * 0.2),
                       control2: CGPoint(x: x, y: y + h * 0.4))
            p.addArc(center: CGPoint(x: x + w * 0.25, y: y + h * 0.7), radius: w * 0.25, startAngle: .pi,
                     endAngle: 0, clockwise: true)
            p.addArc(center: CGPoint(x: x + w * 0.75, y: y + h * 0.7), radius: w * 0.25, startAngle: .pi,
                     endAngle: 0, clockwise: true)
            p.addCurve(to: CGPoint(x: x + w / 2, y: y), control1: CGPoint(x: x + w, y: y + h * 0.4),
                       control2: CGPoint(x: x + w * 0.7, y: y + h * 0.2))
            p.closeSubpath()
            fillStroke(ctx, p)
            ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.9).cgColor)
            ctx.strokeEllipse(in: CGRect(x: x + w * 0.18, y: y + h * 0.62, width: 3, height: 3))
        case .sweat:
            let c = CGPoint(x: r.midX, y: r.minY + r.width / 2)
            p.addArc(center: c, radius: r.width / 2, startAngle: .pi * 0.15, endAngle: .pi * 0.85, clockwise: true)
            p.addLine(to: CGPoint(x: r.midX, y: r.maxY))
            p.closeSubpath()
            fillStroke(ctx, p)
        case .smoke:
            for (cx, cy, rr) in [(0.3, 0.42, 0.28), (0.62, 0.5, 0.33), (0.48, 0.28, 0.22)] {
                p.addEllipse(in: CGRect(x: r.minX + r.width * (cx - rr * 0.8), y: r.minY + r.height * (cy - rr),
                                        width: r.width * rr * 1.6, height: r.height * rr * 2))
            }
            ctx.addPath(p); ctx.fillPath()
            ctx.addPath(p); ctx.strokePath()
        case .scribble:
            // cloud outline, then a tangled scribble inside
            let cloud = CGMutablePath()
            for (cx, cy, rr) in [(0.25, 0.45, 0.22), (0.5, 0.6, 0.28), (0.75, 0.45, 0.22), (0.5, 0.32, 0.22)] {
                cloud.addEllipse(in: CGRect(x: r.minX + r.width * (cx - rr), y: r.minY + r.height * (cy - rr * 1.1),
                                            width: r.width * rr * 2, height: r.height * rr * 2.2))
            }
            ctx.setFillColor(NSColor(white: 0.97, alpha: 1).cgColor)
            ctx.addPath(cloud); ctx.fillPath()
            ctx.addPath(cloud); ctx.strokePath()
            ctx.setStrokeColor(fill)
            ctx.setLineWidth(1.5)
            let sc = CGMutablePath()
            sc.move(to: CGPoint(x: r.minX + r.width * 0.3, y: r.midY))
            for i in 0..<9 {
                let t = CGFloat(i) / 8
                let a = t * .pi * 6
                sc.addLine(to: CGPoint(x: r.minX + r.width * (0.3 + 0.4 * t) + cos(a) * 4,
                                       y: r.midY + sin(a) * 5))
            }
            ctx.addPath(sc); ctx.strokePath()
        case .vein:
            // four bulging brackets around the centre (manga anger mark), no outline: thick red strokes
            ctx.setStrokeColor(fill)
            ctx.setLineWidth(3.2)
            let c = CGPoint(x: r.midX, y: r.midY), o: CGFloat = 3.5, l: CGFloat = 7
            for (sx, sy) in [(1.0, 1.0), (-1.0, 1.0), (1.0, -1.0), (-1.0, -1.0)] {
                let q = CGMutablePath()
                q.move(to: CGPoint(x: c.x + o * sx, y: c.y + (o + l) * sy))
                q.addQuadCurve(to: CGPoint(x: c.x + (o + l) * sx, y: c.y + o * sy),
                               control: CGPoint(x: c.x + o * sx, y: c.y + o * sy))
                ctx.addPath(q)
            }
            ctx.strokePath()
        case .zzz:
            p.move(to: CGPoint(x: r.minX + 2, y: r.maxY - 2))
            p.addLine(to: CGPoint(x: r.maxX - 2, y: r.maxY - 2))
            p.addLine(to: CGPoint(x: r.minX + 2, y: r.minY + 2))
            p.addLine(to: CGPoint(x: r.maxX - 2, y: r.minY + 2))
            ctx.setStrokeColor(ink); ctx.setLineWidth(5)
            ctx.addPath(p); ctx.strokePath()
            ctx.setStrokeColor(fill); ctx.setLineWidth(2.4)
            ctx.addPath(p); ctx.strokePath()
        case .exclaim:
            // fat "!" : yellow bar + dot with ink outline
            let bar = CGPath(roundedRect: CGRect(x: r.midX - 3.5, y: r.minY + 8, width: 7, height: r.height - 9),
                             cornerWidth: 3.5, cornerHeight: 3.5, transform: nil)
            fillStroke(ctx, bar)
            fillStroke(ctx, CGPath(ellipseIn: CGRect(x: r.midX - 3.5, y: r.minY, width: 7, height: 6), transform: nil))
            return Appearance.shared.filtered(ctx.makeImage())
        case .note:
            // eighth note in ink
            ctx.setFillColor(ink)
            ctx.fillEllipse(in: CGRect(x: r.minX, y: r.minY, width: 8, height: 6.5))
            ctx.setLineWidth(2)
            ctx.move(to: CGPoint(x: r.minX + 7.5, y: r.minY + 3)); ctx.addLine(to: CGPoint(x: r.minX + 7.5, y: r.maxY))
            ctx.addLine(to: CGPoint(x: r.maxX, y: r.maxY - 5))
            ctx.strokePath()
            return ctx.makeImage()
        case .purr:
            // three short wavy vibration lines
            ctx.setStrokeColor(fill); ctx.setLineWidth(2)
            for i in 0..<3 {
                let y = r.minY + 2 + CGFloat(i) * 4.5
                ctx.move(to: CGPoint(x: r.minX, y: y))
                ctx.addCurve(to: CGPoint(x: r.maxX, y: y), control1: CGPoint(x: r.midX - 3, y: y + 3),
                             control2: CGPoint(x: r.midX + 3, y: y - 3))
            }
            ctx.strokePath()
            return ctx.makeImage()
        case .sparkle:
            let c = CGPoint(x: r.midX, y: r.midY), R = r.width / 2, q = R * 0.28
            for i in 0..<8 {
                let a = CGFloat(i) * .pi / 4
                let rad = i % 2 == 0 ? R : q
                let pt = CGPoint(x: c.x + cos(a) * rad, y: c.y + sin(a) * rad)
                if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
            }
            p.closeSubpath()
            ctx.setLineWidth(1.25)
            fillStroke(ctx, p)
        }
        return ctx.makeImage()
    }

    private func fillStroke(_ ctx: CGContext, _ p: CGPath) {
        ctx.addPath(p); ctx.fillPath()
        ctx.addPath(p); ctx.strokePath()
    }
}

/// Spawns short-lived particle layers into a host layer.
final class ParticleEmitter {
    let art: ParticleArt
    weak var host: CALayer?

    init(art: ParticleArt, host: CALayer) { self.art = art; self.host = host }

    func emit(_ k: ParticleKind, at p: CGPoint, rise: CGFloat = 30, drift: CGFloat = 0,
              duration: CFTimeInterval = 1.2, startScale: CGFloat = 0.6, endScale: CGFloat = 1.0,
              hold: Bool = false) {
        guard let host, let img = art.image(k) else { return }
        let l = CALayer()
        l.contents = img
        l.contentsScale = 2
        l.bounds = CGRect(origin: .zero, size: k.size)
        l.position = p
        l.opacity = 0
        host.addSublayer(l)

        let move = CABasicAnimation(keyPath: "position")
        move.fromValue = NSValue(point: p)
        move.toValue = NSValue(point: CGPoint(x: p.x + drift, y: p.y + rise))
        let scale = CAKeyframeAnimation(keyPath: "transform.scale")
        scale.values = [startScale, endScale * 1.15, endScale]
        scale.keyTimes = [0, 0.2, 1]
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = hold ? [0, 1, 1, 0] : [0, 1, 0.9, 0]
        fade.keyTimes = hold ? [0, 0.1, 0.8, 1] : [0, 0.15, 0.6, 1]
        let g = CAAnimationGroup()
        g.animations = [move, scale, fade]
        g.duration = duration
        g.timingFunction = CAMediaTimingFunction(name: .easeOut)
        g.isRemovedOnCompletion = false
        g.fillMode = .forwards
        CATransaction.begin()
        CATransaction.setCompletionBlock { l.removeFromSuperlayer() }
        l.add(g, forKey: "life")
        CATransaction.commit()
    }

    /// A word floating up: a little speech bubble ("mrrp?"), or a bare letter (the keyboard walk).
    func emitText(_ text: String, at p: CGPoint, bubble: Bool = true, rise: CGFloat = 24, drift: CGFloat = 0,
                  duration: CFTimeInterval = 1.4, size: CGFloat = 13) {
        guard let host else { return }
        let f = NSFont.systemFont(ofSize: size, weight: .heavy)
        let font = f.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? f
        let ink = NSColor(red: 0.23, green: 0.14, blue: 0.09, alpha: 1)
        let str = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: ink])
        let z = str.size()
        let w = ceil(z.width) + (bubble ? 16 : 2), h = ceil(z.height) + (bubble ? 8 : 2)
        let scale: CGFloat = 2
        guard let ctx = CGContext(data: nil, width: Int(w * scale), height: Int(h * scale), bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.scaleBy(x: scale, y: scale)
        if bubble {
            let r = CGRect(x: 1, y: 1, width: w - 2, height: h - 2)
            let path = CGPath(roundedRect: r, cornerWidth: h / 2 - 1, cornerHeight: h / 2 - 1, transform: nil)
            ctx.setFillColor(NSColor(red: 1, green: 0.97, blue: 0.93, alpha: 1).cgColor); ctx.addPath(path); ctx.fillPath()
            ctx.setStrokeColor(ink.cgColor); ctx.setLineWidth(1.5); ctx.addPath(path); ctx.strokePath()
        }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        str.draw(at: CGPoint(x: (w - z.width) / 2, y: (h - z.height) / 2))
        NSGraphicsContext.restoreGraphicsState()
        guard let img = Appearance.shared.filtered(ctx.makeImage()) else { return }
        let l = CALayer()
        l.contents = img; l.contentsScale = scale
        l.bounds = CGRect(x: 0, y: 0, width: w, height: h)
        l.position = p; l.opacity = 0
        host.addSublayer(l)
        let move = CABasicAnimation(keyPath: "position")
        move.fromValue = NSValue(point: p); move.toValue = NSValue(point: CGPoint(x: p.x + drift, y: p.y + rise))
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0, 1, 1, 0]; fade.keyTimes = [0, 0.12, 0.75, 1]
        let g = CAAnimationGroup()
        g.animations = [move, fade]; g.duration = duration
        g.timingFunction = CAMediaTimingFunction(name: .easeOut)
        g.isRemovedOnCompletion = false; g.fillMode = .forwards
        CATransaction.begin(); CATransaction.setCompletionBlock { l.removeFromSuperlayer() }
        l.add(g, forKey: "life"); CATransaction.commit()
    }
}
