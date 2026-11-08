//
//  ProfileTests.swift
//  BrowserUITests
//
//  Profiles keep one person's browsing apart (docs/design/profiles.md). These tests open
//  profiles with `-WBProfile <id>` and through the picker, and read what a page found from the
//  test server (`/profile-data`, which reports the cookie, localStorage and IndexedDB it sees to
//  `/profile-data/last`).
//
//  Needs the test server: `/usr/bin/python3 scripts/test-server.py --port 8200` from the
//  repository (TEST_RUNNER_WB_SERVER overrides the address). Simulator only; see
//  docs/testing.md.
//

import XCTest

nonisolated final class ProfileTests: XCTestCase {
    /// Two test profiles with fixed ids, so runs do not fill the list (four at most).
    static let alpha = "aaaaaaa1"
    static let beta = "aaaaaaa2"

    override func setUp() {
        continueAfterFailure = false
    }

    /// A profile's cookies, localStorage and IndexedDB stay its own across a kill and relaunch,
    /// and the default profile sees none of either. Without its own cookie file a profile store
    /// shared the default cookies (research note), which the first check would catch.
    @MainActor
    func testProfilesKeepSiteDataApart() {
        var app = launch(profile: Self.alpha, page: "/profile-data?set=alpha")
        expectReport(where: "the alpha profile wrote its data") { $0["ls"] == "alpha" && $0["idb"] == "alpha" }
        app.terminate()

        app = launch(profile: Self.beta, page: "/profile-data")
        let first = expectReport(where: "the beta profile read") { _ in true }
        XCTAssertFalse(first.values.contains("alpha"), "the beta profile sees the alpha profile's data: \(first)")
        app.terminate()
        app = launch(profile: Self.beta, page: "/profile-data?set=beta")
        expectReport(where: "the beta profile wrote its data") { $0["ls"] == "beta" && $0["idb"] == "beta" }
        app.terminate()

        app = launch(profile: Self.alpha, page: "/profile-data")
        let back = expectReport(where: "the alpha profile read after a relaunch") { _ in true }
        XCTAssertEqual(back["cookie"], "alpha", "the cookie the server got: \(back)")
        XCTAssertEqual(back["js"], "alpha", "document.cookie: \(back)")
        XCTAssertEqual(back["ls"], "alpha", "localStorage: \(back)")
        XCTAssertEqual(back["idb"], "alpha", "IndexedDB: \(back)")
        app.terminate()

        app = launch(profile: "default", page: "/profile-data")
        let main = expectReport(where: "the default profile read") { _ in true }
        XCTAssertFalse(
            main.values.contains("alpha") || main.values.contains("beta"),
            "the default profile sees a test profile's data: \(main)")
        app.terminate()
    }

    // MARK: Helpers

    static let surface = "browser.surface"

    var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    /// Launches the app afresh in `profile` (nil: as a normal launch decides), with `page` from
    /// the test server.
    @MainActor
    func launch(profile: String?, page: String? = nil, arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-settings.showHints", "NO", "-settings.restoreTabs", "NO"] + arguments
        if let profile { app.launchArguments += ["-WBProfile", profile] }
        if let page {
            clearReport()
            app.launchArguments += ["-WBOpenURL", server + page]
        }
        app.launch()
        return app
    }

    /// Forgets the last report, so the next one is the next page's.
    @MainActor
    func clearReport() {
        _ = fetch("/profile-data/report?ls=&idb=&js=cleared")
    }

    /// Waits up to 15 s for a report from `/profile-data` that `accepts`, and returns it.
    @MainActor
    @discardableResult
    func expectReport(
        where what: String, file: StaticString = #filePath, line: UInt = #line,
        accepts: ([String: String]) -> Bool
    ) -> [String: String] {
        let deadline = Date().addingTimeInterval(15)
        var last: [String: String] = [:]
        repeat {
            if let data = fetch("/profile-data/last"),
                let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            {
                last = object.compactMapValues { $0 as? String }
                if last["js"] != "cleared", object["at"] != nil, accepts(last) {
                    return last
                }
            }
            Thread.sleep(forTimeInterval: 0.5)
        } while Date() < deadline
        XCTFail("No report: \(what) (last: \(last)). Is the test server running at \(server)?", file: file, line: line)
        return last
    }

    @MainActor
    private func fetch(_ path: String) -> Data? {
        guard let url = URL(string: server + path) else { return nil }
        let done = XCTestExpectation(description: path)
        nonisolated(unsafe) var result: Data?
        let task = URLSession.shared.dataTask(with: url) { data, _, _ in
            result = data
            done.fulfill()
        }
        task.resume()
        _ = XCTWaiter().wait(for: [done], timeout: 5)
        return result
    }
}
