// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FocusGlow",
    platforms: [
        .macOS(.v13)
    ],
    targets: [
        .executableTarget(
            name: "FocusGlow",
            path: "Sources/DockHighlight",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
