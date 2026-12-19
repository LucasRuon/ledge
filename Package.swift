// swift-tools-version:6.2
import PackageDescription

let package = Package(
    name: "Ledge",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(
            name: "Ledge",
            path: "Sources/Ledge",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        // "Share › Ledge". scripts/build.sh puts it in Ledge.app/Contents/PlugIns/LedgeShare.appex.
        .executableTarget(
            name: "LedgeShare",
            path: "Sources/LedgeShare",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
