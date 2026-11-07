// swift-tools-version: 6.2
// The block list builder run by build.sh: it fetches the default filter lists and the two
// catalogs, converts the lists with SafariConverterLib's ConverterTool (built by build.sh), and
// writes the app's bundled JSON and manifest. It reads the lists and groups them with the same
// BrowserCore code the app uses, so the bundled groups are the ones the app asks for.

import PackageDescription

let package = Package(
    name: "BlocklistBuilder",
    platforms: [.macOS(.v15)],
    dependencies: [.package(name: "BrowserCore", path: "../../Packages/BrowserCore")],
    targets: [
        .executableTarget(
            name: "blocklist-builder", dependencies: [.product(name: "BrowserCore", package: "BrowserCore")],
            path: "Sources")
    ]
)
