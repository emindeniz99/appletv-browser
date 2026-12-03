// swift-tools-version: 6.2
// BrowserCore: logic shared by the app and the Top Shelf extension, on Foundation (and CoreImage for
// the page's QR code), and the Public Suffix List (swift-psl) to tell sites apart.
// BrowserStore: what the app keeps in UserDefaults (docs/storage.md, Files): the keep suite behind
// the UserDefaults interface, and the store of what grows with use (history, the full tab session,
// what add-ons store) as plain structs in memory, written as compressed JSON; plain Foundation.
// BrowserBlocking: AdGuard's filter list converter and advanced-rule engine (SafariConverterLib,
// vendored in Vendor/SafariConverterLib), for the app and the block list builder; a separate
// library so the Top Shelf extension does not link them. Read
// docs/audits/2026-11-07-safariconverterlib.md before moving a pin.
// BrowserRemote: the phone remote's server (Network framework), its encryption and the panel the
// phone loads (docs/remote.md); for the app only.
// macOS is listed so the package also builds and tests on the Mac.

import PackageDescription

let package = Package(
    name: "BrowserCore",
    platforms: [.tvOS(.v26), .macOS(.v15)],
    products: [
        .library(name: "BrowserCore", targets: ["BrowserCore"]),
        .library(name: "BrowserStore", targets: ["BrowserStore"]),
        .library(name: "BrowserBlocking", targets: ["BrowserBlocking"]),
        .library(name: "BrowserRemote", targets: ["BrowserRemote"]),
    ],
    dependencies: [
        // AdGuard's SafariConverterLib v4.3.2 (175c4b8), vendored without its build plugin.
        .package(path: "../../Vendor/SafariConverterLib"),
        // BrowserCore's, and the vendored converter's: a new release comes out daily with new list
        // data, so both pin it exactly.
        .package(url: "https://github.com/ameshkov/swift-psl.git", exact: "1.1.193"),
    ],
    targets: [
        // The words matched on pages, one JSON file per language (PageWords.swift).
        .target(
            name: "BrowserCore", dependencies: [.product(name: "PublicSuffixList", package: "swift-psl")],
            resources: [.copy("PageWords")]),
        .target(name: "BrowserStore", dependencies: ["BrowserCore"]),
        .target(
            name: "BrowserBlocking",
            dependencies: [
                "BrowserCore",
                .product(name: "ContentBlockerConverter", package: "SafariConverterLib"),
            ]),
        // The panel's files, with tweetnacl-js 1.0.3 vendored unmodified (docs/SOURCES.md).
        .target(name: "BrowserRemote", resources: [.copy("Panel")]),
        // Fixtures: bookmark files in the shape of Safari's and Chrome's exports (BookmarkFilesTests).
        // BrowserBlocking for a group's text (`GroupConversion.prepare`), which reads each rule
        // with the converter's code (`ScriptletTrust`).
        .testTarget(
            name: "BrowserCoreTests", dependencies: ["BrowserCore", "BrowserBlocking"], resources: [.copy("Fixtures")]),
        .testTarget(name: "BrowserStoreTests", dependencies: ["BrowserCore", "BrowserStore"]),
        .testTarget(name: "BrowserBlockingTests", dependencies: ["BrowserCore", "BrowserBlocking"]),
        // BrowserCore too, to hold the remote's copies of BrowserCore's values to them.
        .testTarget(
            name: "BrowserRemoteTests", dependencies: ["BrowserRemote", "BrowserCore"], resources: [.copy("Resources")]),
    ]
)
