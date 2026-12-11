// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "RackBuilder",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "RackBuilder", targets: ["RackBuilder"]),
        .library(name: "RackCore", targets: ["RackCore"]),
    ],
    targets: [
        // Pure-Foundation model + logic (power math, layout rules, CSV, web page parsing).
        .target(name: "RackCore"),
        // The SwiftUI / AppKit Mac app.
        .executableTarget(name: "RackBuilder", dependencies: ["RackCore"]),
        .testTarget(name: "RackCoreTests", dependencies: ["RackCore"]),
    ]
)
