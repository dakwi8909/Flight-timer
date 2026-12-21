// swift-tools-version: 5.9

// WARNING:
// This is a Swift Playgrounds / Xcode app package. Open the
// FlightTimer.swiftpm folder in Swift Playgrounds (iPad or Mac) or Xcode.

import PackageDescription
import AppleProductTypes

let package = Package(
    name: "Flight Timer",
    platforms: [
        .iOS("17.0")
    ],
    products: [
        .iOSApplication(
            name: "Flight Timer",
            targets: ["AppModule"],
            bundleIdentifier: "com.example.flighttimer",
            displayVersion: "1.0",
            bundleVersion: "1",
            appIcon: .placeholder(icon: .map),
            accentColor: .presetColor(.blue),
            supportedDeviceFamilies: [
                .pad,
                .phone
            ],
            supportedInterfaceOrientations: [
                .portrait,
                .landscapeRight,
                .landscapeLeft,
                .portraitUpsideDown(.when(deviceFamilies: [.pad]))
            ]
        )
    ],
    targets: [
        .executableTarget(
            name: "AppModule",
            path: ".",
            resources: [
                .process("Resources")
            ]
        )
    ]
)
