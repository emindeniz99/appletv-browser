//
//  ExtensionPermissionsTests.swift
//  BrowserUITests
//
//  What an extension may reach is what its permissions give it, and nothing more
//  (docs/engine.md, Extensions; found by the 2026-11-15 publishing checks). The test server's WB
//  Permissions Extension (`/extension/perms.crx`) has a host permission for 127.0.0.1 only, an
//  optional one for localhost (the same server, never granted here), no `tabs` permission, and is
//  off in private tabs. It tries what those do not allow and reports each try to the server, which
//  lists the reports in /test-state's "ext-perms"; nothing of a page shows in the accessibility
//  tree, so the server is the witness. Bugs: docs/bugs/2026-11-15-extension-optional-permissions-granted.md,
//  docs/bugs/2026-11-15-extension-reaches-private-tab.md, docs/bugs/2026-11-15-extension-fetch-redirect.md
//  and docs/bugs/2026-11-15-extension-tabs-without-permission.md. The WB Quiet Extension
//  (`/extension/quiet.crx`) asks for even less
//  (docs/bugs/2026-12-22-extension-reads-tab-addresses-through-webnavigation.md).
//
//  Needs the test server (`mise run ui:only` starts one). Simulator only.
//

import XCTest

nonisolated final class ExtensionPermissionsTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// Two launches in a test profile of their own: the install with its normal tabs, then a
    /// private tab. Then every report is checked at once.
    @MainActor
    func testAnExtensionReachesOnlyWhatItsPermissionsGive() {
        _ = state(reset: true)

        // 1. Install. The background hears onInstalled, makes its tries, opens a normal tab on
        // localhost (which only its optional permission names) and one on 127.0.0.1, and probes.
        let first = launch(["-WBOpenURL", server + "/extension/perms.crx"])
        install(first)
        XCTAssertTrue(wait(for: "page-control"), "the background did not open its tabs: \(reports())")
        XCTAssertTrue(wait(for: "probed-1"), "the background did not probe: \(reports())")
        Thread.sleep(forTimeInterval: 3)
        first.terminate()

        // 2. A private tab, the only tab with a page. The extension is off in private tabs; its
        // background starts at launch and probes again.
        let second = launch(["-WBTestPrivate", "YES", "-WBOpenURL", server + "/ext-perms/page?kind=private"])
        XCTAssertTrue(wait(for: "page-private"), "the private page did not load: \(reports())")
        XCTAssertTrue(wait(for: "probed-1", after: "page-private"), "the background did not probe: \(reports())")
        Thread.sleep(forTimeInterval: 4)
        second.terminate()

        let list = reports()
        // Host permissions: a script registered for <all_urls> runs where the host permission reaches, never
        // on localhost; the optional localhost permission is withheld until granted.
        XCTAssertTrue(list.contains("registered"), "registerContentScripts failed: \(list)")
        XCTAssertTrue(
            list.contains("registered-ran-127.0.0.1"), "the registered script did not run where allowed: \(list)")
        XCTAssertFalse(
            list.contains("registered-ran-localhost"), "a registered script ran past the host permissions: \(list)")
        XCTAssertTrue(list.contains("contains-optional-false"), "an optional permission read as granted: \(list)")
        XCTAssertFalse(
            list.contains { $0.hasPrefix("getall-") && $0.contains("localhost") },
            "permissions.getAll listed an optional origin nobody granted: \(list)")
        // Redirects: the redirect to localhost is refused before localhost is asked.
        XCTAssertTrue(
            list.contains("redirect-refused"), "a fetch followed a redirect past the host permissions: \(list)")
        XCTAssertFalse(list.contains("secret-served-localhost"), "the redirect reached localhost: \(list)")
        // Without `tabs`, a tab outside the host permissions shows neither address nor title.
        XCTAssertFalse(
            list.contains { $0.hasPrefix("query-") && $0.contains("kind=normal") },
            "tabs.query gave a tab's address without the tabs permission: \(list)")
        XCTAssertTrue(
            list.contains { $0.hasPrefix("query-") && $0.contains("kind=control") },
            "tabs.query hid the address of a tab the host permission covers: \(list)")
        // Private tabs: the private tab is neither read, reloaded nor navigated.
        let afterPrivate = list.drop { $0 != "page-private" }
        XCTAssertEqual(afterPrivate.filter { $0 == "page-private" }.count, 1, "the private tab loaded again: \(list)")
        XCTAssertFalse(afterPrivate.contains { $0.hasPrefix("frame-") }, "webNavigation read the private tab: \(list)")
        XCTAssertFalse(
            afterPrivate.contains { $0.hasPrefix("reloaded-") }, "tabs.reload reached the private tab: \(list)")
        XCTAssertFalse(afterPrivate.contains("page-moved-active"), "tabs.update moved the private tab: \(list)")
        XCTAssertFalse(afterPrivate.contains("moved-active"), "tabs.update answered for the private tab: \(list)")
        XCTAssertFalse(afterPrivate.contains("page-moved-by-id"), "tabs.update by id moved the private tab: \(list)")
    }

    /// An extension that never asked for `webNavigation` counts tab numbers up and asks for each
    /// one's address. Until 2026-12-22 it got every normal tab's, query included.
    @MainActor
    func testAnExtensionWithoutWebNavigationReadsNoTabsAddress() {
        _ = state(reset: true)
        let first = launch(["-WBOpenURL", server + "/extension/quiet.crx"])
        install(first)
        XCTAssertTrue(wait(for: "quiet-probed-0"), "the background did not start: \(reports())")
        first.terminate()

        // The next launch opens a normal tab; the background starts by itself 8 s in and probes.
        _ = state(reset: true)
        let second = launch(["-WBOpenURL", server + "/ext-perms/page?kind=normal"])
        XCTAssertTrue(wait(for: "page-normal"), "the page did not load: \(reports())")
        XCTAssertTrue(wait(for: "quiet-probed-1", after: "page-normal"), "no probe: \(reports())")
        Thread.sleep(forTimeInterval: 3)
        second.terminate()
        // Its own lines: the other test's extension, in the same profile, may read this tab.
        let list = reports().filter { $0.hasPrefix("quiet-") }
        XCTAssertFalse(list.contains { $0.contains("kind=normal") }, "the tab's address went to it: \(list)")
        XCTAssertTrue(list.contains("quiet-getFrame-refused"), "getFrame was not refused: \(list)")
        XCTAssertTrue(list.contains("quiet-getAllFrames-refused"), "getAllFrames was not refused: \(list)")
    }

    // MARK: Helpers

    /// Presses Install on the sheet a `.crx` address opens.
    @MainActor
    private func install(_ app: XCUIApplication) {
        XCTAssertTrue(app.buttons["tvOnly.installSheet.install"].waitForExistence(timeout: 15), "no install sheet")
        Thread.sleep(forTimeInterval: 2)
        XCUIRemote.shared.press(.up)
        Thread.sleep(forTimeInterval: 0.5)
        XCUIRemote.shared.press(.select)
    }

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    @MainActor
    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + [
                "-settings.showHints", "NO", "-settings.restoreTabs", "NO", "-WBProfile", "5a5a0005",
            ] + arguments
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        return app
    }

    /// Waits up to 40 s for a report starting with `prefix`, after the first `after` when given.
    private func wait(for prefix: String, after: String? = nil) -> Bool {
        for _ in 0..<40 {
            var list = reports()[...]
            if let after { list = list.drop { $0 != after } }
            if list.contains(where: { $0.hasPrefix(prefix) }) { return true }
            Thread.sleep(forTimeInterval: 1)
        }
        return false
    }

    private func reports() -> [String] {
        (state(reset: false)?["ext-perms"] as? [String]) ?? []
    }

    private func state(reset: Bool) -> [String: Any]? {
        guard let url = URL(string: server + "/test-state" + (reset ? "?reset=1" : "")) else { return nil }
        let done = XCTestExpectation(description: "test state")
        let box = Box()
        let task = URLSession.shared.dataTask(with: url) { data, _, _ in
            box.value = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            done.fulfill()
        }
        task.resume()
        _ = XCTWaiter().wait(for: [done], timeout: 5)
        task.cancel()
        return box.value
    }

    /// The answer, written on URLSession's queue and read after the wait.
    nonisolated private final class Box: @unchecked Sendable {
        var value: [String: Any]?
    }
}
