// swift-tools-version: 6.2
// Pure Foundation logic shared by the app and the Top Shelf extension.
// macOS is listed so the package also builds and tests on the Mac.

import PackageDescription

let package = Package(
    name: "BrowserCore",
    platforms: [.tvOS(.v26), .macOS(.v15)],
    products: [
        .library(name: "BrowserCore", targets: ["BrowserCore"])
    ],
    targets: [
        .target(name: "BrowserCore"),
        .testTarget(name: "BrowserCoreTests", dependencies: ["BrowserCore"]),
    ]
)
