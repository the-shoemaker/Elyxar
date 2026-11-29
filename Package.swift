// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Elyxar",
    platforms: [.macOS("14.2")],
    dependencies: [
        // In-app updates (GitHub releases + a signed appcast).
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.6.4"),
    ],
    targets: [
        .executableTarget(
            name: "Elyxar",
            dependencies: [.product(name: "Sparkle", package: "Sparkle")],
            path: "Sources/Elyxar",
            swiftSettings: [.unsafeFlags(["-Osize"], .when(configuration: .release))],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Carbon"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("Speech"),
                .linkedFramework("ShazamKit"),
                // Sparkle.framework ships inside Elyxar.app/Contents/Frameworks.
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"]),
            ]
        ),
    ]
)
