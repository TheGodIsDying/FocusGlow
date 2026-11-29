// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FocusGlow",
    platforms: [
        .macOS(.v13)
    ],
    dependencies: [.package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1")],
    targets: [
        .executableTarget(
            name: "FocusGlow",
            dependencies: [.product(name: "Sparkle", package: "Sparkle")],
            path: "Sources/DockHighlight",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
