//
//  KeysPage.swift
//  BrowserUITests
//
//  The test server's `/keys` page (docs/test-pages.md): it lists every key it gets, with
//  isTrusted, and counts clicks on a big button in the middle of the screen, where the pointer
//  starts. `PointerFadeTests` and `KeyModeTests` read it through `/test-state`. Needs the test
//  server (`mise run ui:only` starts one).
//

import XCTest

nonisolated enum KeysPage {
    static var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    static let surface = "browser.surface"

    /// Launches the app on `/keys` + `query`, its page in Pointer Mode `pointerMode` unless the
    /// arguments say otherwise.
    @MainActor
    static func launch(query: String = "", arguments: [String] = []) -> XCUIApplication {
        XCTAssertNotNil(
            state(reset: true), "No test server answers at \(server); start scripts/test-server.py (docs/testing.md)")
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + ["-settings.showHints", "NO", "-settings.restoreTabs", "NO"]
            + ["-WBOpenURL", server + "/keys" + query] + arguments
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        FocusLook.wait(app, "the page after launch", timeout: 10) { $0 == surface }
        XCTAssertNotNil(waitForState { $0["clicks"] != nil }, "the keys page did not load")
        return app
    }

    /// `/test-state` from the server.
    static func state(reset: Bool = false) -> [String: Any]? {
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

    private final class Box: @unchecked Sendable {
        var value: [String: Any]?
    }

    /// The page's latest state: `clicks`, `scrollY`, `active`.
    static func pageState() -> [String: String] {
        (state()?["keys"] as? [String: Any] ?? [:]).compactMapValues { $0 as? String }
    }

    /// Every key event the page and its frame reported, in order.
    static func events() -> [[String: String]] {
        (state()?["keys-events"] as? [[String: Any]] ?? []).map { $0.compactMapValues { $0 as? String } }
    }

    /// Waits until the page's state is accepted, at most `timeout` seconds.
    static func waitForState(timeout: TimeInterval = 10, _ accepts: ([String: String]) -> Bool) -> [String: String]? {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            let current = pageState()
            if accepts(current) { return current }
            Thread.sleep(forTimeInterval: 0.3)
        } while Date() < deadline
        return nil
    }

    /// Waits until the key events are accepted, at most `timeout` seconds, and returns them.
    static func waitForEvents(
        timeout: TimeInterval = 10, _ accepts: ([[String: String]]) -> Bool
    ) -> [[String: String]] {
        let deadline = Date().addingTimeInterval(timeout)
        var seen: [[String: String]] = []
        repeat {
            seen = events()
            if accepts(seen) { return seen }
            Thread.sleep(forTimeInterval: 0.3)
        } while Date() < deadline
        return seen
    }
}
