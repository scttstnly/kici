// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "kici",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "kici", targets: ["kici"]),
    ],
    targets: [
        // Pure logic: metrics rules, petting, movement brain, sprite manifest, persistence. No AppKit.
        .target(name: "KiciCore", swiftSettings: [.swiftLanguageMode(.v5)]),
        // The app: overlay panel, sprite renderer, particles, window tracking, menu bar.
        .executableTarget(name: "kici", dependencies: ["KiciCore"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "KiciCoreTests", dependencies: ["KiciCore"], swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
