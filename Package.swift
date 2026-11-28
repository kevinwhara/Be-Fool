// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CBTAssistant",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(
            name: "CBTAssistant",
            targets: ["CBTAssistant"]
        )
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.6.0")
    ],
    targets: [
        .executableTarget(
            name: "CBTAssistant",
            dependencies: [
                .product(name: "Sparkle", package: "Sparkle")
            ],
            path: "Sources/CBTAssistant"
        ),
        .testTarget(
            name: "CBTAssistantTests",
            dependencies: ["CBTAssistant"],
            path: "Tests/CBTAssistantTests"
        )
    ]
)

