import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Only active when KICI_DEBUG_DIR is set (e.g. `open --env KICI_DEBUG_DIR=/tmp/kici build/kici.app`).
/// Writes state.jsonl at 2 Hz, snapshot.png (the pet's own layers; no screen-recording permission needed)
/// and executes one-line commands dropped into DIR/cmd: "feed full|half", "pet", "scoop", "snap".
final class DebugProbe {
    let dir: URL
    private var handle: FileHandle?

    init?() {
        guard let p = ProcessInfo.processInfo.environment["KICI_DEBUG_DIR"] else { return nil }
        dir = URL(fileURLWithPath: p)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let log = dir.appendingPathComponent("state.jsonl")
        FileManager.default.createFile(atPath: log.path, contents: nil)
        handle = try? FileHandle(forWritingTo: log)
    }

    func log(_ fields: [String: Any]) {
        guard let d = try? JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys]) else { return }
        handle?.write(d + Data("\n".utf8))
    }

    func takeCommands() -> [String] {
        let f = dir.appendingPathComponent("cmd")
        guard let s = try? String(contentsOf: f, encoding: .utf8) else { return [] }
        try? FileManager.default.removeItem(at: f)
        return s.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    func snapshot(_ layer: CALayer, name: String = "snapshot.png") {
        let scale: CGFloat = 2
        let size = layer.bounds.size
        guard let ctx = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale),
                                  bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.setFillColor(NSColor(srgbRed: 0.85, green: 0.88, blue: 0.92, alpha: 1).cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: size.width * scale, height: size.height * scale))
        ctx.scaleBy(x: scale, y: scale)
        layer.presentation()?.render(in: ctx) ?? layer.render(in: ctx)
        guard let img = ctx.makeImage(),
              let dest = CGImageDestinationCreateWithURL(dir.appendingPathComponent(name) as CFURL,
                                                         UTType.png.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(dest, img, nil)
        CGImageDestinationFinalize(dest)
    }
}
