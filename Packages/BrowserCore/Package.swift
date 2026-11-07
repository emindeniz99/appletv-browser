// swift-tools-version: 6.2
// BrowserCore: logic shared by the app and the Top Shelf extension, on Foundation (and CoreImage for
// the page's QR code).
// BrowserStore: the app's SwiftData store for what may be lost (history, the full tab session),
// a separate library so the Top Shelf extension does not link SwiftData.
// BrowserBlocking: AdGuard's filter list converter and advanced-rule engine (SafariConverterLib),
// for the app and the block list builder; a separate library so the Top Shelf extension does
// not link them. Read docs/audits/2026-11-07-safariconverterlib.md before moving a pin.
// macOS is listed so the package also builds and tests on the Mac.

import PackageDescription

let package = Package(
    name: "BrowserCore",
    platforms: [.tvOS(.v26), .macOS(.v15)],
    products: [
        .library(name: "BrowserCore", targets: ["BrowserCore"]),
        .library(name: "BrowserStore", targets: ["BrowserStore"]),
        .library(name: "BrowserBlocking", targets: ["BrowserBlocking"]),
    ],
    dependencies: [
        // v4.3.1. Also pins PunycodeSwift at exactly 3.0.0.
        .package(
            url: "https://github.com/AdguardTeam/SafariConverterLib.git",
            revision: "1cfdcaf042880a5e0027a8fc6f7ebf9ee667acc9"),
        // SafariConverterLib's own dependency, pinned here: it accepts any 1.x, and a new release
        // comes out daily with new list data.
        .package(url: "https://github.com/ameshkov/swift-psl.git", exact: "1.1.193"),
    ],
    targets: [
        .target(name: "BrowserCore"),
        .target(name: "BrowserStore", dependencies: ["BrowserCore"]),
        .target(
            name: "BrowserBlocking",
            dependencies: [
                "BrowserCore",
                .product(name: "ContentBlockerConverter", package: "SafariConverterLib"),
            ]),
        .testTarget(name: "BrowserCoreTests", dependencies: ["BrowserCore"]),
        .testTarget(name: "BrowserStoreTests", dependencies: ["BrowserCore", "BrowserStore"]),
        .testTarget(name: "BrowserBlockingTests", dependencies: ["BrowserCore", "BrowserBlocking"]),
    ]
)
