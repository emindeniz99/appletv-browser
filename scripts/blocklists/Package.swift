// swift-tools-version: 6.2
// The block list builder run by build.sh: it fetches the default filter lists and the two
// catalogs, converts the lists with SafariConverterLib, and writes the app's bundled JSON and
// manifest. It reads, groups and converts the lists with the same BrowserCore and BrowserBlocking
// code the app uses, so the bundled groups are the ones the app asks for and would make itself.

import PackageDescription

let package = Package(
    name: "BlocklistBuilder",
    platforms: [.macOS(.v15)],
    dependencies: [.package(name: "BrowserCore", path: "../../Packages/BrowserCore")],
    targets: [
        .executableTarget(
            name: "blocklist-builder",
            dependencies: [
                .product(name: "BrowserCore", package: "BrowserCore"),
                .product(name: "BrowserBlocking", package: "BrowserCore"),
            ],
            path: "Sources")
    ]
)
