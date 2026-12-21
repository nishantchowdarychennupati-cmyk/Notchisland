// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "NotchIsland",
    platforms: [.macOS(.v14)],
    dependencies: [
        // MIT — draws windows above the lock screen (SkyLight private spaces).
        .package(url: "https://github.com/Lakr233/SkyLightWindow.git", revision: "a28588bc5222b8daf6c4b46afb462a5d31495685"),
    ],
    targets: [
        .executableTarget(
            name: "NotchIsland",
            dependencies: [.product(name: "SkyLightWindow", package: "SkyLightWindow")],
            path: "Sources/NotchIsland"
        )
    ]
)
