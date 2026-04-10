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
            resources: [
                .copy("alarm.wav"),
                .copy("icon.png")
            ]
        )
    ]
)
