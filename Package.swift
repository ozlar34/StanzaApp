// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "StandingDeskTimer",
    platforms: [
        .macOS(.v13)
    ],
    targets: [
        .executableTarget(
            name: "StandingDeskTimer",
            path: "Sources/StandingDeskTimer",
            exclude: ["alarm.wav"],
            resources: [
                .copy("icon.png"),
                .copy("Meadow.png"),
                .copy("Meadow.mp4")
            ]
        ),
        .testTarget(name: "StandingDeskTimerTests", dependencies: ["StandingDeskTimer"])
    ]
)
