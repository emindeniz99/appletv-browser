//
//  ExtensionMemoryUITests.swift
//  BrowserUITests
//
//  What an extension keeps in memory ends with the profile
//  (docs/bugs/2026-12-22-extension-memory-values-survive-profile-switch.md), and what it stored in a
//  private tab reaches private tabs only. The rules are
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
        // Two requests, sent one after the other, that can reach the server in either order.
        waitForExtensionReport("quiet-session-empty", count: 1)
        waitForExtensionReport("quiet-session-set", count: 1)
        let list = extensionReports()
        XCTAssertEqual(
            list.filter { $0.hasPrefix("quiet-session-") && $0 != "quiet-session-set" }, ["quiet-session-empty"],
            "the other profile's session values came along: \(list)")
        app.terminate()
    }

    /// What an extension stores in a private tab stays with private tabs: `storage.onChanged` brought it
    /// to the background page, which lives on and may keep it
    /// (docs/bugs/2026-12-23-extension-hears-what-a-private-tab-stored.md). The WB Store Extension
    /// stores its page's value and reports each change it hears. A normal tab's change still reaches the
    /// background, the control that shows the event works.
    @MainActor
    func testWhatAnExtensionStoresInAPrivateTabStaysThere() {
        _ = extensionReports(reset: true)
        var app = launch(profile: Self.alpha, arguments: ["-WBOpenURL", server + "/extension/store.crx"])
        XCTAssertTrue(app.buttons["tvOnly.installSheet.install"].waitForExistence(timeout: 15), "no install sheet")
        Thread.sleep(forTimeInterval: 2)
        XCUIRemote.shared.press(.up)
        Thread.sleep(forTimeInterval: 0.5)
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 3)
        // On in private tabs, in Settings > General > Extensions > WB Store Extension.
        ToolbarPath.openSettings(app)
        openSettingsPage(app, "General")
        for row in ["Extensions", "WB Store Extension", "In Private Tabs"] {
            let focused = NSPredicate(format: "hasFocus == true AND label BEGINSWITH %@", row)
            XCTAssertTrue(pressDown(app, until: focused, presses: 60), "Settings has no \(row)")
            XCUIRemote.shared.press(.select)
            Thread.sleep(forTimeInterval: 1.5)
        }
        app.terminate()

        app = launch(profile: Self.alpha, arguments: ["-WBOpenURL", server + "/ext-store?value=normal"])
        waitForExtensionReport("store-done-normal", count: 1)
        app.terminate()
        app = launch(
            profile: Self.alpha,
            arguments: ["-WBTestPrivate", "YES", "-WBOpenURL", server + "/ext-store?value=secret"])
        waitForExtensionReport("store-done-secret", count: 1)
        app.terminate()

        let list = extensionReports()
        for heard in ["local-normal-l", "session-normal-s"] {
            XCTAssertTrue(
                list.contains("store-background-heard-" + heard), "a normal tab's change did not arrive: \(list)")
        }
        for heard in ["local-secret-l", "session-secret-s"] {
            XCTAssertTrue(list.contains("store-tab-heard-" + heard), "the private tab missed its own change: \(list)")
        }
        XCTAssertFalse(
            list.contains { $0.hasPrefix("store-background-heard-") && $0.contains("secret") },
            "the background page heard what a private tab stored: \(list)")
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
