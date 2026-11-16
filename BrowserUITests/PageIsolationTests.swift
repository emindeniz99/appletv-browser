//
//  PageIsolationTests.swift
//  BrowserUITests
//
//  What the user keeps or types must stay out of the open page's reach. Two cases, each a page
//  of the test server that works against the browser and reports what it got to the server,
//  since nothing of a page shows in the accessibility tree:
//
//  - A site's hidden elements and CSS: the page must not read them (which selectors, what CSS) or
//    undo them (docs/bugs/2026-11-16-page-sees-site-rules-style.md). The test seeds the rules of
//    the server's host, `#plain` hidden and a colour for `#styled`, and opens
//    `/picker-attack?undo=1`, which looks for them in every style sheet it can reach, then
//    removes every style element and adopted sheet and sets `display: block !important` on
//    `#plain` (`/picker-attack/state`).
//  - What is typed in the address field: the search screen counts the words on the open page,
//    and the page must not see them (docs/bugs/2026-11-16-page-reads-typed-address.md).
//    `/typed-leak` replaces `String.prototype.toLowerCase` and others and reports any string
//    holding "wbtyped" (`/typed-leak/state`).
//
//  Needs the test server: `/usr/bin/python3 scripts/test-server.py --port 8200`
//  (TEST_RUNNER_WB_SERVER overrides the address). Simulator only.
//

import XCTest

nonisolated final class PageIsolationTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// The rules apply, the page finds no trace of them, and its attempt to undo them changes
    /// nothing: `#plain` stays hidden and `#styled` keeps the user's colour.
    @MainActor
    func testThePageCannotReadOrUndoItsSiteRules() throws {
        XCTAssertNotNil(reports("picker-attack", reset: true), "No test server answers at \(server)")
        let host = try XCTUnwrap(URL(string: server)?.host())
        let rules = [
            "rules": [
                ["id": UUID().uuidString, "site": host, "kind": "hide", "text": "#plain"],
                [
                    "id": UUID().uuidString, "site": host, "kind": "css",
                    "text": "#styled { color: rgb(1, 2, 3) !important; }",
                ],
            ]
        ]
        let data = try JSONSerialization.data(withJSONObject: rules)
        // UserDefaults reads `<hex>` in the argument domain as data, as the app stores the rules.
        launch(
            page: "/picker-attack?undo=1",
            extra: ["-addOns.siteRules", "<" + data.map { String(format: "%02x", $0) }.joined() + ">"])

        let undone = waitForReport("picker-attack") { $0["undone"] == "1" }
        let all = reports("picker-attack") ?? []
        let first = try XCTUnwrap(all.first { $0["undone"] == "0" }, "no report before the undo: \(all)")
        let after = try XCTUnwrap(undone, "the page never reported its undo: \(all)")
        // The rules apply…
        XCTAssertEqual(first["plain"], "none", "the hidden element shows: \(first)")
        XCTAssertEqual(first["styled"], "rgb(1, 2, 3)", "the site's CSS does not apply: \(first)")
        // …with nothing of them where the page can read it…
        XCTAssertEqual(first["rules"], "0", "the page found the site rules' style element: \(first)")
        XCTAssertEqual(first["leak"], "0", "a style sheet the page can read holds the user's selector: \(first)")
        // …and nothing the page does shows the element again or drops the CSS.
        XCTAssertEqual(after["plain"], "none", "the page showed its hidden element again: \(after)")
        XCTAssertEqual(after["styled"], "rgb(1, 2, 3)", "the page removed the site's CSS: \(after)")
        XCTAssertEqual(after["leak"], "0", "\(after)")
    }

    /// While the search screen is open over a page, the page sees nothing of what is typed.
    @MainActor
    func testThePageCannotReadWhatIsTypedInTheAddressField() throws {
        XCTAssertNotNil(reports("typed-leak", reset: true), "No test server answers at \(server)")
        let app = launch(page: "/typed-leak", extra: [])
        XCTAssertTrue(ToolbarPath.waitForTitle(app, containing: "Typed leak"), "the page did not open")
        ToolbarPath.raise(app)
        XCUIRemote.shared.press(.select)
        let typing = app.descendants(matching: .any).matching(NSPredicate(format: "hasKeyboardFocus == true"))
            .firstMatch
        XCTAssertTrue(typing.waitForExistence(timeout: 5), "the search screen took no typing")
        typing.typeText("wbtypedsecret words")
        // The count on the page runs 300 ms after the typing settles; give it well over that.
        Thread.sleep(forTimeInterval: 3)
        let seen = reports("typed-leak") ?? []
        XCTAssertTrue(seen.isEmpty, "the page read what was typed in the address field: \(seen)")
    }

    // MARK: Helpers

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    @MainActor
    @discardableResult
    private func launch(page: String, extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments =
            ["-settings.showHints", "NO", "-settings.restoreTabs", "NO", "-WBOpenURL", server + page] + extra
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        return app
    }

    /// Waits up to 30 s for a report of `name` `matching`.
    private func waitForReport(_ name: String, _ matching: ([String: String]) -> Bool) -> [String: String]? {
        let deadline = Date().addingTimeInterval(30)
        repeat {
            if let report = reports(name)?.first(where: matching) { return report }
            Thread.sleep(forTimeInterval: 0.5)
        } while Date() < deadline
        return nil
    }

    /// `/<name>/state`: what the page reported, oldest first.
    private func reports(_ name: String, reset: Bool = false) -> [[String: String]]? {
        guard let url = URL(string: server + "/\(name)/state" + (reset ? "?reset=1" : "")) else { return nil }
        let done = XCTestExpectation(description: "\(name) state")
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
