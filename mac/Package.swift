// swift-tools-version:5.9
// The CourseLoad Mac app. Build and install it with:  bash mac/build.sh
import PackageDescription

let package = Package(
    name: "CourseLoad",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "CourseLoad",
            path: "Sources/CourseLoad",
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
