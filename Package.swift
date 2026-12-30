// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "cswap-connector",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "cswap-connector", targets: ["cswap-connector"]),
    ],
    dependencies: [
        .package(url: "https://github.com/PsychQuant/che-mcp-kit-swift.git", .upToNextMinor(from: "0.3.0")),
        .package(url: "https://github.com/StatSwift/StatSwiftNonparametricRegression.git",
                 revision: "42f7c7b08a37c40e4100d21292c373e61c218bfa"),
    ],
    targets: [
        .target(
            name: "CswapCore",
            dependencies: [
                .product(name: "StatSwiftNonparametricRegression", package: "StatSwiftNonparametricRegression"),
            ]
        ),
        // Development only: compares ways to estimate the pace on this Mac's past logs. Not released.
        .executableTarget(name: "replay-evaluation", dependencies: ["CswapCore"]),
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
