//
//  CookieBannerTests.swift
//  BrowserUITests
//
//  Answer Cookie Banners on a notice that offers no choice. Some autoconsent rules "reject" such a
//  notice by pressing its only button (OK, close, a lone accept), which acknowledges it and on some
//  sites stores consent (docs/audits/2026-12-04-autoconsent-18.13.0.md, findings 2 and 3). Under
//  Reject, the default, the app disables those rules and the notice stays; under Reject or Dismiss
//  it is pressed. `/cookie-notice` is such a notice, known to the generic `cookie-disclaimer-close`
//  rule, and reports a press of its close button (`/cookie-notice/state`).
//
//  The script itself goes only into pages it answers on: with the setting Off, or the site switched
//  off, it would wait in every frame for an answer that never comes, at about 3 ms a frame
//  (docs/research/2026-12-17-injected-script-size.md). The frame probe says whether a frame has it.
//
//  Needs the test server: `/usr/bin/python3 scripts/test-server.py --port 8200`
//  (TEST_RUNNER_WB_SERVER overrides the address). Simulator only.
//

import BrowserRemote
import XCTest

nonisolated final class CookieBannerTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// The same page in both modes: Reject or Dismiss presses the close button within the page's
    /// 10 s window, which shows the rule finds the notice in that time; Reject leaves it through
    /// the whole window. The "not pressed" side rests on that fixed window, the page's `done`.
    @MainActor
    func testANoticeWithoutAChoiceIsDismissedOnlyWhenAsked() throws {
        let dismiss = try noticeReports(mode: "rejectOrDismiss")
        XCTAssertNotNil(
            dismiss.first { $0["step"] == "clicked" }, "Reject or Dismiss did not press the notice: \(dismiss)")
        XCTAssertEqual(dismiss.last { $0["step"] == "done" }?["display"], "none", "\(dismiss)")

        let reject = try noticeReports(mode: "reject")
        XCTAssertNil(reject.first { $0["step"] == "clicked" }, "Reject pressed the notice's only button: \(reject)")
        XCTAssertEqual(reject.last { $0["step"] == "done" }?["display"], "block", "\(reject)")
    }

    /// The two ways to a banner that is not hidden in advance: a rule that knows it (`?known=1`), and
    /// the heuristic, which reads the page for a pop-up no rule knows and presses only a button that
    /// says reject. Both must go on working without autoconsent's scan of the page's text
    /// (docs/bugs/2026-12-23-cookie-text-scan-keeps-the-page-busy.md).
    @MainActor
    func testBannersAreRejectedByARuleAndByTheHeuristic() throws {
        for page in ["/cookie-banner?known=1", "/cookie-banner"] {
            let all = try noticeReports(page: page, until: "chosen", mode: "reject")
            XCTAssertEqual(all.filter { $0["step"] == "chosen" }.map { $0["choice"] }, ["reject"], "\(page): \(all)")
        }
    }

    /// A site's own banner, then Google's Funding Choices dialog 2 s later. autoconsent's rules answered
    /// both until 19.4.0, which took the second answer out of them and put it behind a setting that is off
    /// unless the app turns it on.
    @MainActor
    func testGooglesDialogAfterTheSitesOwnBannerIsRejectedToo() throws {
        let all = try noticeReports(page: "/cookie-banner?known=1&then=google", until: "google", mode: "reject")
        XCTAssertEqual(all.filter { $0["step"] == "chosen" }.map { $0["choice"] }, ["reject"], "\(all)")
        XCTAssertEqual(
            all.filter { $0["step"] == "google" }.map { $0["choice"] }, ["fc-cta-do-not-consent"], "\(all)")
    }

    /// Without the launch argument the profile gets the default, which is Reject.
    @MainActor
    func testRejectIsTheDefault() throws {
        let reports = try noticeReports(mode: nil)
        XCTAssertNil(reports.first { $0["step"] == "clicked" }, "the default pressed the notice: \(reports)")
    }

    /// The setting decides at each load whether a page gets the script, and the site's own switch
    /// wins over it: Off leaves it out; Reject or Dismiss, chosen on the phone, brings it back with
    /// the next load, which then answers the notice; This Site's switch turned off leaves it out of
    /// that site's next load, and the notice stays. Before 2026-12-17 every frame got the script
    /// whatever the setting, and the first and last loads said `consent=yes`.
    @MainActor
    func testTheScriptGoesOnlyIntoPagesItAnswers() async throws {
        XCTAssertNotNil(reports(reset: true), "No test server answers at \(server)")
        let host = try XCTUnwrap(URL(string: server)?.host())
        let app = XCUIApplication()
        // A fresh install has its data container only once it has run.
        app.launchArguments = TestLaunch.arguments + ["-WBProfile", "default"]
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        app.terminate()
        let container = try XCTUnwrap(appContainer(), "the app's data container was not found")
        for file in logFiles(container) { try? FileManager.default.removeItem(at: file) }
        let secret = RemotePairing.generate()
        app.launchArguments =
            TestLaunch.arguments + [
                "-settings.showHints", "NO", "-settings.restoreTabs", "NO", "-settings.blockAds", "NO",
                "-WBOpenURL", server + "/cookie-notice", "-WBProfile", "default", "-settings.cookieBanners", "off",
                "-WBFrameProbe", "YES", "-WBPhoneRemoteSecret", Base64URL.encode(secret.secret),
            ] + PhoneClient.portArguments
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        defer { app.terminate() }
        let ready = "Frame main \(host): dom ready "

        let off = try XCTUnwrap(waitForLine(ready, number: 1, in: container), "the page never loaded")
        XCTAssertTrue(off.hasSuffix(" consent=no"), "Off gave the page the script: \(off)")

        var phone: PhoneClient?
        for _ in 0..<10 where phone == nil {
            phone = await PhoneClient.connect(secret)
            if phone == nil { try await Task.sleep(for: .milliseconds(500)) }
        }
        let client = try XCTUnwrap(phone, "the test phone could not connect")
        defer { client.close() }
        await client.send(["t": "set", "op": "set", "id": "cookieBanners", "value": "rejectOrDismiss"])
        XCTAssertNotNil(
            waitForLine("A phone changed the setting cookieBanners", number: 1, in: container),
            "the phone did not change the setting")
        XCTAssertNotNil(reports(reset: true))
        await client.send(["t": "open", "text": server + "/cookie-notice"])
        let on = try XCTUnwrap(waitForLine(ready, number: 2, in: container), "the page did not load again")
        XCTAssertTrue(on.hasSuffix(" consent=yes"), "Reject or Dismiss left the script out: \(on)")
        let answered = try noticeDone()
        XCTAssertNotNil(answered.first { $0["step"] == "clicked" }, "the notice was not answered: \(answered)")

        // This Site's switch reloads the page.
        XCTAssertNotNil(reports(reset: true))
        await client.send(["t": "site", "key": "cookieBanners", "value": "off"])
        let siteOff = try XCTUnwrap(waitForLine(ready, number: 3, in: container), "the page did not reload")
        XCTAssertTrue(siteOff.hasSuffix(" consent=no"), "the site switched off still got the script: \(siteOff)")
        let left = try noticeDone()
        XCTAssertNil(left.first { $0["step"] == "clicked" }, "the site switched off was answered: \(left)")

        // The other tests of this class launch on the same install: the site on again, the default mode.
        await client.send(["t": "site", "key": "cookieBanners", "value": "on"])
        await client.send(["t": "set", "op": "set", "id": "cookieBanners", "value": "reject"])
        XCTAssertNotNil(
            waitForLine("A phone changed the setting cookieBanners", number: 2, in: container),
            "the setting was not put back")
    }

    // MARK: Helpers

    /// The `/cookie-notice` reports once the page is done (10 s after its load).
    @MainActor
    private func noticeDone() throws -> [[String: String]] {
        let deadline = Date().addingTimeInterval(60)
        var all: [[String: String]] = []
        repeat {
            all = reports() ?? []
            if all.contains(where: { $0["step"] == "done" }) { break }
            Thread.sleep(forTimeInterval: 0.5)
        } while Date() < deadline
        XCTAssertNotNil(all.first { $0["step"] == "done" }, "the page never finished: \(all)")
        return all
    }

    /// The `number`th line of the diagnostics log that contains `text`, waiting up to 60 s for it.
    private func waitForLine(_ text: String, number: Int, in container: URL) -> String? {
        let deadline = Date().addingTimeInterval(60)
        repeat {
            let lines = logFiles(container).compactMap { try? String(contentsOf: $0, encoding: .utf8) }.joined()
                .split(separator: "\n").filter { $0.contains(text) }
            if lines.count >= number { return String(lines[number - 1]) }
            Thread.sleep(forTimeInterval: 0.5)
        } while Date() < deadline
        return nil
    }

    /// The app's data container, as ClosedPagesTests finds it.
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

    /// The diagnostics log, older file first.
    private func logFiles(_ container: URL) -> [URL] {
        let folder = container.appending(path: "Library/Caches/Diagnostics")
        return [folder.appending(path: "wb.1.log"), folder.appending(path: "wb.log")]
    }

    /// Opens `page` with Answer Cookie Banners at `mode` (the default when nil) and returns its
    /// reports once it sent the step `last` (`/cookie-notice` is done 10 s after its load). Blocking is
    /// off: the block lists' cookie notices list may hide the notice itself, and autoconsent answers
    /// only what it sees.
    @MainActor
    private func noticeReports(
        page: String = "/cookie-notice", until last: String = "done", mode: String?
    ) throws -> [[String: String]] {
        XCTAssertNotNil(reports(reset: true), "No test server answers at \(server)")
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + [
                "-settings.showHints", "NO", "-settings.restoreTabs", "NO", "-settings.blockAds", "NO",
                "-WBOpenURL", server + page, "-WBProfile", "default",
            ] + (mode.map { ["-settings.cookieBanners", $0] } ?? [])
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        let deadline = Date().addingTimeInterval(60)
        var all: [[String: String]] = []
        repeat {
            all = reports() ?? []
            if all.contains(where: { $0["step"] == last }) { break }
            Thread.sleep(forTimeInterval: 0.5)
        } while Date() < deadline
        print("\(page) \(mode ?? "default"): \(all)")
        XCTAssertNotNil(all.first { $0["step"] == last }, "the page never finished: \(all)")
        app.terminate()
        return all
    }

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    /// `/cookie-notice/state`: what the page reported, oldest first.
    private func reports(reset: Bool = false) -> [[String: String]]? {
        guard let url = URL(string: server + "/cookie-notice/state" + (reset ? "?reset=1" : "")) else { return nil }
        let done = XCTestExpectation(description: "cookie-notice state")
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
