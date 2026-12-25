// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "FanDial",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "CSMC", linkerSettings: [.linkedFramework("IOKit")]),
        .target(name: "FanCore", dependencies: ["CSMC"]),
        .executableTarget(name: "fandiald", dependencies: ["FanCore", "CSMC"]),
        .executableTarget(name: "FanDial", dependencies: ["FanCore"]),
        .testTarget(name: "FanCoreTests", dependencies: ["FanCore"]),
    ]
)
