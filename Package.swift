// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "UsageAI",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "UsageAICore",
            targets: ["UsageAICore"]
        ),
        .executable(
            name: "UsageAI",
            targets: ["UsageAI"]
        )
    ],
    targets: [
        .target(
            name: "UsageAICore",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .executableTarget(
            name: "UsageAI",
            dependencies: ["UsageAICore"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .testTarget(
            name: "UsageAICoreTests",
            dependencies: ["UsageAICore"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        )
    ]
)
