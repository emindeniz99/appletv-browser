// swift-tools-version: 6.2
// The block list builder run by build.sh: it fetches the default filter lists and the two
// catalogs, converts the lists with SafariConverterLib, and writes the app's bundled JSON and
// manifest. It reads, groups and converts the lists with the same BrowserCore and BrowserBlocking
// code the app uses, so the bundled groups are the ones the app asks for and would make itself.
//
// rule-dump, for scripts/blocklists/compare.mts: what that same pipeline makes of each rule of a
// group (docs/testing.md, "Comparing the conversion with uBO's and AdGuard's reading"). It reads
// the vendored converter's rule types, so it names that package too.

import PackageDescription

let package = Package(
    name: "BlocklistBuilder",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(name: "BrowserCore", path: "../../Packages/BrowserCore"),
        .package(name: "SafariConverterLib", path: "../../Vendor/SafariConverterLib"),
    ],
    targets: [
        .executableTarget(
            name: "blocklist-builder",
            dependencies: [
                .product(name: "BrowserCore", package: "BrowserCore"),
                .product(name: "BrowserBlocking", package: "BrowserCore"),
            ],
            path: "Sources"),
        .executableTarget(
            name: "rule-dump",
            dependencies: [
                .product(name: "BrowserCore", package: "BrowserCore"),
                .product(name: "BrowserBlocking", package: "BrowserCore"),
                .product(name: "ContentBlockerConverter", package: "SafariConverterLib"),
            ],
            path: "RuleDump"),
    ]
)
