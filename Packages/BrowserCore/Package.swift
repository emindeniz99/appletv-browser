// swift-tools-version: 6.2
// BrowserCore: logic shared by the app and the Top Shelf extension, on Foundation (and CoreImage for
// the page's QR code).
// BrowserStore: the app's SwiftData store for what may be lost (history, the full tab session),
// a separate library so the Top Shelf extension does not link SwiftData.
// macOS is listed so the package also builds and tests on the Mac.

import PackageDescription

let package = Package(
    name: "BrowserCore",
    platforms: [.tvOS(.v26), .macOS(.v15)],
    products: [
        .library(name: "BrowserCore", targets: ["BrowserCore"]),
        .library(name: "BrowserStore", targets: ["BrowserStore"]),
    ],
    targets: [
        .target(name: "BrowserCore"),
        .target(name: "BrowserStore", dependencies: ["BrowserCore"]),
        .testTarget(name: "BrowserCoreTests", dependencies: ["BrowserCore"]),
        .testTarget(name: "BrowserStoreTests", dependencies: ["BrowserCore", "BrowserStore"]),
    ]
)
