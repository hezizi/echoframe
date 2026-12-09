// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EchoframeCore",
    platforms: [.macOS("27.0")],
    products: [
        .library(name: "EchoframeCore", targets: ["EchoframeCore"]),
    ],
    targets: [
        .target(name: "EchoframeCore"),
        .target(name: "EchoframeTestSupport", dependencies: ["EchoframeCore"]),
        .executableTarget(name: "CrashProbe", dependencies: ["EchoframeCore", "EchoframeTestSupport"]),
        .executableTarget(name: "IconGenerator", dependencies: ["EchoframeCore"]),
        .executableTarget(name: "DMGBackgroundGenerator"),
        .testTarget(
            name: "EchoframeCoreTests",
            dependencies: ["EchoframeCore", "EchoframeTestSupport", "CrashProbe"]
        ),
    ],
    swiftLanguageModes: [.v5]
)
