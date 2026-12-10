// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "IAPDeckCore",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "IAPDeckCore", targets: ["IAPDeckCore"]),
    ],
    targets: [
        .target(name: "IAPDeckCore"),
        .testTarget(name: "IAPDeckCoreTests", dependencies: ["IAPDeckCore"]),
    ]
)
