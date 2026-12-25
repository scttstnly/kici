import AppKit
import simd
import ImageIO
import KiciCore

/// One animation strip, decoded once into a bitmap we keep for both drawing and alpha hit-testing.
final class SpriteSheet {
    let image: CGImage
    let frames: Int
    let framePx: Int
    let anchor: CGPoint          // fractions from bottom-left of a frame
    let loop: Bool
    /// Where hats and collars go, frame by frame (px from the frame's bottom-left; degrees).
    let head: [CGPoint]?
    let angle: [Double]?
    let neck: [CGPoint]?
    private let ctx: CGContext
    private let bytes: UnsafePointer<UInt8>
    private let bytesPerRow: Int

    /// `recolour`: swap the guest strips' two fur colours for another coat (see SpriteLibrary.sheet).
    init?(url: URL, anim: SpriteManifest.Anim, framePx: Int, recolour: Recolour? = nil) {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let raw = CGImageSourceCreateImageAtIndex(src, 0, nil),
              let ctx = CGContext(data: nil, width: raw.width, height: raw.height, bitsPerComponent: 8,
                                  bytesPerRow: raw.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(raw, in: CGRect(x: 0, y: 0, width: raw.width, height: raw.height))
        if let r = recolour, let d = ctx.data { r.apply(d.assumingMemoryBound(to: UInt8.self), count: raw.width * raw.height) }
        if let f = Appearance.shared.pixelFilter, let d = ctx.data { f(d.assumingMemoryBound(to: UInt8.self), raw.width * raw.height) }
        guard let img = ctx.makeImage(), let data = ctx.data else { return nil }
        self.ctx = ctx
        self.image = img
        self.bytes = UnsafePointer(data.assumingMemoryBound(to: UInt8.self))
        self.bytesPerRow = ctx.bytesPerRow
        self.frames = anim.frames
        self.framePx = framePx
        self.anchor = CGPoint(x: anim.anchor[0], y: anim.anchor[1])
        self.loop = anim.loop
        self.head = anim.head?.map { CGPoint(x: $0[0], y: $0[1]) }
        self.angle = anim.angle
        self.neck = anim.neck?.map { CGPoint(x: $0[0], y: $0[1]) }
    }

    /// Unit-space rect of frame `i` (sheets are a single row).
    func contentsRect(_ i: Int) -> CGRect {
        CGRect(x: Double(i) / Double(frames), y: 0, width: 1.0 / Double(frames), height: 1)
    }

    /// Alpha (0-255) at a point in frame-unit coords (0...1, origin bottom-left).
    func alpha(frame i: Int, u: Double, v: Double) -> UInt8 {
        guard (0..<1).contains(u), (0..<1).contains(v) else { return 0 }
        let x = i * framePx + Int(u * Double(framePx))
        let yFromTop = Int((1 - v) * Double(framePx))      // bitmap context memory is top row first
        guard x >= 0, x < image.width, yFromTop >= 0, yFromTop < image.height else { return 0 }
        return bytes[yFromTop * bytesPerRow + x * 4 + 3]
    }
}

/// A coat swap for the guest cats. The strips are cel-shaded: every fur pixel is one of two flat colours,
/// or a blend of one of them with the ink line (or with each other) at an antialiased edge. So each pixel
/// is projected onto those three colour segments; one that lies on a segment is moved to the same point on
/// the matching segment of the new coat. Everything else (muzzle, eyes, blush, nose) is left alone.
struct Recolour {
    /// Each region: its key pair as rendered (light, shadow) and the pair it becomes.
    struct Pair { let fromLight, fromShadow, toLight, toShadow: SIMD3<Float> }
    let pairs: [Pair]
    let ink: SIMD3<Float>
    /// How far (in 8-bit colour units) a pixel may sit from a fur segment and still count as fur. kici's own
    /// cream fur is close to her muzzle colour, so her strips need a tighter fit than the guests' do.
    var tolerance: Float = 22

    init?(from: [String], to: [String], ink: String, tolerance: Float = 22) {
        self.init(maps: [(from, to)], ink: ink, tolerance: tolerance)
    }

    /// Several regions at once (base coat, markings, white patches).
    init?(maps: [([String], [String])], ink: String, tolerance: Float = 22) {
        self.tolerance = tolerance
        guard let i = Recolour.rgb(ink) else { return nil }
        var ps: [Pair] = []
        for (from, to) in maps {
            guard from.count == 2, to.count == 2, let a = Recolour.rgb(from[0]), let b = Recolour.rgb(from[1]),
                  let c = Recolour.rgb(to[0]), let d = Recolour.rgb(to[1]) else { continue }
            ps.append(Pair(fromLight: a, fromShadow: b, toLight: c, toShadow: d))
        }
        guard !ps.isEmpty else { return nil }
        pairs = ps; self.ink = i
    }

