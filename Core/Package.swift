// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Core",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "Core", targets: ["Core"]),
        .library(name: "AppLogic", targets: ["AppLogic"]),
        .library(name: "Figure", targets: ["Figure"]),
        .executable(name: "fit-debug", targets: ["fit-debug"]),
    ],
    targets: [
        // Models and rules.
        .target(name: "Core", resources: [.process("Resources")]),
        // The moving figure without any screen: its body, how it moves in every exercise, and the check of its form.
        .target(name: "Figure", dependencies: ["Core"], resources: [.process("Resources")]),
        // What the screens decide and draw, without any screen: onboarding, the session player, design tokens, artwork, storage
        // rows, reminders. The app links these three and nothing else.
        .target(name: "AppLogic", dependencies: ["Core", "Figure"]),
        // The words the library must never contain. Kept out of `Core` so they never ship inside the app.
        .target(name: "ContentPolicy", resources: [.process("Resources")]),
        .executableTarget(name: "fit-debug", dependencies: ["Core", "AppLogic", "Figure", "ContentPolicy"]),
        .testTarget(name: "CoreTests", dependencies: ["Core", "ContentPolicy"]),
        .testTarget(name: "FigureTests", dependencies: ["Figure", "Core"]),
        .testTarget(name: "AppLogicTests", dependencies: ["AppLogic", "Core", "Figure", "ContentPolicy"], resources: [.process("Resources")]),
    ]
)
