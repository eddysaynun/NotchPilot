// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "NotchPilot",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "PilotCore"),
        .executableTarget(name: "NotchPilot", dependencies: ["PilotCore"]),
        .executableTarget(name: "PilotChecks", dependencies: ["PilotCore"], path: "Tests/PilotCoreTests")
    ]
)
