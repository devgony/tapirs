// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "Tapirs",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "TapirsCore", targets: ["TapirsCore"]),
        .executable(name: "Tapirs", targets: ["TapirsApp"])
    ],
    targets: [
        .target(name: "TapirsCore"),
        .executableTarget(
            name: "TapirsApp",
            dependencies: ["TapirsCore"]
        ),
        .testTarget(
            name: "TapirsCoreTests",
            dependencies: ["TapirsCore"]
        )
    ]
)
