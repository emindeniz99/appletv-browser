//
//  ExtensionStyleTests.swift
//  BrowserUITests
//
//  An extension's CSS must stay out of the page's reach, as in Safari and Chrome: the page must
//  not read it (which would tell a site which extensions are installed) nor drop it
//  (docs/bugs/2026-11-16-extension-css-in-adopted-sheets.md). The test server's WB Styles
//  Extension (`/extension/styles.crx`) inserts CSS with `scripting.insertCSS` at the user and the
//  author level and into every frame, inserts and removes one more, asks for one subframe alone,
//  and has CSS-only content scripts: one whose patterns WebKit's user style sheets can hold, in
//  every frame, and one with an exclusion they cannot (`?skip=1`), which goes into the top frame
//  at commit. `/ext-styles?undo=1&next=1` looks for every rule in its style sheets, adopted
//  sheets and style elements, and its frame's, reports each box's colour to `/ext-styles/state`,
//  then removes every style element, empties `adoptedStyleSheets`, sets its own `!important`
//  colour, goes on to a new document and comes back. Nothing of a page shows in the accessibility
//  tree, so the server is the witness. The PageIsolationTests pattern.
//
//  Needs the test server (`mise run ui:only` starts one). Simulator only.
//

import XCTest

nonisolated final class ExtensionStyleTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// The colours the extension's CSS gives each box (`scripts/test-server.py`, STYLES_EXTENSION).
    private enum Colour {
        static let none = "rgb(0, 0, 0)"
        static let user = "rgb(1, 2, 3)"
        static let author = "rgb(4, 5, 6)"
        static let allFrames = "rgb(10, 11, 12)"
        static let content = "rgb(13, 14, 15)"
        static let commit = "rgb(16, 17, 18)"
    }

    /// Install in a profile of its own; then the page reads nothing of the CSS and drops none of it,
    /// a new document starts without the inserted CSS, and a private tab, where the extension is
    /// off, gets none of it.
    @MainActor
    func testThePageCannotReadOrDropAnExtensionsCSS() throws {
        XCTAssertNotNil(reports(reset: true), "No test server answers at \(server)")
        let sheet = launch(page: "/extension/styles.crx")
        let install = sheet.buttons["tvOnly.installSheet.install"]
        XCTAssertTrue(install.waitForExistence(timeout: 15), "no install sheet")
        // Cancel has focus; Install is the button above it.
        Thread.sleep(forTimeInterval: 2)
        XCUIRemote.shared.press(.up)
        Thread.sleep(forTimeInterval: 0.5)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            XCTWaiter().wait(
                for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: install)],
                timeout: 15) == .completed, "the sheet did not close")
        Thread.sleep(forTimeInterval: 2)
        sheet.terminate()

        let app = launch(page: "/ext-styles?undo=1&next=1")
        let back = wait { $0["phase"] == "back" }
        let all = reports() ?? []
        app.terminate()
        func phase(_ name: String) throws -> [String: String] {
            try XCTUnwrap(all.last { $0["phase"] == name }, "no \(name) report: \(all)")
        }
        let inserted = try phase("inserted")
        // Every way the extension's CSS goes in applies…
        XCTAssertEqual(inserted["inserted-user"], Colour.user, "insertCSS at the user level: \(inserted)")
        XCTAssertEqual(inserted["inserted-author"], Colour.author, "insertCSS at the author level: \(inserted)")
        XCTAssertEqual(inserted["all-frames"], Colour.allFrames, "insertCSS into every frame, top: \(inserted)")
        XCTAssertEqual(inserted["frame-all-frames"], Colour.allFrames, "insertCSS into every frame, frame: \(inserted)")
        XCTAssertEqual(inserted["content-css"], Colour.content, "a content script's CSS: \(inserted)")
        XCTAssertEqual(
            inserted["frame-content-css"], Colour.content, "all_frames content CSS in the frame: \(inserted)")
        XCTAssertEqual(inserted["commit-css"], Colour.commit, "the CSS that goes in at commit: \(inserted)")
        // …removeCSS takes out the sheet it names, and only that one…
        XCTAssertEqual(inserted["removed"], Colour.none, "removeCSS left its sheet: \(inserted)")
        // …a subframe alone is refused rather than styling other frames…
        let ext = all.compactMap { $0["ext"] }
        XCTAssertTrue(ext.contains("inserted"), "the extension's inserts failed: \(ext)")
        XCTAssertTrue(
            ext.contains { $0.hasPrefix("subframe-refused-Cannot insert CSS into frame 1") },
            "insertCSS into one subframe was not refused: \(ext)")
        XCTAssertEqual(inserted["frame-frame-only"], Colour.none, "\(inserted)")
        XCTAssertEqual(inserted["frame-only"], Colour.none, "CSS for one subframe styled the top frame: \(inserted)")
        // …with nothing of it where the page can read it…
        XCTAssertEqual(inserted["leak"], "0", "the page read the extension's rules: \(inserted)")
        XCTAssertEqual(inserted["adopted"], "0", "the page found adopted sheets: \(inserted)")
        // …and nothing the page does drops it.
        let undone = try phase("undone")
        for name in ["inserted-user", "inserted-author", "all-frames", "content-css", "commit-css"] {
            XCTAssertEqual(undone[name], inserted[name], "the page dropped \(name): \(undone)")
        }
        XCTAssertEqual(undone["frame-content-css"], Colour.content, "the page dropped the frame's CSS: \(undone)")
        // A new document has no inserted CSS, and the exclusion the commit path checks holds.
        let next = try phase("next")
        XCTAssertEqual(next["inserted-user"], Colour.none, "an old document's inserted CSS reached a new one: \(next)")
        XCTAssertEqual(next["all-frames"], Colour.none, "\(next)")
        XCTAssertEqual(next["content-css"], Colour.content, "content CSS on the next page: \(next)")
        XCTAssertEqual(next["commit-css"], Colour.none, "commit.css on ?skip=1, which its entry excludes: \(next)")
        XCTAssertEqual(next["leak"], "0", "\(next)")
        // Back: a page of the same site restored from the cache keeps its own CSS, as in Safari.
        let restored = try XCTUnwrap(back, "the page did not come back: \(all)")
        if restored["persisted"] == "yes" {
            XCTAssertEqual(restored["inserted-user"], Colour.user, "the restored page lost its CSS: \(restored)")
        }
        XCTAssertEqual(restored["leak"], "0", "\(restored)")

        // A private tab: the extension is off there, so none of its CSS reaches the page.
        _ = reports(reset: true)
        let privately = launch(page: "/ext-styles", extra: ["-WBTestPrivate", "YES"])
        let first = wait { $0["phase"] == "first" }
        privately.terminate()
        let page = try XCTUnwrap(first, "the private page did not report: \(reports() ?? [])")
        for name in ["inserted-user", "all-frames", "content-css", "commit-css"] {
            XCTAssertEqual(page[name], Colour.none, "\(name) reached a private tab: \(page)")
        }
    }

    // MARK: Helpers

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    @MainActor
    private func launch(page: String, extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + [
                "-settings.showHints", "NO", "-settings.restoreTabs", "NO", "-WBProfile", "5a5a0c55", "-WBOpenURL",
                server + page,
            ] + extra
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        return app
    }

    /// Waits up to 60 s for a report `matching`.
    private func wait(_ matching: ([String: String]) -> Bool) -> [String: String]? {
        let deadline = Date().addingTimeInterval(60)
        repeat {
            if let report = reports()?.first(where: matching) { return report }
            Thread.sleep(forTimeInterval: 0.5)
        } while Date() < deadline
        return nil
    }

    /// `/ext-styles/state`: what the page and the extension reported, oldest first.
    private func reports(reset: Bool = false) -> [[String: String]]? {
        guard let url = URL(string: server + "/ext-styles/state" + (reset ? "?reset=1" : "")) else { return nil }
        let done = XCTestExpectation(description: "ext-styles state")
        let box = Box()
        let task = URLSession.shared.dataTask(with: url) { data, _, _ in
            box.value = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [[String: String]] }
            done.fulfill()
        }
        task.resume()
        _ = XCTWaiter().wait(for: [done], timeout: 5)
        task.cancel()
        return box.value
    }

    /// The answer, written on URLSession's queue and read after the wait.
    nonisolated private final class Box: @unchecked Sendable {
        var value: [[String: String]]?
    }
}