    static func rgb(_ hex: String) -> SIMD3<Float>? {
        guard hex.hasPrefix("#"), hex.count == 7, let v = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        return SIMD3(Float((v >> 16) & 255), Float((v >> 8) & 255), Float(v & 255))
    }

    /// Premultiplied RGBA8, in place.
    func apply(_ px: UnsafeMutablePointer<UInt8>, count: Int) {
        // per pair: ink↔light, ink↔shadow (k % 3 < 2: the outline end is left alone), shadow↔light
        let segs: [(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)] = pairs.flatMap { p in
            [(ink, p.fromLight, ink, p.toLight), (ink, p.fromShadow, ink, p.toShadow), (p.fromShadow, p.fromLight, p.toShadow, p.toLight)]
        }
        let dirs = segs.map { ($0.1 - $0.0, simd_length_squared($0.1 - $0.0)) }
        for i in 0..<count {
            let o = i * 4
            let a = Float(px[o + 3])
            if a < 8 { continue }
            let p = SIMD3(Float(px[o]), Float(px[o + 1]), Float(px[o + 2])) * (255 / a)
            var best: Float = tolerance * tolerance, out: SIMD3<Float>?
            for (k, s) in segs.enumerated() {
                let (d, l2) = dirs[k]
                let t = max(0, min(1, simd_dot(p - s.0, d) / l2))
                // near the ink end it's just the outline: leave it
                if k % 3 < 2 && t < 0.12 { continue }
                let r = simd_length_squared(p - (s.0 + d * t))
                if r < best { best = r; out = s.2 + (s.3 - s.2) * t }
            }
            if let c = out {
                let q = c * (a / 255)
                px[o] = UInt8(max(0, min(255, q.x))); px[o + 1] = UInt8(max(0, min(255, q.y))); px[o + 2] = UInt8(max(0, min(255, q.z)))
            }
        }
    }
}

/// Loads sprites.json and the strips it names; keeps a small LRU of decoded sheets.
final class SpriteLibrary {
    let manifest: SpriteManifest
    let dir: URL
    let palette: Palette
    private var cache: [String: SpriteSheet] = [:]
    private var order: [String] = []
    private let capacity = 28
    /// The fur colours of the guest ("visitor") strips as rendered: what a coat swap replaces.
    static let guestFur = ["#CDD2DC", "#9EA6B6"]
    /// kici's own fur: her strips (all ages and weights) are recoloured from this to play as another cat.
    static let kiciFur = ["#FFF0DB", "#F3C49E"]
    /// The guest looks' marking and white-patch key colours (art/palette.json guestMark, guestWhite).
    var guestMark: [String] { palette.pair("guestMark") ?? ["#8E5CC9", "#6A3FA0"] }
    var guestWhite: [String] { palette.pair("guestWhite") ?? ["#6FE3C8", "#3FB59A"] }

    /// A guest cat's strip: their look at their age (kitten "kit", senior "old"), recoloured to their coat.
    /// Falls back to the solid look, then to the adult, then to kici's own strips recoloured, so a cat always
    /// has something to show while art is missing.
    func guestSheet(_ anim: String, guest g: GuestCat, age: Mind.Stage) -> SpriteSheet? {
        let suffix = age == .kitten ? "kit" : age == .senior ? "old" : ""
        let maps: [([String], [String])] = [(SpriteLibrary.guestFur, g.coat), (guestMark, g.marks ?? g.coat), (guestWhite, g.white)]
        // the right age matters more than the right pattern: an adult strip on a kitten would be twice her size
        let order = suffix.isEmpty ? [g.look, "visitor"] : [g.look + suffix, "visitor" + suffix]
        for v in order where manifest.anims["\(anim)_\(v)"] != nil {
            return sheet(anim, variant: v, recolour: (g.name, maps, 22))
        }
        let own = age == .kitten ? "kitten" : age == .senior ? "senior" : "normal"
        return sheet(anim, variant: own, recolour: (g.name, [(SpriteLibrary.kiciFur, g.coat)], 11))
    }

    init?(dir: URL) {
        guard let data = try? Data(contentsOf: dir.appendingPathComponent("sprites.json")),
              let m = try? JSONDecoder().decode(SpriteManifest.self, from: data) else { return nil }
        self.manifest = m
        self.dir = dir
        self.palette = Palette(url: dir.appendingPathComponent("palette.json"))
    }

