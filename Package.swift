// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "SaveBattery",
    platforms: [
        .macOS(.v13)
    ],
    targets: [
        .executableTarget(
            name: "SaveBattery",
            path: "Sources/SaveBattery"
        ),
        .testTarget(
            name: "SaveBatteryTests",
            dependencies: ["SaveBattery"],
            path: "Tests/SaveBatteryTests"
        )
    ]
)
