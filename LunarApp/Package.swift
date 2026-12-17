// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LunarApp",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "LunarApp", targets: ["LunarApp"])
    ],
    targets: [
        .target(
            name: "CLunarCore",
            path: "Sources/CLunarCore",
            publicHeadersPath: "include"
        ),
        .executableTarget(
            name: "LunarApp",
            dependencies: ["CLunarCore"],
            path: "Sources/LunarApp",
            resources: [
                .process("Resources")
            ],
            linkerSettings: [
                .unsafeFlags(["-L../rust-core/target/release", "-llunar_core"])
            ]
        ),
        .testTarget(
            name: "LunarAppTests",
            dependencies: ["LunarApp"],
            path: "Tests/LunarAppTests",
            linkerSettings: [
                .unsafeFlags(["-L../rust-core/target/release", "-llunar_core"])
            ]
        )
    ]
)
