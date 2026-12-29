// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "NotchPilot",
    platforms: [.macOS(.v14)],
    dependencies: [.package(url: "https://github.com/sparkle-project/Sparkle.git", exact: "2.11.1")],
    targets: [
        .target(name: "PilotCore"),
        .executableTarget(
            name: "NotchPilot",
            dependencies: ["PilotCore", .product(name: "Sparkle", package: "Sparkle")],
            resources: [.copy("Sounds")],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .executableTarget(name: "PilotChecks", dependencies: ["PilotCore"], path: "Tests/PilotCoreTests")
    ]
)
