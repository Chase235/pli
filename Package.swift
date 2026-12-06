// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "pli",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "PliApp", targets: ["PliApp"]),
        .executable(name: "pli-helper", targets: ["PliHelper"]),
        .executable(name: "pli", targets: ["PliCLI"]),
        .executable(name: "pli-capture", targets: ["PliCapture"]),
        .library(name: "PliDockTile", type: .dynamic, targets: ["PliDockTile"]),
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.10.1"),
    ],
    targets: [
        .binaryTarget(
            name: "GhosttyVt",
            url: "https://release.files.ghostty.org/libghostty-vt/1.0.1/ghostty-vt-1.0.1.xcframework.zip",
            checksum: "c0f9631277f726154c8f521954d17cdc41aac4626fc0df8cf925a19ee58e829b"
        ),
        .target(name: "PliLayout"),
        .target(name: "PliUsage"),
        .target(name: "PliDesign"),
        .target(name: "PliProtocol"),
        .target(name: "PliState", dependencies: ["PliProtocol"]),
        .target(name: "PliMatch"),
        .target(name: "PliTerminal", dependencies: ["GhosttyVt"]),
        .target(name: "PliGit"),
        .target(name: "PliRender", dependencies: ["PliTerminal", "PliDesign", "GhosttyVt"]),
        .target(name: "PliUI", dependencies: ["PliLayout", "PliDesign", "PliState", "PliMatch", "PliRender", "PliTerminal", "PliProtocol", "PliGit", "PliUsage"]),
        .target(name: "PliDockTile"),
        .target(name: "PliSpawn"),
        .target(name: "PliClient", dependencies: ["PliProtocol"]),
        .target(name: "PliHelperCore", dependencies: ["PliSpawn", "PliClient", "PliProtocol", "PliState", "PliTerminal", "PliDesign"]),
        .executableTarget(name: "PliHelper", dependencies: ["PliHelperCore"]),
        .executableTarget(name: "PliApp", dependencies: ["PliUI", "PliUsage", .product(name: "Sparkle", package: "Sparkle")]),
        .executableTarget(name: "PliCLI", dependencies: ["PliClient", "PliProtocol"]),
        .executableTarget(name: "PliCapture", dependencies: ["PliUI", "PliDesign", "PliState"]),
        .testTarget(name: "PliLayoutTests", dependencies: ["PliLayout"]),
        .testTarget(name: "PliDockTileTests", dependencies: ["PliDockTile"]),
        .testTarget(name: "PliDesignTests", dependencies: ["PliDesign"]),
        .testTarget(name: "PliProtocolTests", dependencies: ["PliProtocol"]),
        .testTarget(name: "PliStateTests", dependencies: ["PliState"], resources: [.copy("Recordings")]),
        .testTarget(name: "PliMatchTests", dependencies: ["PliMatch"]),
        .testTarget(name: "PliTerminalTests", dependencies: ["PliTerminal", "GhosttyVt"]),
        .testTarget(name: "PliGitTests", dependencies: ["PliGit"]),
        .testTarget(name: "PliRenderTests", dependencies: ["PliRender", "PliTerminal", "PliDesign", "GhosttyVt"]),
        .testTarget(name: "PliUITests", dependencies: ["PliUI", "PliDesign"]),
        .testTarget(name: "PliUsageTests", dependencies: ["PliUsage"]),
        .testTarget(
            name: "PliHelperTests",
            dependencies: ["PliHelperCore", "PliClient", "PliSpawn", "PliProtocol", "PliState", "PliTerminal", "PliCLI", "PliDesign"]),
    ],
    swiftLanguageModes: [.v6]
)
