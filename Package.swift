// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "NoSnitch",
    platforms: [
        .macOS(.v26)
    ],
    products: [
        .library(
            name: "NoSnitchCore",
            targets: ["NoSnitchCore"]
        ),
        .executable(
            name: "NoSnitch",
            targets: ["NoSnitch"]
        ),
        .executable(
            name: "NoSnitchHelper",
            targets: ["NoSnitchHelper"]
        ),
    ],
    targets: [
        .target(
            name: "NoSnitchCore",
            dependencies: [],
            linkerSettings: [
                .linkedLibrary("sqlite3"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("CoreMediaIO"),
                .linkedFramework("AppKit"),
                .linkedFramework("Security"),
            ]
        ),
        .executableTarget(
            name: "NoSnitch",
            dependencies: ["NoSnitchCore"],
            linkerSettings: [
                .linkedFramework("SwiftUI"),
                .linkedFramework("AppKit"),
                .linkedFramework("Charts"),
                .linkedFramework("UserNotifications"),
            ]
        ),
        .executableTarget(
            name: "NoSnitchHelper",
            dependencies: ["NoSnitchCore"],
            linkerSettings: [
                .linkedLibrary("sqlite3"),
            ]
        ),
        .executableTarget(
            name: "NoSnitchSelfTest",
            dependencies: ["NoSnitchCore"]
        ),
    ]
)
