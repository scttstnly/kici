import AppKit
import SwiftUI

/// While a toy is in hand (laser pointer, brush): a small floating button at the top centre of the
/// screen that puts it away and gives the normal pointer back. Icon-only for now.
final class ToyButton {
    private let panel: OverlayPanel
    private let host: NSHostingView<Pill>
    private let size = CGSize(width: 84, height: 40)

    init(onPutAway: @escaping () -> Void) {
        panel = OverlayPanel(size: size)
        panel.isChrome = true
        panel.ignoresMouseEvents = false
        panel.level = .statusBar              // above kici, her props and the laser's click catcher
        host = NSHostingView(rootView: Pill(symbol: "smallcircle.filled.circle", action: onPutAway))
        host.frame = CGRect(origin: .zero, size: size)
        panel.contentView = host
    }

    func show(symbol: String) {
        host.rootView = Pill(symbol: symbol, action: host.rootView.action)
        if let f = NSScreen.main?.visibleFrame {
            panel.setFrameOrigin(CGPoint(x: (f.midX - size.width / 2).rounded(), y: f.maxY - size.height - 8))
        }
        panel.orderFrontRegardless()
    }
    func hide() { panel.orderOut(nil) }
    var isShown: Bool { panel.isVisible }

    /// Debug probe: render the button to a PNG.
    func snapshot(to url: URL) {
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    struct Pill: View {
        let symbol: String
        let action: () -> Void
        var body: some View {
            Button(action: action) {
                HStack(spacing: 8) {
                    Image(systemName: symbol)
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .font(.system(size: 15, weight: .semibold))
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(.regularMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(.separator))
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
