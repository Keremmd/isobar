// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "IsobarCore",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "IsobarCore", targets: ["IsobarCore"])
    ],
    targets: [
        .target(name: "IsobarCore"),
        .testTarget(name: "IsobarCoreTests", dependencies: ["IsobarCore"])
    ],
    swiftLanguageModes: [.v6]
)
