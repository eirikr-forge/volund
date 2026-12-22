// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Core",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "Core", targets: ["Core"]),
        .library(name: "AppLogic", targets: ["AppLogic"]),
        .executable(name: "fit-debug", targets: ["fit-debug"]),
    ],
    targets: [
        // Models and rules.
        .target(name: "Core", resources: [.process("Resources")]),
        // What the screens decide and draw, without any screen: onboarding, design tokens, artwork, storage rows, reminders.
        // The app links this and `Core`, nothing else.
        .target(name: "AppLogic", dependencies: ["Core"]),
        // The words the library must never contain. Kept out of `Core` so they never ship inside the app.
        .target(name: "ContentPolicy", resources: [.process("Resources")]),
        .executableTarget(name: "fit-debug", dependencies: ["Core", "AppLogic", "ContentPolicy"]),
        .testTarget(name: "CoreTests", dependencies: ["Core", "ContentPolicy"]),
        .testTarget(name: "AppLogicTests", dependencies: ["AppLogic", "Core", "ContentPolicy"]),
    ]
)
