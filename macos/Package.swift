// swift-tools-version:5.9
import PackageDescription

// App de macOS. Se compila con `swift build` (o abriendo este Package.swift en Xcode);
// `scripts/build-app.sh` genera «IAP Deck.app».
let package = Package(
    name: "IAPDeck",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "IAPDeck", targets: ["IAPDeck"]),
    ],
    dependencies: [
        .package(path: "IAPDeckCore"),
        .package(url: "https://github.com/migueldeicaza/SwiftTerm", exact: "1.99.4"),
    ],
    targets: [
        .target(
            name: "IAPDeckKit",
            dependencies: [
                .product(name: "IAPDeckCore", package: "IAPDeckCore"),
                .product(name: "SwiftTerm", package: "SwiftTerm"),
            ],
            path: "IAPDeck",
            exclude: ["Main"]
        ),
        .executableTarget(name: "IAPDeck", dependencies: ["IAPDeckKit"], path: "IAPDeck/Main"),
        .testTarget(name: "IAPDeckTests", dependencies: ["IAPDeckKit"], path: "IAPDeckTests"),
    ]
)
