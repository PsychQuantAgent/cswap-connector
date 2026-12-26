// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "cswap-connector",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "cswap-connector", targets: ["cswap-connector"]),
    ],
    dependencies: [
        .package(url: "https://github.com/PsychQuant/che-mcp-kit-swift.git", .upToNextMinor(from: "0.3.0"))
    ],
    targets: [
        .target(name: "CswapCore"),
        .executableTarget(
            name: "cswap-connector",
            dependencies: [
                "CswapCore",
                .product(name: "CheMCPKit", package: "che-mcp-kit-swift"),
            ]
        ),
        .testTarget(
            name: "CswapCoreTests",
            dependencies: ["CswapCore", "cswap-connector"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
