// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Moppy",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "MoppyCore", resources: [.embedInCode("Resources/rules.json")]),
        .executableTarget(name: "Moppy", dependencies: ["MoppyCore"]),
        .testTarget(name: "MoppyCoreTests", dependencies: ["MoppyCore"]),
    ]
)
