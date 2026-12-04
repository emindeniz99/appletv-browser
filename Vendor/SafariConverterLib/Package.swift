// swift-tools-version:5.6
// AdGuard's SafariConverterLib, vendored: the ContentBlockerConverter and FilterEngine targets of
// https://github.com/AdguardTeam/SafariConverterLib at 175c4b8 (v4.3.2), copied unchanged except
// for Sources/ContentBlockerConverter/ContentBlockerConverterVersion.swift, which stands in for
// the GenerateVersion build plugin. See README.md here and docs/audits/2026-11-07-safariconverterlib.md.
// Tools 5.6 and the Swift 5 language mode, as upstream. Upstream names no platforms; tvOS is set to the app's floor because FilterEngine's `#available(macOS
// 13.4, iOS 16.4, *)` assumes the API on tvOS at the deployment target. On the Mac (the block
// list builder) two of SafariVersion's macOS checks warn as always true; the file stays as
// upstream wrote it.

import PackageDescription

let package = Package(
    name: "SafariConverterLib",
    platforms: [.tvOS("26.0")],
    products: [
        .library(name: "ContentBlockerConverter", targets: ["ContentBlockerConverter", "FilterEngine"])
    ],
    dependencies: [
        // The pins upstream's Package.swift asks for (PunycodeSwift exactly; swift-psl any 1.x,
        // pinned here because a new release comes out daily with new list data). Neither has a
        // plugin.
        .package(url: "https://github.com/futamura/PunycodeSwift.git", exact: "3.0.0"),
        .package(url: "https://github.com/ameshkov/swift-psl.git", exact: "1.1.193"),
    ],
    targets: [
        .target(
            name: "ContentBlockerConverter",
            dependencies: [
                .product(name: "Punycode", package: "PunycodeSwift"),
                .product(name: "PublicSuffixList", package: "swift-psl"),
            ]
        ),
        .target(
            name: "FilterEngine",
            dependencies: [
                "ContentBlockerConverter",
                .product(name: "PublicSuffixList", package: "swift-psl"),
            ]
        ),
    ]
)
