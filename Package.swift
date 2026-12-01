// swift-tools-version:5.7
import PackageDescription

let package = Package(
    name: "JFWTimelineView",
    platforms: [.macOS(.v12)],
    products: [
        .library(name: "JFWTimelineView", targets: ["JFWTimelineView"]),
    ],
    targets: [
        // Objective-C, ARC. Public headers are in Sources/JFWTimelineView/include (JFWTimelineView.h is the
        // umbrella header); the header view and JFWTimelineView+Internal.h next to the sources are private.
        .target(
            name: "JFWTimelineView",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("QuartzCore"),
            ]
        ),
        .testTarget(
            name: "JFWTimelineViewTests",
            dependencies: ["JFWTimelineView"],
            cSettings: [
                // The tests also use the library's private header (JFWTimelineView+Internal.h).
                .headerSearchPath("../../Sources/JFWTimelineView"),
            ]
        ),
    ]
)