    /// Bundled Resources/Sprites, then $KICI_SPRITES, then the repo copy (for `swift run`).
    static func locate() -> URL? {
        var candidates: [URL] = []
        if let r = Bundle.main.resourceURL { candidates.append(r.appendingPathComponent("Sprites")) }
        if let e = ProcessInfo.processInfo.environment["KICI_SPRITES"] { candidates.append(URL(fileURLWithPath: e)) }
        candidates.append(URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/Sprites"))
        return candidates.first { FileManager.default.fileExists(atPath: $0.appendingPathComponent("sprites.json").path) }
    }

    var pointSize: CGFloat { CGFloat(Double(manifest.frameSize) / manifest.scale) }

    /// `recolour`: (a name to cache under, [(key pair, new pair)], tolerance) swaps colours as the strip loads.
    func sheet(_ anim: String, variant: String, recolour spec: (key: String, maps: [([String], [String])], tolerance: Float)? = nil)
        -> SpriteSheet? {
        // (a sick kitten or senior without her own strip shows as the grown-up sick look)
        let sickFallback = variant.hasPrefix("sick") && manifest.anims["\(anim)_sick"] != nil ? "\(anim)_sick" : nil
        let name = manifest.anims["\(anim)_\(variant)"] != nil ? "\(anim)_\(variant)"
            : sickFallback ?? (manifest.anims[anim] != nil ? anim : "\(anim)_normal")
        // (an animation whose art isn't in yet shows as her plain sit rather than freezing on the last frame)
        if manifest.anims[name] == nil && anim != "sit" {
            let near = ["climbup": "climb"][anim] ?? "sit"                    // (its nearest cousin, if there is one)
            return sheet(near, variant: variant, recolour: spec)
        }
        let key = spec.map { "\(name)#\($0.key)" } ?? name
        if let s = cache[key] {
            order.removeAll { $0 == key }; order.append(key)
            return s
        }
        let recolour = spec.flatMap { s -> Recolour? in
            name.hasSuffix("_sick") ? nil : Recolour(maps: s.maps, ink: "#3A2318", tolerance: s.tolerance)   // sick fur stays
        }
        guard let a = manifest.anims[name],
              let s = SpriteSheet(url: dir.appendingPathComponent(a.file), anim: a,
                                  framePx: a.frameSize ?? manifest.frameSize, recolour: recolour)
        else { return nil }
        cache[key] = s
        order.append(key)
        if order.count > capacity { cache.removeValue(forKey: order.removeFirst()) }
        return s
    }

    func prop(_ name: String) -> (CGImage, SpriteManifest.Anim)? {
        guard let a = manifest.props[name],
              let src = CGImageSourceCreateWithURL(dir.appendingPathComponent(a.file) as CFURL, nil),
              let raw = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        guard let f = Appearance.shared.pixelFilter,
              let ctx = CGContext(data: nil, width: raw.width, height: raw.height, bitsPerComponent: 8, bytesPerRow: raw.width * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return (raw, a) }
        ctx.draw(raw, in: CGRect(x: 0, y: 0, width: raw.width, height: raw.height))
        if let d = ctx.data { f(d.assumingMemoryBound(to: UInt8.self), raw.width * raw.height) }
        return (ctx.makeImage() ?? raw, a)
    }

    /// Appearance changed: decoded strips are thrown away and re-made as they're next needed.
    func flush() { cache = [:]; order = [] }
}

/// Colours from art/palette.json, shared with the Blender renders.
struct Palette {
    private var particles: [String: String] = [:]
    private var pairs: [String: [String]] = [:]
    var line = NSColor(srgbRed: 0.23, green: 0.14, blue: 0.09, alpha: 1)

    init(url: URL) {
        guard let d = try? Data(contentsOf: url),
              let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return }
        if let l = j["line"] as? String, let c = Palette.color(l) { line = c }
        particles = j["particles"] as? [String: String] ?? [:]
        for (k, v) in j { if let p = v as? [String], p.count == 2 { pairs[k] = p } }
    }

    /// A two-tone [light, shadow] entry (e.g. "guestMark").
    func pair(_ name: String) -> [String]? { pairs[name] }

    func particle(_ name: String) -> NSColor {
        particles[name].flatMap(Palette.color) ?? .systemPink
    }

    static func color(_ hex: String) -> NSColor? {
        var s = hex; if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        return NSColor(srgbRed: CGFloat((v >> 16) & 0xff) / 255, green: CGFloat((v >> 8) & 0xff) / 255,
                       blue: CGFloat(v & 0xff) / 255, alpha: 1)
    }
}
