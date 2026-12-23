import Foundation

/// Written by art/pack_sheets.py next to the sprite sheets.
public struct SpriteManifest: Codable, Sendable {
    public struct Anim: Codable, Sendable {
        public var file: String
        public var frames: Int
        public var cols: Int
        public var loop: Bool
        /// Anchor in the frame, as fractions from the bottom-left. Ground anims: paws centre.
        /// Climb: the wall line (x) at mid-body height (y).
        public var anchor: [Double]
        /// dangle only: scruff-to-paws distance (pt), used to put her down where she hung.
        public var dropPt: Double?
        /// Frame size in px when it differs from the manifest default (the mice are 128).
        public var frameSize: Int?
        /// Props that she sits in (the box): height of the front rim above the ground, in points.
        public var rimPt: Double?
        /// Rev 19 (for hats and collars): per frame, the top of her head and her neck (px in the frame,
        /// from the bottom-left) and her head's tilt (degrees).
        public var head: [[Double]]?
        public var angle: [Double]?
        public var neck: [[Double]]?
    }
    /// The shop kiosk: separate piece images that share one frame, listed back to front ("keeper" marks
    /// where the shopkeeper goes), and where the counter top is.
    public struct Kiosk: Codable, Sendable {
        public var frameSize: Int
        public var anchor: [Double]
        public var layers: [String]
        public var counterTopPt: Double
        public var widthPt: Double
        public var heightPt: Double
        public var keeperXPt: Double
    }
    public var kiosk: Kiosk?
    public var frameSize: Int      // px
    public var scale: Double       // px per pt
    public var fps: Double
    public var anims: [String: Anim]
    public var props: [String: Anim]

    public func anim(_ name: String, variant: String) -> Anim? {
        anims["\(name)_\(variant)"] ?? anims["\(name)_normal"]
    }
}
