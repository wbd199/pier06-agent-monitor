// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "pier06-agent-monitor",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "Pier06", targets: ["Pier06"])],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.2"),
    ],
    targets: [
        .target(name: "CZstd", path: "ThirdParty/Zstandard/Decoder", publicHeadersPath: ".", cSettings: [
            .define("ZSTD_DISABLE_ASM", to: "1"), .define("ZSTD_LEGACY_SUPPORT", to: "0"),
            .define("ZSTD_TRACE", to: "0"),
        ]),
        .target(name: "Pier06Core", dependencies: ["CZstd"], linkerSettings: [.linkedLibrary("sqlite3")]),
        .executableTarget(
            name: "Pier06",
            dependencies: ["Pier06Core", .product(name: "Sparkle", package: "Sparkle")],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .testTarget(name: "Pier06CoreTests", dependencies: ["Pier06Core"]),
        .testTarget(name: "StudioTests", dependencies: ["Pier06", "Pier06Core"]),
    ]
)
