// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MenuBarPulse",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "MenuBarPulse", targets: ["MenuBarPulse"])
    ],
    targets: [
        .executableTarget(
            name: "MenuBarPulse",
            path: "Sources/MenuBarPulse"
        ),
        .testTarget(name: "MenuBarPulseTests", dependencies: ["MenuBarPulse"])
    ]
)
