import AppKit
import ImageIO
import KiciCore

/// One animation strip, decoded once into a bitmap we keep for both drawing and alpha hit-testing.
final class SpriteSheet {
    let image: CGImage
    let frames: Int
    let framePx: Int
    let anchor: CGPoint          // fractions from bottom-left of a frame
    let loop: Bool
    private let ctx: CGContext
    private let bytes: UnsafePointer<UInt8>
    private let bytesPerRow: Int

    init?(url: URL, anim: SpriteManifest.Anim, framePx: Int) {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let raw = CGImageSourceCreateImageAtIndex(src, 0, nil),
              let ctx = CGContext(data: nil, width: raw.width, height: raw.height, bitsPerComponent: 8,
                                  bytesPerRow: raw.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(raw, in: CGRect(x: 0, y: 0, width: raw.width, height: raw.height))
        guard let img = ctx.makeImage(), let data = ctx.data else { return nil }
        self.ctx = ctx
        self.image = img
        self.bytes = UnsafePointer(data.assumingMemoryBound(to: UInt8.self))
        self.bytesPerRow = ctx.bytesPerRow
        self.frames = anim.frames
        self.framePx = framePx
        self.anchor = CGPoint(x: anim.anchor[0], y: anim.anchor[1])
        self.loop = anim.loop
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

/// Loads sprites.json and the strips it names; keeps a small LRU of decoded sheets.
final class SpriteLibrary {
    let manifest: SpriteManifest
    let dir: URL
    let palette: Palette
    private var cache: [String: SpriteSheet] = [:]
    private var order: [String] = []
    private let capacity = 12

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

    func sheet(_ anim: String, variant: String) -> SpriteSheet? {
        let key = manifest.anims["\(anim)_\(variant)"] != nil ? "\(anim)_\(variant)"
            : manifest.anims[anim] != nil ? anim : "\(anim)_normal"
        if let s = cache[key] {
            order.removeAll { $0 == key }; order.append(key)
            return s
        }
        guard let a = manifest.anims[key],
              let s = SpriteSheet(url: dir.appendingPathComponent(a.file), anim: a,
                                  framePx: a.frameSize ?? manifest.frameSize)
        else { return nil }
        cache[key] = s
        order.append(key)
        if order.count > capacity { cache.removeValue(forKey: order.removeFirst()) }
        return s
    }

    func prop(_ name: String) -> (CGImage, SpriteManifest.Anim)? {
        guard let a = manifest.props[name],
              let src = CGImageSourceCreateWithURL(dir.appendingPathComponent(a.file) as CFURL, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        return (img, a)
    }
}

/// Colours from art/palette.json, shared with the Blender renders.
struct Palette {
    private var particles: [String: String] = [:]
    var line = NSColor(srgbRed: 0.23, green: 0.14, blue: 0.09, alpha: 1)

    init(url: URL) {
        guard let d = try? Data(contentsOf: url),
              let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return }
        if let l = j["line"] as? String, let c = Palette.color(l) { line = c }
        particles = j["particles"] as? [String: String] ?? [:]
    }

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
