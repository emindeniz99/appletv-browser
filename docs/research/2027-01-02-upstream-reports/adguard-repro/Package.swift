// swift-tools-version:5.9
// Prints what SafariConverterLib hands a scriptlet for each rule in a file (Sources/repro).
// SCL_PATH is a checkout of AdguardTeam/SafariConverterLib at any revision, or a copy of it.
import Foundation
import PackageDescription

guard let checkout = ProcessInfo.processInfo.environment["SCL_PATH"] else {
    fatalError("set SCL_PATH to a SafariConverterLib checkout")
}

let package = Package(
    name: "repro",
    platforms: [.macOS(.v13)],
    dependencies: [.package(path: checkout)],
    targets: [
        .executableTarget(
            name: "repro",
            dependencies: [
                .product(
                    name: "ContentBlockerConverter",
                    package: URL(fileURLWithPath: checkout).lastPathComponent
                )
            ]
        )
    ]
)
