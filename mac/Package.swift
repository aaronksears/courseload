// swift-tools-version:6.2
// The CourseLoad Mac app. Build and install it with:  bash mac/build.sh
import PackageDescription

let package = Package(
    name: "CourseLoad",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(
            name: "CourseLoad",
            // Core and Shared are links into ios/, so the iPhone and Mac apps use the same data code.
            path: "Sources/CourseLoad",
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
