//
//  ExtensionMemoryUITests.swift
//  BrowserUITests
//
//  What an extension keeps in memory ends with the profile
//  (docs/bugs/2026-12-22-extension-memory-values-survive-profile-switch.md). The rules are
//  `ExtensionMemoryTests` in BrowserCore; this one checks that a real switch applies them. In an
//  extension of `ProfileTests`, for its helpers. The WB Quiet Extension reports to the test server
//  what `storage.session` held each time its background starts, then fills it.
//

import XCTest

extension ProfileTests {
    /// Two profiles with the same extension; a switch between them in one run starts the second
    /// profile's copy with an empty `storage.session`.
    @MainActor
    func testAnExtensionsSessionValuesStayInTheirProfile() {
        for profile in [Self.alpha, Self.beta] {
            _ = extensionReports(reset: true)
            let app = launch(profile: profile, arguments: ["-WBOpenURL", server + "/extension/quiet.crx"])
            XCTAssertTrue(
                app.buttons["tvOnly.installSheet.install"].waitForExistence(timeout: 15), "no install sheet")
            Thread.sleep(forTimeInterval: 2)
            XCUIRemote.shared.press(.up)
            Thread.sleep(forTimeInterval: 0.5)
            XCUIRemote.shared.press(.select)
            waitForExtensionReport("quiet-session-set", count: 1)
            if profile == Self.alpha { app.terminate() }
        }

        // Still in beta's run, whose extension has filled its session values: switch to alpha.
        let app = XCUIApplication()
        Thread.sleep(forTimeInterval: 2)
        _ = extensionReports(reset: true)
        ToolbarPath.openSidebar(app)
        ToolbarPath.chooseInSidebar(app, app.buttons["sidebar.profile"])
        expectFocus(app, on: "profiles.card.\(Self.beta)", "the picker, on the open profile")
        choose(app, "profiles.card.\(Self.alpha)")
        expectFocus(app, onAnyOf: ["start.first", Self.surface], "the alpha profile's first screen", timeout: 15)
        waitForExtensionReport("quiet-session-set", count: 1)
        let list = extensionReports()
        XCTAssertEqual(
            list.first { $0.hasPrefix("quiet-session-") }, "quiet-session-empty",
            "the other profile's session values came along: \(list)")
        app.terminate()
    }

    /// Waits up to 40 s until the extension has reported `what` `count` times.
    @MainActor
    private func waitForExtensionReport(
        _ what: String, count: Int, file: StaticString = #filePath, line: UInt = #line
    ) {
        for _ in 0..<40 {
            if extensionReports().filter({ $0 == what }).count >= count { return }
            Thread.sleep(forTimeInterval: 1)
        }
        XCTFail("the extension did not report \(what): \(extensionReports())", file: file, line: line)
    }

    @MainActor
    private func extensionReports(reset: Bool = false) -> [String] {
        guard let data = fetch("/test-state" + (reset ? "?reset=1" : "")),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return [] }
        return object["ext-perms"] as? [String] ?? []
    }
}
