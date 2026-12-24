// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Tog",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "Tog", targets: ["Tog"])],
    dependencies: [
        .package(url: "https://github.com/Clipy/Magnet", exact: "3.4.0"),
        .package(url: "https://github.com/tisfeng/SelectedTextKit.git", exact: "2.6.7"),
        .package(url: "https://github.com/Alamofire/Alamofire.git", exact: "5.12.2"),
        .package(url: "https://github.com/krzyzanowskim/CryptoSwift", exact: "1.8.3"),
    ],
    targets: [
        .executableTarget(name: "Tog", dependencies: ["Magnet", "SelectedTextKit", "Alamofire", "CryptoSwift"]),
        .testTarget(name: "TogTests", dependencies: ["Tog"]),
    ]
)
