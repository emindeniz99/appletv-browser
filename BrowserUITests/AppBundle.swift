import Foundation

/// The app's bundle id, from this test bundle's own (`$(APP_BUNDLE_ID).uitests`), so the tests
/// drive a build with any `APP_BUNDLE_ID` (README.md, Names).
enum AppBundle {
    private final class Token {}

    static let id = (Bundle(for: Token.self).bundleIdentifier ?? "").replacingOccurrences(of: ".uitests", with: "")
}
