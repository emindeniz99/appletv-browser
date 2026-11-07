// swift-tools-version: 6.2
// BrowserCore: logic shared by the app and the Top Shelf extension, on Foundation (and CoreImage for
// the page's QR code), and the Public Suffix List (swift-psl) to tell sites apart.
// BrowserStore: the app's SwiftData store for what may be lost (history, the full tab session),
// a separate library so the Top Shelf extension does not link SwiftData.
// BrowserBlocking: AdGuard's filter list converter and advanced-rule engine (SafariConverterLib,
// vendored in Vendor/SafariConverterLib), for the app and the block list builder; a separate
// library so the Top Shelf extension does not link them. Read
// docs/audits/2026-11-07-safariconverterlib.md before moving a pin.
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
        // AdGuard's SafariConverterLib v4.3.1 (1cfdcaf), vendored without its build plugin.
        .package(path: "../../Vendor/SafariConverterLib"),
        // BrowserCore's, and the vendored converter's: a new release comes out daily with new list
        // data, so both pin it exactly.
        .package(url: "https://github.com/ameshkov/swift-psl.git", exact: "1.1.193"),
    ],
    targets: [
        .target(name: "BrowserCore", dependencies: [.product(name: "PublicSuffixList", package: "swift-psl")]),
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
