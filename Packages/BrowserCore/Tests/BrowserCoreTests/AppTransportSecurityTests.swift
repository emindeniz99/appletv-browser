import Foundation
import Testing

/// The browser opens http sites, and so must its own requests to them: a site's icon, a block list,
/// userscript or extension served over http, and the native player's streams. `NSAllowsArbitraryLoads`
/// allows all of that, but Apple ignores it when any key below sits beside it, and then every request
/// the app makes itself to a named http host fails with -1022
/// (docs/bugs/2026-12-07-ats-blocks-own-http-requests.md). Pages still load, so nothing on screen shows it.
@Suite struct AppTransportSecurityTests {
    /// The keys whose presence makes ATS ignore `NSAllowsArbitraryLoads` (Apple's
    /// NSAppTransportSecurity reference, "NSAllowsArbitraryLoads").
    static let overridingKeys = [
        "NSAllowsArbitraryLoadsInWebContent", "NSAllowsArbitraryLoadsForMedia", "NSAllowsLocalNetworking",
    ]

    @Test(
        "Each target that allows arbitrary loads carries no key that switches it off",
        arguments: ["Browser/Resources/Info.plist", "TopShelf/Info.plist"])
    func arbitraryLoadsIsNotSwitchedOff(path: String) throws {
        let plist = try Self.infoPlist(path)
        guard let ats = plist["NSAppTransportSecurity"] as? [String: Any],
            ats["NSAllowsArbitraryLoads"] as? Bool == true
        else { return }
        for key in Self.overridingKeys {
            #expect(ats[key] == nil, "\(path) sets \(key), so ATS ignores NSAllowsArbitraryLoads")
        }
    }

    @Test("The app allows arbitrary loads, so its own requests reach http sites as its pages do")
    func appAllowsArbitraryLoads() throws {
        let ats = try #require(
            try Self.infoPlist("Browser/Resources/Info.plist")["NSAppTransportSecurity"] as? [String: Any])
        #expect(ats["NSAllowsArbitraryLoads"] as? Bool == true)
    }

    private static func infoPlist(_ path: String) throws -> [String: Any] {
        let url = URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../../../../" + path).standardized
        let data = try Data(contentsOf: url)
        return try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    }
}
