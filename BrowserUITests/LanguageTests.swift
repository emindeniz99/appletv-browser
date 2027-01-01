//
//  LanguageTests.swift
//  BrowserUITests
//
//  Website Language and App Language do not move each other (owner, 2026-11-16;
//  docs/research/2026-11-16-language-settings.md). Both used to follow the app's AppleLanguages, so
//  choosing Türkçe for websites turned the menus Turkish too. The test server's `/languages` page
//  reports what a site receives: the Accept-Language of the page, another origin's frame, an
//  image, the page's fetch and a worker's fetch, and navigator.language(s) in the page, the frame
//  and the worker. Settings > General's first page row names the menus' language ("General" or
//  "Genel").
//
//  The second test also checks Quit Now, the only way the app applies the two: it must save the
//  tabs, bring them back on the next launch, and not look like a crash in the diagnostics log.
//
//  Needs the test server (scripts/ui/only.sh starts one; WB_SERVER overrides it). The simulator's
//  own language must be English. Simulator only.
//

import XCTest

nonisolated final class LanguageTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// Websites in Turkish, menus left in the TV's English.
    @MainActor
    func testWebsiteLanguageLeavesTheMenusAlone() {
        XCTAssertNotNil(languages(reset: true), "No test server answers at \(server); start scripts/test-server.py")
        let app = launch(["-settings.websiteLanguage", "tr-TR", "-WBOpenURL", server + "/languages"])
        expectSites(tell: "tr-TR", "tr", in: "Website Language Türkçe")
        ToolbarPath.openSettings(app)
        XCTAssertEqual(app.buttons["settings.page.general"].label, "General", "the menus left English")
        app.terminate()
    }

    /// Menus in Turkish through Settings and Quit Now; websites keep the TV's language; the tab
    /// opened before the quit is back; then the same way back to Automatic.
    @MainActor
    func testAppLanguageAppliesAfterQuitNowAndLeavesWebsitesAlone() throws {
        XCTAssertNotNil(languages(reset: true), "No test server answers at \(server); start scripts/test-server.py")
        var app = launch(["-WBOpenURL", server + "/languages"])
        let tv = try XCTUnwrap(waitForAllReports()["main"], "the page reported nothing")
        let tvLanguage = try XCTUnwrap(tv.split(separator: ",").first.map(String.init))
        XCTAssertFalse(tvLanguage.hasPrefix("tr"), "the simulator's language must be English: \(tv)")

        let container = try XCTUnwrap(appContainer(), "no container for the app")
        chooseAppLanguage(app, to: "Türkçe", direction: .right, quitAfter: true)
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 15), "Quit Now did not end the app")
        let log = logText(in: container)
        XCTAssertTrue(log.contains("Quit Now: everything saved"), "the quit did not save first")

        XCTAssertNotNil(languages(reset: true))
        app = launch([])
        // The tab the quit saved loads again (On Launch: Last Session), in the TV's language.
        expectSites(tell: tvLanguage, in: "App Language Türkçe")
        ToolbarPath.openSettings(app)
        XCTAssertEqual(app.buttons["settings.page.general"].label, "Genel", "Quit Now did not apply Türkçe")
        XCTAssertFalse(
            logText(in: container).contains("ended unexpectedly"), "Quit Now was logged as a crash at the next launch")

        // Back to Automatic, the same way: Settings is Turkish now.
        XCUIRemote.shared.press(.menu)
        Thread.sleep(forTimeInterval: 1)
        chooseAppLanguage(app, to: "Otomatik", direction: .left, quitAfter: true)
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 15), "Quit Now did not end the app")
        app = launch([])
        ToolbarPath.openSettings(app)
        XCTAssertEqual(app.buttons["settings.page.general"].label, "General", "Automatic did not bring English back")
        app.terminate()
    }

    /// App Language under Turkish menus: the list opens on Türkçe, and Italian is Italiano. Its capital
    /// followed the menus' language, which has a dotted one
    /// (docs/bugs/2026-12-23-language-names-capitalised-by-the-apps-language.md).
    @MainActor
    func testLanguagesKeepTheirOwnNamesUnderTurkishMenus() {
        let app = launch(["-AppleLanguages", "(tr)", "-settings.appLanguage", "tr"])
        ToolbarPath.openSettings(app)
        focus(app, app.buttons["settings.page.general"], file: #filePath, line: #line)
        XCUIRemote.shared.press(.select)
        focus(
            app, app.descendants(matching: .any)["settings.appLanguage"].firstMatch, file: #filePath, line: #line)
        XCUIRemote.shared.press(.select)
        let current = NSPredicate(format: "hasFocus == true AND label == 'Türkçe'")
        XCTAssertTrue(
            app.descendants(matching: .any).matching(current).firstMatch.waitForExistence(timeout: 5),
            "the list did not open on Türkçe")
        XCTAssertTrue(app.buttons["Italiano"].exists, "Italian is not listed as Italiano")
        XCTAssertFalse(app.buttons["İtaliano"].exists, "Italian has the Turkish capital")
        app.terminate()
    }

    /// A choice in App Language's list goes back to its row, also when the choice adds Quit Now under it
    /// or takes it away. Focus came back on Ad Blocking or on Website Language
    /// (docs/bugs/2026-12-24-focus-leaves-app-language-after-a-choice.md).
    @MainActor
    func testFocusComesBackToAppLanguageAfterAChoice() {
        let app = launch([])
        ToolbarPath.openSettings(app)
        focus(app, app.buttons["settings.page.general"], file: #filePath, line: #line)
        XCUIRemote.shared.press(.select)
        let row = app.descendants(matching: .any)["settings.appLanguage"].firstMatch
        // Quit Now comes with the first, stays with the second and goes with the third.
        var lost: [String] = []
        for name in ["Deutsch", "Türkçe", "English"] {
            focus(app, row, file: #filePath, line: #line)
            XCUIRemote.shared.press(.select)
            focus(app, app.buttons[name].firstMatch, file: #filePath, line: #line)
            XCUIRemote.shared.press(.select)
            Thread.sleep(forTimeInterval: 2)
            XCTAssertTrue(row.label.contains(name), "\(name) was not chosen: \(row.label)")
            if !ToolbarPath.hasFocus(app, row) {
                lost.append("after \(name): \(FocusLook.focused(app)?.label ?? "nothing")")
            }
        }
        XCTAssertEqual(lost, [], "the focus is not on App Language")
        app.terminate()
    }

    // MARK: Helpers

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    @MainActor
    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = TestLaunch.arguments + ["-settings.showHints", "NO"] + arguments
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        return app
    }

    /// Opens Settings > General (closing Settings first if it is open), steps App Language until
    /// its row shows `target`, and checks Quit Now shows only once the choice differs from this
    /// run: on the way right from Automatic, English, which an English TV already shows, offers no
    /// Quit Now. The row is found by its value, not a count of steps, because the choices are
    /// every language the app ships, in the order of their names (docs/localization.md).
    @MainActor
    private func chooseAppLanguage(
        _ app: XCUIApplication, to target: String, direction: XCUIRemote.Button, quitAfter: Bool,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        if !app.buttons["settings.page.general"].exists { ToolbarPath.openSettings(app, file: file, line: line) }
        focus(app, app.buttons["settings.page.general"], file: file, line: line)
        XCUIRemote.shared.press(.select)
        let row = app.descendants(matching: .any)["settings.appLanguage"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "no App Language row", file: file, line: line)
        focus(app, row, file: file, line: line)
        let quit = app.buttons["settings.quitNow"]
        XCTAssertFalse(quit.exists, "Quit Now before anything changed", file: file, line: line)
        for _ in 0..<15 where !row.label.contains(target) {
            XCUIRemote.shared.press(direction)
            Thread.sleep(forTimeInterval: 0.6)
            if direction == .right, row.label.contains("English"), !row.label.contains("Automatic") {
                XCTAssertFalse(quit.exists, "Quit Now for English, which this run shows", file: file, line: line)
            }
        }
        XCTAssertTrue(
            row.label.contains(target), "App Language never showed \(target): \(row.label)", file: file, line: line)
        XCTAssertTrue(quit.waitForExistence(timeout: 3), "no Quit Now after the change", file: file, line: line)
        guard quitAfter else { return }
        focus(app, quit, file: file, line: line)
        XCUIRemote.shared.press(.select)
    }

    /// Moves focus down (or up) the screen until `element`, or the Form cell around it, has it.
    @MainActor
    private func focus(_ app: XCUIApplication, _ element: XCUIElement, file: StaticString, line: UInt) {
        XCTAssertTrue(element.waitForExistence(timeout: 5), "\(element) is not on screen", file: file, line: line)
        for _ in 0..<20 {
            if ToolbarPath.hasFocus(app, element) { return }
            let focused = FocusLook.focusedCell(app)?.frame
            let down = focused.map { element.frame.midY >= $0.midY } ?? true
            XCUIRemote.shared.press(down ? .down : .up)
            Thread.sleep(forTimeInterval: 0.4)
        }
        print("WB-TREE-BEGIN\n\(app.debugDescription)\nWB-TREE-END")
        XCTAssertTrue(ToolbarPath.hasFocus(app, element), "could not move focus to \(element)", file: file, line: line)
    }

    /// Every request and scope of `/languages` names `tag` (and its language, as WebKit sends it).
    @MainActor
    private func expectSites(
        tell tag: String, _ base: String? = nil, in what: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        let reports = waitForAllReports()
        let language = base ?? String(tag.prefix { $0 != "-" })
        let header = language == tag ? tag : "\(tag),\(language);q=0.9"
        for request in ["main", "frame", "image", "main-fetch", "frame-fetch", "worker-fetch"] {
            XCTAssertEqual(reports[request], header, "\(what): \(request)'s Accept-Language", file: file, line: line)
        }
        for scope in ["nav-main", "nav-frame", "nav-worker"] {
            XCTAssertEqual(reports[scope], "\(tag)|\(tag)", "\(what): \(scope)", file: file, line: line)
        }
    }

    /// `/languages/state` once every request and scope has reported, or what came within 25 s.
    @MainActor
    private func waitForAllReports() -> [String: String] {
        let all = [
            "main", "frame", "image", "main-fetch", "frame-fetch", "worker-fetch", "nav-main", "nav-frame",
            "nav-worker",
        ]
        var seen: [String: String] = [:]
        let deadline = Date().addingTimeInterval(25)
        repeat {
            seen = languages() ?? [:]
            if Set(seen.keys).isSuperset(of: all) { break }
            Thread.sleep(forTimeInterval: 0.5)
        } while Date() < deadline
        return seen
    }

    /// `/languages/state` (`?reset=1` through `/test-state` empties it).
    private func languages(reset: Bool = false) -> [String: String]? {
        let path = reset ? "/test-state?reset=1" : "/languages/state"
        guard let url = URL(string: server + path) else { return nil }
        let done = XCTestExpectation(description: "languages state")
        let box = Box()
        let task = URLSession.shared.dataTask(with: url) { data, _, _ in
            let object = data.flatMap { try? JSONSerialization.jsonObject(with: $0) }
            box.value = (object as? [String: String]) ?? (object != nil ? [:] : nil)
            done.fulfill()
        }
        task.resume()
        _ = XCTWaiter().wait(for: [done], timeout: 5)
        task.cancel()
        return box.value
    }

    nonisolated private final class Box: @unchecked Sendable {
        var value: [String: String]?
    }

    /// The app's data container, as TabPreviewTests finds it, for the diagnostics log.
    private func appContainer() -> URL? {
        let bundle = (Bundle(for: Self.self).bundleIdentifier ?? "").replacingOccurrences(of: ".uitests", with: "")
        let applications = URL(fileURLWithPath: NSHomeDirectory()).deletingLastPathComponent()
        let folders =
            (try? FileManager.default.contentsOfDirectory(at: applications, includingPropertiesForKeys: nil)) ?? []
        return folders.first { folder in
            let metadata = folder.appending(path: ".com.apple.mobile_container_manager.metadata.plist")
            return NSDictionary(contentsOf: metadata)?["MCMMetadataIdentifier"] as? String == bundle
        }
    }

    private func logText(in container: URL) -> String {
        let folder = container.appending(path: "Library/Caches/Diagnostics")
        return ["wb.1.log", "wb.log"].compactMap {
            try? String(contentsOf: folder.appending(path: $0), encoding: .utf8)
        }
        .joined()
    }
}
