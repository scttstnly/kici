import AppKit
import KiciCore

/// The photo booth: her current pose in a little instant-photo card with her name, the date and what she
/// was up to. Saved to ~/Pictures/kici (and, when you take it yourself, copied to the clipboard).
enum PhotoBooth {
    static var folder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Pictures/kici", isDirectory: true)
    }

    /// `frame` is her current sprite frame (whole, square). Returns where it was saved.
    @discardableResult
    static func take(frame: CGImage, facingRight: Bool, name: String, age: String, notes: [String], doing: String, night: Bool,
                     palette: (fur: NSColor, ink: NSColor), toClipboard: Bool) -> URL? {
        let W = 600, H = 800
        guard let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let card = CGRect(x: 14, y: 14, width: W - 28, height: H - 28)
        // the card, with a soft shadow
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 14, color: NSColor.black.withAlphaComponent(0.22).cgColor)
        ctx.addPath(CGPath(roundedRect: card, cornerWidth: 18, cornerHeight: 18, transform: nil))
        ctx.setFillColor(NSColor(red: 1.0, green: 0.976, blue: 0.94, alpha: 1).cgColor)
        ctx.fillPath()
        ctx.restoreGState()
        // the picture: a sky, a floor line
        let pic = CGRect(x: card.minX + 30, y: card.minY + 230, width: card.width - 60, height: card.height - 260)
        ctx.saveGState()
        ctx.addPath(CGPath(roundedRect: pic, cornerWidth: 8, cornerHeight: 8, transform: nil))
        ctx.clip()
        let sky: [CGColor] = night
            ? [NSColor(red: 0.42, green: 0.36, blue: 0.56, alpha: 1).cgColor, NSColor(red: 0.23, green: 0.25, blue: 0.42, alpha: 1).cgColor]
            : [NSColor(red: 1.0, green: 0.91, blue: 0.84, alpha: 1).cgColor, NSColor(red: 0.81, green: 0.90, blue: 1.0, alpha: 1).cgColor]
        if let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: sky as CFArray, locations: [0, 1]) {
            ctx.drawLinearGradient(g, start: CGPoint(x: pic.midX, y: pic.minY), end: CGPoint(x: pic.midX, y: pic.maxY), options: [])
        }
        let floorY = pic.minY + 70
        ctx.setFillColor((night ? NSColor(red: 0.30, green: 0.27, blue: 0.40, alpha: 1)
                                : NSColor(red: 0.96, green: 0.86, blue: 0.78, alpha: 1)).cgColor)
        ctx.fill(CGRect(x: pic.minX, y: pic.minY, width: pic.width, height: 70))
        // her, standing on the floor line
        let side = min(pic.width, pic.height) * 0.92
        var dest = CGRect(x: pic.midX - side / 2, y: floorY - side * 0.08, width: side, height: side)
        if !facingRight {
            ctx.translateBy(x: pic.midX * 2, y: 0); ctx.scaleBy(x: -1, y: 1)
            dest.origin.x = pic.midX - side / 2
        }
        ctx.interpolationQuality = .high
        ctx.draw(frame, in: dest)
        ctx.restoreGState()
        ctx.setStrokeColor(palette.ink.withAlphaComponent(0.25).cgColor)
        ctx.setLineWidth(2)
        ctx.addPath(CGPath(roundedRect: pic, cornerWidth: 8, cornerHeight: 8, transform: nil))
        ctx.strokePath()
        // the caption
        let date = DateFormatter.localizedString(from: Date(), dateStyle: .medium, timeStyle: .none)
        func rounded(_ size: CGFloat, _ w: NSFont.Weight) -> NSFont {
            let f = NSFont.systemFont(ofSize: size, weight: w)
            return f.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? f
        }
        let ns = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ns
        let ink = palette.ink
        let nameAttrs: [NSAttributedString.Key: Any] = [.font: rounded(40, .heavy), .foregroundColor: ink]
        (name as NSString).draw(at: CGPoint(x: card.minX + 34, y: card.minY + 168), withAttributes: nameAttrs)
        let nameW = (name as NSString).size(withAttributes: nameAttrs).width
        (age as NSString).draw(at: CGPoint(x: card.minX + 34 + nameW + 14, y: card.minY + 178),
                               withAttributes: [.font: rounded(22, .bold), .foregroundColor: ink.withAlphaComponent(0.75)])
        for (i, note) in notes.prefix(2).enumerated() {
            ("✦ " + note as NSString).draw(at: CGPoint(x: card.minX + 38, y: card.minY + 128 - CGFloat(i) * 32),
                                           withAttributes: [.font: rounded(22, .medium), .foregroundColor: ink])
        }
        ("\(doing) · \(date)" as NSString).draw(at: CGPoint(x: card.minX + 36, y: card.minY + 40),
                                               withAttributes: [.font: rounded(19, .medium), .foregroundColor: ink.withAlphaComponent(0.6)])
        NSGraphicsContext.restoreGraphicsState()
        guard let img = ctx.makeImage() else { return nil }
        let rep = NSBitmapImageRep(cgImage: img)
        guard let png = rep.representation(using: .png, properties: [:]) else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let stamp = { () -> String in let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH.mm.ss"; return f.string(from: Date()) }()
        let url = folder.appendingPathComponent("\(name) \(stamp).png")
        do { try png.write(to: url) } catch { return nil }
        if toClipboard {
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.writeObjects([NSImage(cgImage: img, size: CGSize(width: W / 2, height: H / 2))])
        }
        return url
    }

    /// What she's up to, for the caption.
    static func caption(anim: String, state: PetState) -> String {
        switch anim {
        case "nap", "oneeye", "dream", "sunbathe", "sprawl": return "napping"
        case "run", "zoom": return "on the move"
        case "leap", "fall": return "mid-pounce"
        case "groom": return "grooming"
        case "eat": return "at dinner"
        case "highfive": return "high five!"
        case "spin": return "showing off"
        case "scrollwatch": return "watching you scroll"
        case "hiss": return "meeting the mirror"
        case "glare": return "not amused"
        case "sit", "wrapsit": return "sitting pretty"
        default: return state == .napping ? "napping" : "being herself"
        }
    }
}
