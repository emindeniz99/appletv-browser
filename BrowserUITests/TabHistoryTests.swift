//
//  TabHistoryTests.swift
//  BrowserUITests
//
//  Tab History's tree map (owner, 2026-11-09). The test server's `/hop` page walks a plan of pages
//  and Backs, then stops, so the tab has a known tree: `plan=b,~,c` leaves b on a branch above a,
//  beside c. The map is one focusable button whose label and value name the page focus is on
//  (`tabHistory.map`), so these read focus there. Tab History opens from a held Select on the
//  toolbar's Back (the old Play/Pause menu's Tab History button went in design stage 6d), and the
//  page's title, as the sidebar's tab row shows it, says which page the tab is on.
//

import XCTest

// Like FocusTransitions: the class opts out of the app's default MainActor isolation, and each
// test runs on the main actor.
nonisolated final class TabHistoryTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// The owner's complaint was the presses it took to reach a page: the map opens on the page on
    /// screen, not on the first page of the tab.
    @MainActor
    func testOpensFocusedOnCurrentPage() {
        let app = launchBranched()
        openTabHistory(app)
        expectMap(app, on: "Hop c", value: "This page", "Tab History did not open on the current page")
        XCTAssertTrue(app.descendants(matching: .any)["tabHistory.current"].exists, "the current page is not marked")
        XCTAssertEqual(
            app.descendants(matching: .any).matching(identifier: "tabHistory.page").count, 2,
            "a and b are not both on the map")
    }

    /// Up and Down go to the line above and below; Left and Right follow a line.
    @MainActor
    func testMovesAcrossLines() {
        let app = launchBranched()
        openTabHistory(app)
        expectMap(app, on: "Hop c", value: "This page", "the start")
        XCUIRemote.shared.press(.up)
        expectMap(app, on: "Hop b", value: "Another branch", "Up did not reach the branch above")
        XCUIRemote.shared.press(.down)
        expectMap(app, on: "Hop c", value: "This page", "Down did not come back to the main line")
        XCUIRemote.shared.press(.left)
        expectMap(app, on: "Hop a", value: "1 back", "Left did not follow the line back")
        XCUIRemote.shared.press(.right)
        expectMap(app, on: "Hop c", value: "This page", "Right did not follow the line forward")
        closeTabHistory(app)
    }

    /// Five plain pages in a row fold into a pill; Select opens it in place, on its last page.
    @MainActor
    func testPillOpens() {
        let app = launch(page: "/hop?p=a&plan=b,c,d,e,f,g")
        XCTAssertTrue(ToolbarPath.waitForTitle(app, containing: "Hop g", timeout: 20), "the plan did not reach g")
        openTabHistory(app)
        expectMap(app, on: "Hop g", value: "This page", "the start")
        XCUIRemote.shared.press(.left)
        expectMap(app, on: "5 pages on 127.0.0.1", value: "Folded pages", "b to f are not one pill")
        XCUIRemote.shared.press(.select)
        expectMap(app, on: "Hop f", value: "1 back", "Select did not open the pill on its last page")
        XCUIRemote.shared.press(.left)
        expectMap(app, on: "Hop e", value: "2 back", "the opened run is not a line of pages")
        XCTAssertEqual(
            app.descendants(matching: .any).matching(identifier: "tabHistory.pill").count, 0, "the pill is still there")
    }

    /// C9: a single-page site adds an entry for every view, so Back walks its views one by one.
    /// Leave This Site, beside the search field, goes to the page before the site in one press:
    /// /spa starts on localhost and pushes four views on 127.0.0.1, another site.
    @MainActor
    func testLeaveThisSite() {
        let app = launch(page: "/spa?views=4", host: "localhost")
        XCTAssertTrue(
            ToolbarPath.waitForTitle(app, containing: "SPA view 4", timeout: 20), "the site did not push 4 views")
        openTabHistory(app)
        let leave = app.buttons["tabHistory.leaveSite"].firstMatch
        XCTAssertTrue(
            leave.waitForExistence(timeout: 5), "Tab History shows no Leave This Site on a site of five pages")
        XCUIRemote.shared.press(.up)
        for _ in 0..<2 where !leave.hasFocus {
            XCUIRemote.shared.press(.right)
            Thread.sleep(forTimeInterval: 0.3)
        }
        XCTAssertTrue(leave.hasFocus, "Up then Right did not reach Leave This Site")
        XCUIRemote.shared.press(.select)
        expectFocus(app, on: Self.surface, "the page after Leave This Site")
        XCTAssertTrue(
            ToolbarPath.waitForTitle(app, containing: "SPA start"),
            "Leave This Site did not go to the page before the site")
    }

    /// The button keeps its words with everything else the header can hold: a branch in the summary, a
    /// private tab's note, a long language, and a long search. It is found by its identifier above,
    /// so that test never saw that a branch had squeezed it to a square with an arrow
    /// (docs/bugs/2026-12-23-leave-this-site-button-has-no-label.md).
    @MainActor
    func testLeaveThisSiteKeepsItsWords() {
        for (language, arguments) in [
            ("en", []), ("tr", []), ("de", ["-WBTestPrivate", "YES"]), ("ru", ["-WBTestPrivate", "YES"]),
        ] {
            let app = launch(
                page: "/spa?views=4&branch=1", host: "localhost",
                arguments: ["-AppleLanguages", "(\(language))"] + arguments)
            XCTAssertTrue(
                ToolbarPath.waitForTitle(app, containing: "SPA branch", timeout: 20), "\(language): no branch was made")
            openTabHistory(app)
            let leave = app.buttons["tabHistory.leaveSite"].firstMatch
            XCTAssertTrue(leave.waitForExistence(timeout: 5), "\(language): no Leave This Site")
            let summary = app.staticTexts["tabHistory.summary"].firstMatch
            XCTAssertTrue(summary.label.contains("·"), "\(language): no branch in the summary: \(summary.label)")
            let shot = XCTAttachment(image: XCUIScreen.main.screenshot().image)
            shot.name = "leave this site \(language)"
            shot.lifetime = .keepAlways
            add(shot)
            // One line of words beside the arrow: the arrow alone is about 110 points wide, and two
            // lines about 110 high.
            XCTAssertGreaterThan(leave.frame.width, 240, "\(language): the words are gone: \(leave.frame)")
            XCTAssertLessThan(leave.frame.height, 90, "\(language): the words take two lines: \(leave.frame)")
            XCTAssertLessThanOrEqual(leave.frame.maxX, 1842, "\(language): past the safe area: \(leave.frame)")
            app.terminate()
        }
    }

    /// The owner's rule (2026-11-09): after choosing a page on another branch, Back goes to that
    /// page's parent in the tree (a), not to the page it was chosen from (c), which is where
    /// WebKit's own Back would go.
    @MainActor
    func testBackAfterBranchGoesToTreeParent() {
        let app = launchBranched()
        openTabHistory(app)
        XCUIRemote.shared.press(.up)
        expectMap(app, on: "Hop b", value: "Another branch", "Up did not reach b")
        XCUIRemote.shared.press(.select)
        expectFocus(app, on: Self.surface, "the page after choosing b")
        XCTAssertTrue(ToolbarPath.waitForTitle(app, containing: "Hop b"), "choosing b did not open it")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(ToolbarPath.waitForTitle(app, containing: "Hop a"), "Back from b did not go to its parent a")
        // Forward goes back down the tree to b, the child visited last. It keeps the toolbar up.
        ToolbarPath.raise(app)
        choose(app, "toolbar.forward")
        // Back right after Forward would land on the page as it loads and go back again: wait,
        // then Back lowers the toolbar if it is still up.
        Thread.sleep(forTimeInterval: 1.5)
        if ToolbarPath.focusedControl(app).exists { XCUIRemote.shared.press(.menu) }
        expectFocus(app, on: Self.surface, "the page after Forward")
        XCTAssertTrue(
            ToolbarPath.waitForTitle(app, containing: "Hop b"),
            "Forward from a did not go to b: \(ToolbarPath.pageTitle(app))")
    }

    /// Play/Pause returns to the page, as everywhere (owner, 2026-11-14). It no longer opens the
    /// focused page in a new tab: that is held Select now, which a UI test cannot press
    /// (`XCUIRemote`'s long press opens no context menu); the phone's e2e check presses it as an
    /// accessibility action.
    @MainActor
    func testPlayPauseReturnsToThePage() {
        let app = launchBranched()
        openTabHistory(app)
        XCUIRemote.shared.press(.up)
        expectMap(app, on: "Hop b", value: "Another branch", "Up did not reach b")
        XCUIRemote.shared.press(.playPause)
        expectFocus(app, on: Self.surface, "the page after Play/Pause in Tab History")
        ToolbarPath.openSidebar(app)
        XCTAssertEqual(app.buttons.matching(identifier: "sidebar.tab").count, 1, "Play/Pause opened a new tab")
        XCUIRemote.shared.press(.playPause)
    }

    /// The hint bar says what each press does: holding Select opens a new tab, and it no longer says
    /// Play/Pause does.
    @MainActor
    func testHintBarNamesTheHold() {
        let app = launchBranched()
        openTabHistory(app)
        let hints = app.descendants(matching: .any)["tabHistory.hints"].firstMatch
        XCTAssertTrue(hints.waitForExistence(timeout: 5))
        XCTAssertTrue(hints.label.contains("Hold: Open in New Tab"), "the hint bar says: \(hints.label)")
        XCTAssertFalse(hints.label.contains("▶"), "the hint bar still names Play/Pause: \(hints.label)")
        XCTAssertFalse(hints.label.contains("—"), "an em dash is back in the hint bar: \(hints.label)")
    }

    /// Typing filters the pages: focus jumps to the match, the others dim, and Menu clears the
    /// search before it closes the screen.
    @MainActor
    func testSearchFilters() {
        let app = launchBranched()
        openTabHistory(app)
        expectMap(app, on: "Hop c", value: "This page", "the start")
        // b is on the top line; Up from there reaches the search field.
        XCUIRemote.shared.press(.up)
        expectMap(app, on: "Hop b", value: "Another branch", "Up did not reach b")
        XCUIRemote.shared.press(.up)
        expectFocus(app, on: "tabHistory.search", "the search field from the top line")
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 1.5)
        app.typeText("hop a")
        // Menu closes the keyboard and keeps the text; Down goes back to the map, on the match.
        XCUIRemote.shared.press(.menu)
        expectFocus(app, on: "tabHistory.search", "the search field after the keyboard closed")
        XCUIRemote.shared.press(.down)
        expectMap(app, on: "Hop a", value: "1 back", "focus did not jump to the match")
        let summary = app.descendants(matching: .any)["tabHistory.summary"].firstMatch
        XCTAssertTrue(summary.label.contains("1 page matches"), "the header says \(summary.label)")
        // Moves go between matches only: there is no other one.
        XCUIRemote.shared.press(.right)
        expectMap(app, on: "Hop a", value: "1 back", "Right left the only match")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(waitForLabel(summary, containing: "3 pages"), "Menu did not clear the search: \(summary.label)")
        expectFocus(app, on: "tabHistory.map", "the map after clearing the search")
        closeTabHistory(app)
    }

    /// Snapshots of a normal tab's pages go to the profile's Caches; a private tab's never reach
    /// the disk (owner, 2026-11-09). The normal half proves the check can see a snapshot at all.
    @MainActor
    func testPrivateTabLeavesNoSnapshotOnDisk() throws {
        let container = try XCTUnwrap(appContainer(), "the app's data container was not found")
        clearSnapshots(in: container)
        let normal = launchBranched()
        openTabHistory(normal)
        XCTAssertTrue(waitForSnapshots(in: container), "a normal tab wrote no snapshot")
        normal.terminate()

        clearSnapshots(in: container)
        let privateApp = launchBranched(arguments: ["-WBTestPrivate", "YES"])
        openTabHistory(privateApp)
        Thread.sleep(forTimeInterval: 3)
        XCTAssertEqual(snapshotFiles(in: container), [], "a private tab wrote snapshots to disk")
        XCUIRemote.shared.press(.menu)
        // The page itself was shown with its snapshot from memory (best effort, not asserted).
    }

    // MARK: Helpers

    static let surface = "browser.surface"

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    /// a, b, Back to a, c: b on a branch above a, c the current page.
    @MainActor
    private func launchBranched(arguments: [String] = []) -> XCUIApplication {
        let app = launch(page: "/hop?p=a&plan=b,~,c", arguments: arguments)
        XCTAssertTrue(ToolbarPath.waitForTitle(app, containing: "Hop c", timeout: 15), "the plan did not reach c")
        return app
    }

    @MainActor
    private func launch(page: String, host: String? = nil, arguments: [String] = []) -> XCUIApplication {
        expectServer()
        // Another host name for the same server, as another site.
        let base = host.map { server.replacingOccurrences(of: "127.0.0.1", with: $0) } ?? server
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + [
                "-settings.showHints", "NO", "-settings.restoreTabs", "NO", "-WBOpenURL", base + page,
            ] + arguments
        let extra = ProcessInfo.processInfo.environment["WB_LAUNCH_ARGS"] ?? ""
        app.launchArguments += extra.split(separator: " ").map(String.init)
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        expectFocus(app, on: Self.surface, "the page after launch", timeout: 10)
        return app
    }

    @MainActor
    private func expectServer() {
        guard let url = URL(string: server + "/hop") else { return XCTFail("not a URL: \(server)") }
        let answered = XCTestExpectation(description: "the test server answers /hop")
        let request = URLSession.shared.dataTask(with: url) { data, response, _ in
            if (response as? HTTPURLResponse)?.statusCode == 200,
                String(data: data ?? Data(), encoding: .utf8)?.contains("Hop a") == true
            {
                answered.fulfill()
            }
        }
        request.resume()
        let result = XCTWaiter().wait(for: [answered], timeout: 5)
        request.cancel()
        XCTAssertEqual(
            result, .completed,
            "No test server with /hop answers at \(server). Start /usr/bin/python3 scripts/test-server.py "
                + "--port 8200 from this checkout (docs/testing.md).")
    }

    /// A held Select on the toolbar's Back, as a held Back button in a desktop browser.
    @MainActor
    private func openTabHistory(_ app: XCUIApplication) {
        ToolbarPath.raise(app)
        let back = app.buttons["toolbar.back"].firstMatch
        for _ in 0..<6 where !back.hasFocus {
            XCUIRemote.shared.press(.left)
            Thread.sleep(forTimeInterval: 0.3)
        }
        XCTAssertTrue(back.hasFocus, "Left did not reach the toolbar's Back")
        XCUIRemote.shared.press(.select, forDuration: 1.2)
        expectFocus(app, on: "tabHistory.map", "Tab History's map")
    }

    /// Back closes Tab History onto the toolbar's Back, and Back again returns to the page.
    @MainActor
    private func closeTabHistory(_ app: XCUIApplication) {
        XCUIRemote.shared.press(.menu)
        if ToolbarPath.focusedControl(app).waitForExistence(timeout: 2) { XCUIRemote.shared.press(.menu) }
        expectFocus(app, on: Self.surface, "the page after Tab History")
    }

    /// Waits until the map has focus on the page labelled `label` (and, given, with `value`).
    @MainActor
    private func expectMap(
        _ app: XCUIApplication, on label: String, value: String? = nil, _ what: String,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let map = app.buttons["tabHistory.map"].firstMatch
        let predicate =
            value.map { NSPredicate(format: "hasFocus == true AND label == %@ AND value == %@", label, $0) }
            ?? NSPredicate(format: "hasFocus == true AND label == %@", label)
        let result = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: map)], timeout: 5)
        if result != .completed {
            print("WB-TREE-BEGIN\n\(app.debugDescription)\nWB-TREE-END")
            XCTFail(
                "\(what): the map is on \(map.label) (\(map.value as? String ?? "-")), focus \(map.hasFocus)",
                file: file, line: line)
        }
    }

    @MainActor
    private func waitForLabel(_ element: XCUIElement, containing text: String) -> Bool {
        let match = NSPredicate(format: "label CONTAINS %@", text)
        return XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: match, object: element)], timeout: 5)
            == .completed
    }

    @MainActor
    private func choose(_ app: XCUIApplication, _ identifier: String) {
        let target = app.descendants(matching: .any)[identifier].firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: 3), "\(identifier) is not on screen")
        for _ in 0..<24 {
            if target.hasFocus { break }
            guard let from = FocusLook.focused(app) else { break }
            let a = from.frame
            let b = target.frame
            let button: XCUIRemote.Button =
                b.minY >= a.maxY - 4 ? .down : b.maxY <= a.minY + 4 ? .up : b.midX > a.midX ? .right : .left
            XCUIRemote.shared.press(button)
            Thread.sleep(forTimeInterval: 0.3)
        }
        XCTAssertTrue(target.hasFocus, "could not move focus to \(identifier)")
        XCUIRemote.shared.press(.select)
    }

    @MainActor
    private func expectFocus(
        _ app: XCUIApplication, on identifier: String, _ what: String, timeout: TimeInterval = 5,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        FocusLook.wait(app, what, timeout: timeout, file: file, line: line) { $0 == identifier }
    }

    // MARK: The app's files (simulator only)

    /// The app's data container, found beside the test runner's own in the simulator.
    private func appContainer() -> URL? {
        let bundle = (Bundle(for: Self.self).bundleIdentifier ?? "").replacingOccurrences(of: ".uitests", with: "")
        let applications = URL(fileURLWithPath: NSHomeDirectory()).deletingLastPathComponent()
        let folders =
            (try? FileManager.default.contentsOfDirectory(at: applications, includingPropertiesForKeys: nil)) ?? []
        return folders.first { folder in
            let metadata = folder.appending(path: ".com.apple.mobile_container_manager.metadata.plist")
            let plist = NSDictionary(contentsOf: metadata)
            return plist?["MCMMetadataIdentifier"] as? String == bundle
        }
    }

    /// Every snapshot file in the container's profiles.
    private func snapshotFiles(in container: URL) -> [String] {
        let profiles = container.appending(path: "Library/Caches/Profiles")
        let ids = (try? FileManager.default.contentsOfDirectory(atPath: profiles.path)) ?? []
        return ids.flatMap { id in
            let folder = profiles.appending(path: "\(id)/TabSnapshots")
            return ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).map { "\(id)/\($0)" }
        }
    }

    private func clearSnapshots(in container: URL) {
        let profiles = container.appending(path: "Library/Caches/Profiles")
        for id in (try? FileManager.default.contentsOfDirectory(atPath: profiles.path)) ?? [] {
            try? FileManager.default.removeItem(at: profiles.appending(path: "\(id)/TabSnapshots"))
        }
        XCTAssertEqual(snapshotFiles(in: container), [], "the old snapshots could not be removed")
    }

    private func waitForSnapshots(in container: URL) -> Bool {
        let deadline = Date().addingTimeInterval(8)
        repeat {
            if !snapshotFiles(in: container).isEmpty { return true }
            Thread.sleep(forTimeInterval: 0.5)
        } while Date() < deadline
        return false
    }
}
