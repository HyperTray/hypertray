// swift-tools-version: 5.9
import PackageDescription
let package = Package(
    name: "HyperTray",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "HyperTray", targets: ["HyperTray"])],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.0")
    ],
    targets: [
        .executableTarget(
            name: "HyperTray",
            dependencies: [.product(name: "Sparkle", package: "Sparkle")],
            resources: [.process("Resources")]
        ),
        .testTarget(name: "HyperTrayTests", dependencies: ["HyperTray"])
    ]
)
