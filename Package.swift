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
    targets: [
        .executableTarget(
            name: "CBTAssistant",
            path: "Sources/CBTAssistant"
        ),
        .testTarget(
            name: "CBTAssistantTests",
            dependencies: ["CBTAssistant"],
            path: "Tests/CBTAssistantTests"
        )
    ]
)
