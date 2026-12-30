// swift-tools-version:6.2
// The CourseLoad Mac app. Build and install it with:  bash mac/build.sh
import PackageDescription

let package = Package(
    name: "CourseLoad",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(
            name: "CourseLoad",
            // Core, Shared and B/Glassware are links into ios/, so the iPhone and Mac apps use the same data code.
            path: "Sources/CourseLoad",
            // Compiled ahead of time by Resources/lens.sh.
            exclude: ["B/Glassware/film.metal"],
            swiftSettings: [.swiftLanguageMode(.v5), .enableUpcomingFeature("BareSlashRegexLiterals")],
            linkerSettings: [
                .linkedFramework("AVFoundation"),
                .linkedFramework("WebKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("IOKit"),
                .linkedFramework("UserNotifications"),
            ]
        ),
    ]
)
