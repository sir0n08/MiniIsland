// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "MiniIsland",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "MiniIsland",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("IOBluetooth"),
                .linkedFramework("CoreAudio"),
            ]
        )
    ],
    swiftLanguageModes: [.v5]
)
