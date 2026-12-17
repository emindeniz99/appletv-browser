//
//  UserAgentTests.swift
//  BrowserUITests
//
//  What a page reads about the browser in each Request Websites As mode (docs/engine.md, User
//  agent), on the test server's `/agent` page: navigator.userAgent in the page and in another
//  origin's frame, the User-Agent header, navigator.platform, no navigator.userAgentData and no
//  Client Hints. The strings are built in BrowserCore (`SafariAgentTests` there); this checks that
//  WebKit sends them and that the page sees one browser, not two. The expected Safari version is
//  this simulator's system version, read here, so the test cannot pass with a stale constant.
//
//  Needs the test server: `/usr/bin/python3 scripts/test-server.py --port 8200`
//  (TEST_RUNNER_WB_SERVER overrides the address; scripts/ui/only.sh starts one). Simulator only.
//

import XCTest

nonisolated final class UserAgentTests: XCTestCase {
    /// Safari's version on this system: since Safari 26 the OS release's.
    private static let safari: String = {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let base = "\(os.majorVersion).\(os.minorVersion)"
        return os.patchVersion > 0 ? "\(base).\(os.patchVersion)" : base
    }()

    /// WebKit's own string on tvOS, what Apple TV mode sends: Mac Safari's without Safari's part.
    private static let webKitOwn =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko)"

    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testDesktopIsMacSafari() {
        expect(
            mode: "desktop", agent: Self.webKitOwn + " Version/\(Self.safari) Safari/605.1.15", platform: "MacIntel")
    }

    @MainActor
    func testIPhoneIsIOSSafari() {
        expect(
            mode: "iPhone",
            agent:
                "Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/\(Self.safari) Mobile/15E148 Safari/604.1",
            platform: "iPhone")
    }

    @MainActor
    func testIPadIsIPadSafari() {
        expect(
            mode: "iPad",
            agent:
                "Mozilla/5.0 (iPad; CPU OS 18_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/\(Self.safari) Mobile/15E148 Safari/604.1",
            platform: "iPad")
    }

    /// Apple TV sends WebKit's own string. Until 2026-11-15 no page loaded at all in this mode
    /// (docs/bugs/2026-11-15-apple-tv-agent-load-loop.md). Its platform part is also what Desktop
    /// builds on: if a tvOS update changes WebKit's frozen tokens, this fails and Desktop needs a look.
    @MainActor
    func testAppleTVIsWebKitsOwn() {
        expect(mode: "appleTV", agent: Self.webKitOwn, platform: "MacIntel")
    }

    // MARK: Helpers

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    /// Launches on `/agent` in `mode` and checks the document's header, and the page's and the
    /// frame's reports.
    @MainActor
    private func expect(
        mode: String, agent: String, platform: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertNotNil(reports(reset: true), "No test server answers at \(server); start scripts/test-server.py")
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + [
                "-settings.showHints", "NO", "-settings.restoreTabs", "NO", "-settings.userAgent", mode,
                "-WBOpenURL", server + "/agent",
            ]
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        var seen: [[String: String]] = []
        let deadline = Date().addingTimeInterval(20)
        repeat {
            seen = reports() ?? []
            if Set(seen.compactMap { $0["where"] }).isSuperset(of: ["document", "main", "frame"]) { break }
            Thread.sleep(forTimeInterval: 0.5)
        } while Date() < deadline
        app.terminate()
        for place in ["document", "main", "frame"] {
            guard let report = seen.first(where: { $0["where"] == place }) else {
                XCTFail("\(mode): no report from \(place): \(seen)", file: file, line: line)
                continue
            }
            XCTAssertEqual(report["header"], agent, "\(mode), \(place): the User-Agent header", file: file, line: line)
            XCTAssertEqual(
                report["hints"], "{}", "\(mode), \(place): Safari sends no Client Hints", file: file, line: line)
            guard place != "document" else { continue }
            XCTAssertEqual(report["ua"], agent, "\(mode), \(place): navigator.userAgent", file: file, line: line)
            XCTAssertEqual(
                report["platform"], platform, "\(mode), \(place): navigator.platform", file: file, line: line)
            XCTAssertEqual(
                report["uad"], "absent", "\(mode), \(place): Safari has no userAgentData", file: file, line: line)
        }
    }

    /// `/agent/state`: what the page and the requests reported.
    private func reports(reset: Bool = false) -> [[String: String]]? {
        guard let url = URL(string: server + "/agent/state" + (reset ? "?reset=1" : "")) else { return nil }
        let done = XCTestExpectation(description: "agent state")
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
