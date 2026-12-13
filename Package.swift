// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "AgentControlKit",
    platforms: [
        .macOS(.v13),
        .iOS(.v16),
    ],
    products: [
        .executable(
            name: "AgentControlMac",
            targets: ["AgentControlMac"]
        ),
        .executable(
            name: "agentcontrol",
            targets: ["AgentControlCLI"]
        ),
        .executable(
            name: "agentcontrol-win",
            targets: ["AgentControlWindows"]
        ),
        .executable(
            name: "AgentControlCompanion",
            targets: ["AgentControlCompanion"]
        ),
        .library(
            name: "AgentControlKit",
            targets: [
                "AgentControlCore",
                "AgentControlLAN",
                "AgentControlTelegram",
                "AgentControlCodex",
                "AgentControlSecureTransport",
                "AgentControlRelay",
                "AgentControlGitSafety",
            ]
        ),
        .library(name: "AgentControlCore", targets: ["AgentControlCore"]),
        .library(name: "AgentControlLAN", targets: ["AgentControlLAN"]),
        .library(name: "AgentControlTelegram", targets: ["AgentControlTelegram"]),
        .library(name: "AgentControlCodex", targets: ["AgentControlCodex"]),
        .library(name: "AgentControlMacRuntime", targets: ["AgentControlMacRuntime"]),
        .library(name: "AgentControlWindowsSupport", targets: ["AgentControlWindowsSupport"]),
        .library(name: "AgentControlSecureTransport", targets: ["AgentControlSecureTransport"]),
        .library(name: "AgentControlRelay", targets: ["AgentControlRelay"]),
        .library(name: "AgentControlGitSafety", targets: ["AgentControlGitSafety"]),
    ],
    targets: [
        .target(name: "AgentControlCore"),
        .target(
            name: "AgentControlLAN",
            dependencies: ["AgentControlCore", "AgentControlGitSafety"]
        ),
        .target(
            name: "AgentControlTelegram",
            dependencies: ["AgentControlCore"]
        ),
        .target(
            name: "AgentControlCodex",
            dependencies: ["AgentControlCore"]
        ),
        .target(name: "AgentControlSecureTransport"),
        .target(name: "AgentControlRelay"),
        .target(name: "AgentControlGitSafety"),
        .target(
            name: "AgentControlMacRuntime",
            dependencies: ["AgentControlCore", "AgentControlCodex", "AgentControlGitSafety", "AgentControlLAN", "AgentControlTelegram"],
            path: "Sources/AgentControlMac",
            exclude: ["App", "Resources"],
            sources: ["Models", "Services", "Stores", "Support", "Views"]
        ),
        .executableTarget(
            name: "AgentControlMac",
            dependencies: ["AgentControlMacRuntime"],
            path: "Sources/AgentControlMac",
            exclude: ["Models", "Services", "Stores", "Support", "Views"],
            sources: ["App"],
            resources: [
                .copy("Resources"),
            ]
        ),
        .executableTarget(
            name: "AgentControlCLI",
            dependencies: ["AgentControlCore", "AgentControlMacRuntime"],
            path: "Sources/AgentControlCLI"
        ),
        .target(
            name: "AgentControlWindowsSupport",
            dependencies: ["AgentControlCore", "AgentControlCodex"]
        ),
        .executableTarget(
            name: "AgentControlWindows",
            dependencies: ["AgentControlWindowsSupport"]
        ),
        .executableTarget(
            name: "AgentControlCompanion",
            dependencies: ["AgentControlCore", "AgentControlGitSafety", "AgentControlLAN"],
            exclude: ["Info.plist"],
            resources: [
                .process("Assets.xcassets"),
            ]
        ),
        .testTarget(
            name: "AgentControlCoreTests",
            dependencies: ["AgentControlCore"]
        ),
        .testTarget(
            name: "AgentControlLANTests",
            dependencies: ["AgentControlCore", "AgentControlLAN"]
        ),
        .testTarget(
            name: "AgentControlTelegramTests",
            dependencies: ["AgentControlCore", "AgentControlTelegram"]
        ),
        .testTarget(
            name: "AgentControlCodexTests",
            dependencies: ["AgentControlCore", "AgentControlCodex"]
        ),
        .testTarget(
            name: "AgentControlSecureTransportTests",
            dependencies: ["AgentControlSecureTransport"]
        ),
        .testTarget(
            name: "AgentControlRelayTests",
            dependencies: ["AgentControlRelay"]
        ),
        .testTarget(
            name: "AgentControlGitSafetyTests",
            dependencies: ["AgentControlGitSafety"]
        ),
        .testTarget(
            name: "AgentControlMacTests",
            dependencies: ["AgentControlCodex", "AgentControlMacRuntime"]
        ),
        .testTarget(
            name: "AgentControlWindowsSupportTests",
            dependencies: ["AgentControlWindowsSupport"]
        ),
    ]
)
