// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MKTHOTCore",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "MKTHOTCore", targets: ["MKTHOTCore"]),
        .executable(name: "MKTHOTApp", targets: ["MKTHOTApp"]),
        .executable(name: "MKTHOTV2Validator", targets: ["MKTHOTV2Validator"]),
    ],
    targets: [
        .target(name: "MKTHOTCore"),
        .executableTarget(name: "MKTHOTApp", dependencies: ["MKTHOTCore"]),
        .executableTarget(name: "MKTHOTV2Validator", dependencies: ["MKTHOTCore"]),
        .testTarget(name: "MKTHOTCoreTests", dependencies: ["MKTHOTCore"]),
        .testTarget(name: "MKTHOTAppTests", dependencies: ["MKTHOTApp", "MKTHOTCore"]),
    ]
)
