// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Tidy",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "TidyCore", resources: [.embedInCode("Resources/rules.json")]),
        .executableTarget(name: "Tidy", dependencies: ["TidyCore"]),
        .testTarget(name: "TidyCoreTests", dependencies: ["TidyCore"]),
    ]
)
