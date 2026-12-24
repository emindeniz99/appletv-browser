//
//  PageIsolationTests.swift
//  BrowserUITests
//
//  What the user keeps, types, installs or looks for must stay out of the open page's reach.
//  Seven cases, each a page of the test server that works against the browser and reports what it
//  got to the server, since nothing of a page shows in the accessibility tree:
//
//  - The block lists' CSS rules: the page must not read them (which rules, so roughly which lists)
//    or undo them (docs/bugs/2026-11-16-page-sees-advanced-css.md), and each document must get
//    its own host's and path's rules, across sites, back and while a page is being left.
//    `/advanced-css/a` with test rules from `-WBTestAdvancedRules` (`/advanced-css/state`).
//    The block lists themselves: a page that starts a load of another site keeps its own site's
//    blocking for its requests while it waits, and the new page has its own from its first
//    request (docs/bugs/2026-12-04-pending-load-reaches-old-page.md; `/pending-blocking`).
//    The toolbar names the page on screen, not the site its own load waits for
//    (docs/bugs/2026-12-07-toolbar-names-pending-load.md; `/pending-blocking?s=12`).
//  - A site's hidden elements and CSS: the page must not read them (which selectors, what CSS) or
//    undo them (docs/bugs/2026-11-16-page-sees-site-rules-style.md). The test seeds the rules of
//    the server's host, `#plain` hidden and a colour for `#styled`, and opens
//    `/picker-attack?undo=1`, which looks for them in every style sheet it can reach, then
//    removes every style element and adopted sheet and sets `display: block !important` on
//    `#plain` (`/picker-attack/state`). A site's CSS that loads an address is left out, so no
//    visit tells that address (docs/bugs/2026-12-03-site-css-loads-addresses.md; `/site-css`).
//  - What is typed in the address field: the search screen counts the words on the open page,
//    and the page must not see them (docs/bugs/2026-11-16-page-reads-typed-address.md).
//    `/typed-leak` replaces `String.prototype.toLowerCase` and others and reports any string
//    holding "wbtyped" (`/typed-leak/state`).
//  - A userscript among the page's scripts: two sites in one launch must find no name of it on
//    their windows, nor be handed one (docs/bugs/2026-11-16-userscript-hook-name-links-sites.md),
//    nor read its hook or secret in its source through `caller`
//    (docs/bugs/2026-12-03-userscript-wrapper-source-through-caller.md). `/userscripts/hooks`
//    reports what it found (`/userscripts/hooks/state`); `/userscripts/frames` does the same in a
//    frame it prepared before the frame's first document came
//    (docs/bugs/2026-12-03-prepared-frame-reads-launch-names.md).
//  - What Find on Page looks for: the page must not see the words, the matches, the current one
//    or that Find is open (docs/bugs/2026-11-16-find-on-page-shows-query.md). `/find-watch`
//    reports every change to its DOM, its selection and its custom highlights
//    (`/find-watch/state`).
//  - The browser itself: no page may find a name, handler or replaced function of the browser's
//    scripts that says which browser it runs in, beyond the video shim's few functions (and, in a
//    frame with a video, the subtitle hook's four readers), nor a mark on its video while the
//    native player shows it, and its windows still open tabs only after a click
//    (docs/bugs/2026-11-21-bootstrap-names-identify-browser.md,
//    docs/bugs/2026-11-21-video-bridge-names-identify-browser.md). `/browser-names` reports what it
//    found (`/browser-names/state`). `?prepared=1` does it in a frame it prepared before the
//    frame's first document came, where the video shim takes the page's built-ins: what it reads
//    there must link no two loads, and what it sends must not count as a press of the remote
//    (docs/bugs/2026-12-03-prepared-frame-reads-launch-names.md).
//  - How Answer Cookie Banners hides a banner, before it answers it or for good where it can
//    only hide it: the page must not see it, and a hidden banner stays hidden after Back
//    (docs/bugs/2026-11-21-cookie-answerer-prehide-visible.md). `/cookie-prehide` watches its DOM
//    and style sheets, and samples a banner autoconsent knows (`/cookie-prehide/state`).
//
//  Needs the test server: `/usr/bin/python3 scripts/test-server.py --port 8200`
//  (TEST_RUNNER_WB_SERVER overrides the address). Simulator only.
//

import BrowserRemote
import XCTest

nonisolated final class PageIsolationTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// A page of 127.0.0.1, where blocking is on, starts a load of localhost, where the user turned
    /// it off, which answers 6 s later. Meanwhile it asks an address the test rule blocks, by an
    /// image, a fetch and a new frame: none may get through. Until 2026-12-04 the lists followed
    /// the page being loaded, so all three did
    /// (docs/bugs/2026-12-04-pending-load-reaches-old-page.md). The page on localhost then asks
    /// it as its first subresource and after its load, and both get through: its own choice from
    /// its first request. Its last report is the barrier.
    @MainActor
    func testAPageLeavingForASiteWithBlockingOffKeepsItsBlocking() throws {
        let seen = try pendingBlocking(start: "")
        XCTAssertEqual(seen.hits.filter { $0.hasPrefix("a") }, [], "the page on screen lost its blocking: \(seen)")
        XCTAssertEqual(Set(seen.hits), ["b-first", "b-late"], "the page with blocking off was blocked: \(seen)")
    }

    /// The other way: a page of localhost (blocking off) starts a load of 127.0.0.1 (on). Its own
    /// requests meanwhile get through, as its site's choice says, and the new page is blocked
    /// from its first request.
    @MainActor
    func testAPageLeavingForASiteWithBlockingOnIsBlockedFromItsFirstRequest() throws {
        let seen = try pendingBlocking(start: "other")
        XCTAssertEqual(Set(seen.hits.filter { $0.hasPrefix("b") }), [], "the new page was not blocked: \(seen)")
        XCTAssertTrue(
            Set(seen.hits).isSuperset(of: ["a", "a-fetch", "a-frame"]),
            "the page on screen was blocked though its site's blocking is off: \(seen)")
    }

    /// `/pending-blocking` (docs/test-pages.md) in Guest, with My Filters blocking its target and
    /// blocking off for localhost: the targets that got through, once the second page reported.
    @MainActor
    private func pendingBlocking(start: String) throws -> (hits: [String], all: [[String: String]]) {
        XCTAssertNotNil(reports("pending-blocking", reset: true), "No test server answers at \(server)")
        let filters = Data(#"{"t":"/pending-blocking/target","on":true}"#.utf8)
        let off = Data(#"{"hosts":["localhost"]}"#.utf8)
        func hex(_ data: Data) -> String { "<" + data.map { String(format: "%02x", $0) }.joined() + ">" }
        launch(
            page: "/pending-blocking?wait=0" + (start.isEmpty ? "" : "&start=\(start)"),
            extra: ["-WBProfile", "guest", "-blocking.myFilters", hex(filters), "-blocking.offSites", hex(off)])
        let done = waitForReport("pending-blocking", timeout: 240) { $0["done"] == "b" }
        let all = reports("pending-blocking") ?? []
        XCTAssertNotNil(done, "the second page never reported: \(all)")
        let hits = all.compactMap { $0["hit"] == "1" ? $0["from"] : nil }.filter { $0 != "probe" }
        return (hits, all)
    }

    /// A page of 127.0.0.1 sends itself to localhost, which answers 12 s later. Meanwhile the page
    /// stays on screen and running, so the toolbar must name it, not the site it waits for: a
    /// page could otherwise sit under the name and lock of any site that never answers. Before
    /// 2026-12-08 the toolbar named localhost at once
    /// (docs/bugs/2026-12-07-toolbar-names-pending-load.md). Once localhost's page commits, the
    /// toolbar names it.
    @MainActor
    func testThePageOnScreenKeepsItsNameWhileItsOwnLoadWaits() throws {
        XCTAssertNotNil(reports("pending-blocking", reset: true), "No test server answers at \(server)")
        let host = try XCTUnwrap(URL(string: server)?.host())
        XCTAssertEqual(host, "127.0.0.1", "the page must leave for the server's other name")
        let app = launch(page: "/pending-blocking?s=12", extra: [])
        // The page reports `done=a` 2.7 s after it started the load of localhost.
        XCTAssertNotNil(waitForReport("pending-blocking") { $0["done"] == "a" }, "the page never reported")
        XCTAssertNil(
            reports("pending-blocking")?.first { $0["done"] == "b" }, "localhost answered before the check")
        XCUIRemote.shared.press(.menu)
        FocusLook.wait(app, "the toolbar over the waiting page", timeout: 5) { $0 == "toolbar.address" }
        let waiting = app.buttons["toolbar.address"].label
        XCTAssertTrue(waiting.contains("127.0.0.1"), "the toolbar does not name the page on screen: \(waiting)")
        XCTAssertFalse(waiting.contains("localhost"), "the toolbar names the load the page started: \(waiting)")

        XCTAssertNotNil(
            waitForReport("pending-blocking", timeout: 30) { $0["done"] == "b" }, "localhost's page never loaded")
        let address = app.buttons["toolbar.address"]
        let arrived = NSPredicate(format: "label CONTAINS 'localhost'")
        XCTAssertEqual(
            XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: arrived, object: address)], timeout: 5),
            .completed, "the toolbar does not name the page that committed: \(address.label)")
    }

    /// The rules apply, the page finds no trace of them, and its attempt to undo them changes
    /// nothing: `#plain` stays hidden and `#styled` keeps the user's colour.
    @MainActor
    func testThePageCannotReadOrUndoItsSiteRules() throws {
        XCTAssertNotNil(reports("picker-attack", reset: true), "No test server answers at \(server)")
        let host = try XCTUnwrap(URL(string: server)?.host())
        launch(page: "/picker-attack?undo=1", extra: try seededRules(host: host))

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

    /// Site CSS kept before the address check (or restored from a backup) that gives `#styled` a
    /// background from the test server: the sheet is built without it, so the page shows the
    /// colour from the other rule and no background, and the server never hears the address.
    /// Until 2026-12-04 every visit asked it, private tabs too, and a paired phone could write it
    /// (docs/bugs/2026-12-03-site-css-loads-addresses.md). The colour is the barrier: it proves
    /// the site's sheet was built and applied before the page reported.
    @MainActor
    func testStoredSiteCSSThatLoadsAnAddressIsLeftOut() throws {
        XCTAssertNotNil(reports("site-css", reset: true), "No test server answers at \(server)")
        let host = try XCTUnwrap(URL(string: server)?.host())
        let seen = server + "/site-css/seen?from=stored"
        launch(
            page: "/site-css",
            extra: try storedRules([
                ["site": host, "kind": "css", "text": "#styled { color: rgb(1, 2, 3) !important; }"],
                ["site": host, "kind": "css", "text": "#styled { background-image: url(\(seen)) !important; }"],
            ]))
        let report = try XCTUnwrap(
            waitForReport("site-css") { $0["color"] != nil }, "the page never reported: \(reports("site-css") ?? [])")
        XCTAssertEqual(report["color"], "rgb(1, 2, 3)", "the site's sheet did not apply: \(report)")
        XCTAssertEqual(report["image"], "none", "the sheet gave the page a background from an address: \(report)")
        XCTAssertFalse(
            (reports("site-css") ?? []).contains { $0["seen"] != nil },
            "the site's CSS asked the address: \(reports("site-css") ?? [])")
    }

    /// The rules reach an open page as soon as they change, with no script in the page: Unhide
    /// All on the phone shows `#plain` again on the page already open, saving the site's CSS
    /// empty takes its colour off `#styled`, and saving new CSS gives it another.
    @MainActor
    func testAChangeFromThePhoneReachesTheOpenPageAtOnce() async throws {
        XCTAssertNotNil(reports("picker-attack", reset: true), "No test server answers at \(server)")
        let host = try XCTUnwrap(URL(string: server)?.host())
        let secret = RemotePairing.generate()
        let app = launch(
            page: "/picker-attack",
            extra: try seededRules(host: host) + ["-WBPhoneRemoteSecret", Base64URL.encode(secret.secret)]
                + PhoneClient.portArguments)
        let surface = app.descendants(matching: .any)["browser.surface"].firstMatch
        XCTAssertTrue(ToolbarPath.waitForFocus(on: surface, timeout: 10), "the page did not open")
        let hidden = waitForReport("picker-attack") { $0["plain"] == "none" && $0["styled"] == "rgb(1, 2, 3)" }
        XCTAssertNotNil(hidden, "the rules did not apply: \(reports("picker-attack") ?? [])")
        var phone: PhoneClient?
        for _ in 0..<10 where phone == nil {
            phone = await PhoneClient.connect(secret)
            if phone == nil { try await Task.sleep(for: .milliseconds(500)) }
        }
        let client = try XCTUnwrap(phone, "the test phone could not connect")
        defer { client.close() }
        await client.send(["t": "addons", "op": "unhide", "site": host, "all": true])
        let unhidden = await client.next("notice", timeout: 10)
        XCTAssertEqual(unhidden?["code"] as? String, "unhidden", "Unhide All: \(unhidden ?? [:])")
        await client.send(["t": "addons", "op": "css", "site": host, "css": ""])
        let removed = await client.next("notice", timeout: 10)
        XCTAssertEqual(removed?["code"] as? String, "site-css-removed", "the empty CSS: \(removed ?? [:])")
        let shown = waitForReport("picker-attack") { $0["plain"] == "block" && $0["styled"] != "rgb(1, 2, 3)" }
        XCTAssertNotNil(shown, "the open page kept the old rules: \(reports("picker-attack") ?? [])")
        // A new rule reaches the open page the same way (the picker's Hide goes this path too).
        await client.send([
            "t": "addons", "op": "css", "site": host, "css": "#styled { color: rgb(4, 5, 6) !important; }",
        ])
        let saved = await client.next("notice", timeout: 10)
        XCTAssertEqual(saved?["code"] as? String, "site-css-saved", "the new CSS: \(saved ?? [:])")
        let restyled = waitForReport("picker-attack") { $0["styled"] == "rgb(4, 5, 6)" }
        XCTAssertNotNil(restyled, "the open page did not take the new CSS: \(reports("picker-attack") ?? [])")
        XCTAssertTrue((reports("picker-attack") ?? []).allSatisfy { $0["leak"] == "0" && $0["rules"] == "0" })
    }

    /// The block lists' CSS rules (`#$#` with a body) apply, the page finds none of them in any style
    /// sheet it can reach, and removing every style and rule it can reach changes nothing
    /// (docs/bugs/2026-11-16-page-sees-advanced-css.md). Before the fix they were a `style` element
    /// of the page: `leak=1`, and after the undo `#site` showed again. A malformed rule (an open
    /// block, parenthesis or comment) drops only itself: the well-formed ones listed after it all
    /// apply. The rules sit at the author level, where an inline `!important` still shows an
    /// element (`forced`): the rule guard measures what a hiding rule hid that way.
    @MainActor
    func testThePageCannotReadOrUndoTheBlockListsCSS() throws {
        XCTAssertNotNil(reports("advanced-css", reset: true), "No test server answers at \(server)")
        launch(page: "/advanced-css/a?undo=1", extra: Self.advancedRules)
        let undone = waitForReport("advanced-css", timeout: Self.engineWait) { $0["step"] == "undone" }
        let all = reports("advanced-css") ?? []
        let first = try XCTUnwrap(all.first { $0["step"] == "load" }, "no report from the page: \(all)")
        let after = try XCTUnwrap(undone, "the page never reported its undo: \(all)")
        XCTAssertEqual(first["host"], "127.0.0.1", "\(first)")
        // The rules apply, only on their own host and path…
        XCTAssertEqual(first["site"], "none", "the host's rule does not apply: \(first)")
        XCTAssertEqual(first["path"], "none", "the path's rule does not apply: \(first)")
        XCTAssertEqual(first["other"], "block", "another host's rule applies here: \(first)")
        XCTAssertEqual(first["ok"], "4", "a malformed rule took well-formed ones with it: \(first)")
        XCTAssertEqual(first["forced"], "block", "the lists' CSS is not at the author level: \(first)")
        // …with nothing of them where the page can read it…
        XCTAssertEqual(first["leak"], "0", "a style sheet the page can read holds the lists' CSS: \(first)")
        // …and nothing the page removes shows what they hid.
        XCTAssertEqual(after["site"], "none", "the page undid the lists' CSS: \(after)")
        XCTAssertEqual(after["path"], "none", "the page undid the lists' CSS: \(after)")
        XCTAssertEqual(after["ok"], "4", "the page undid the lists' CSS: \(after)")
        XCTAssertEqual(after["leak"], "0", "\(after)")
    }

    /// The lists' CSS follows each document, not the tab's address: a page of the server's other
    /// host gets only that host's rule, and back on the first page, through WebKit's back-forward
    /// cache or a new load, its own rules apply again (wBlock found Safari dropping inserted
    /// sheets on a cross-site commit and missing after a back-forward restore).
    @MainActor
    func testTheBlockListsCSSFollowsEachPageAcrossSitesAndBack() throws {
        XCTAssertNotNil(reports("advanced-css", reset: true), "No test server answers at \(server)")
        let url = try XCTUnwrap(URL(string: server))
        let port = url.port.map { ":\($0)" } ?? ""
        let other = "http://localhost\(port)/advanced-css/b?back=1"
        launch(page: "/advanced-css/a?go=" + Self.queryValue(other), extra: Self.advancedRules)
        let back = waitForReport("advanced-css", timeout: Self.engineWait) {
            $0["part"] == "a" && ($0["step"] == "pageshow" || $0["nav"] == "back_forward")
        }
        let all = reports("advanced-css") ?? []
        let first = try XCTUnwrap(all.first { $0["part"] == "a" && $0["step"] == "load" }, "\(all)")
        let away = try XCTUnwrap(all.first { $0["part"] == "b" && $0["step"] == "load" }, "never reached b: \(all)")
        let restored = try XCTUnwrap(back, "never came back to a: \(all)")
        XCTAssertEqual(first["host"], "127.0.0.1", "\(first)")
        XCTAssertEqual(away["host"], "localhost", "\(away)")
        XCTAssertEqual(first["site"], "none", "\(first)")
        XCTAssertEqual(first["other"], "block", "\(first)")
        // The other host's page: its own rule, none of the first host's.
        XCTAssertEqual(away["other"], "none", "the other host's rule does not apply on it: \(away)")
        XCTAssertEqual(away["site"], "block", "the first host's rules apply on another host: \(away)")
        XCTAssertEqual(away["ok"], "0", "the first host's rules apply on another host: \(away)")
        XCTAssertEqual(away["path"], "block", "\(away)")
        XCTAssertEqual(away["leak"], "0", "\(away)")
        // Back: the first page's rules again, and still none the page can read.
        XCTAssertEqual(restored["site"], "none", "the first page lost its rules after coming back: \(restored)")
        XCTAssertEqual(restored["path"], "none", "the first page lost its rules after coming back: \(restored)")
        XCTAssertEqual(restored["ok"], "4", "the first page lost its rules after coming back: \(restored)")
        XCTAssertEqual(restored["other"], "block", "the other host's rule followed it back: \(restored)")
        XCTAssertEqual(restored["leak"], "0", "\(restored)")
    }

    /// The page being left keeps its rules until the next document commits, its path's rule too,
    /// while a slow page of the same host loads (`/advanced-css/hang` answers after 8 s); and the
    /// rule the lists give that path alone (`$path=/advanced-css/a`) does not apply to the new
    /// page at the host's other path once it commits.
    @MainActor
    func testThePageBeingLeftKeepsItsCSSAndAPathRuleStaysOnItsPath() throws {
        XCTAssertNotNil(reports("advanced-css", reset: true), "No test server answers at \(server)")
        launch(page: "/advanced-css/a?go=" + Self.queryValue("/advanced-css/hang?wait=8"), extra: Self.advancedRules)
        let arrived = waitForReport("advanced-css", timeout: Self.engineWait) {
            $0["part"] == "hang" && $0["step"] == "load"
        }
        let all = reports("advanced-css") ?? []
        let next = try XCTUnwrap(arrived, "the slow page never loaded: \(all)")
        let leaving = try XCTUnwrap(all.firstIndex { $0["part"] == "a" && $0["step"] == "leaving" }, "\(all)")
        // Every look of the first page after it started to leave still has its rules.
        for report in all[leaving...] where report["part"] == "a" {
            XCTAssertEqual(report["site"], "none", "the page being left lost its rules: \(report)")
            XCTAssertEqual(report["path"], "none", "the page being left lost its path's rule: \(report)")
            XCTAssertEqual(report["ok"], "4", "the page being left lost its rules: \(report)")
        }
        // Its look never changed while it waited (the page reports each change).
        XCTAssertFalse(all[leaving...].contains { $0["part"] == "a" && $0["step"] == "look" }, "\(all)")
        // The new page: the host's rules, not the other path's.
        XCTAssertEqual(next["site"], "none", "the host's rules do not apply on its other path: \(next)")
        XCTAssertEqual(next["ok"], "4", "the host's rules do not apply on its other path: \(next)")
        XCTAssertEqual(next["path"], "block", "a rule for one path applies on another: \(next)")
        XCTAssertEqual(next["leak"], "0", "\(next)")
    }

    /// On a WebKit without user style sheets the lists' CSS does not apply, and nothing of it
    /// goes into the page instead: no style element, no rule the page can read. The rest of the
    /// lists still works (the engine's scriptlet ran), and the app runs on. `-WBTestNoUserStyleSheets`
    /// stands in for that WebKit.
    @MainActor
    func testWithoutUserStyleSheetsTheListsCSSStaysOutOfThePage() throws {
        XCTAssertNotNil(reports("advanced-css", reset: true), "No test server answers at \(server)")
        launch(page: "/advanced-css/a", extra: Self.advancedRules + ["-WBTestNoUserStyleSheets", "YES"])
        let first = try XCTUnwrap(
            waitForReport("advanced-css", timeout: Self.engineWait) { $0["step"] == "load" },
            "no report: \(reports("advanced-css") ?? [])")
        XCTAssertEqual(first["ready"], "1", "the engine never came: \(first)")
        XCTAssertEqual(first["site"], "block", "the lists' CSS applied without user style sheets: \(first)")
        XCTAssertEqual(first["ok"], "0", "\(first)")
        XCTAssertEqual(first["leak"], "0", "the lists' CSS went into the page instead: \(first)")
    }

    /// The test rules for `/advanced-css` (docs/test-pages.md, row 12g), through the same converter
    /// and engine as the lists' rules. The well-formed rules come after the malformed ones, as the
    /// engine keeps their order (`AdvancedRulesEngineTests`).
    private static let advancedRules: [String] =
        [
            // Says the engine is there, so the page knows to wait for it (it reloads until then).
            // uBO's syntax: the launch from XCUITest loses single quotes (seen 2026-11-21).
            "127.0.0.1,localhost##+js(set-constant, wbAdvReady, true)",
            "127.0.0.1#$#.wb-adv-site { display: none !important; }",
            "localhost#$#.wb-adv-other { display: none !important; }",
            "[$path=/advanced-css/a]127.0.0.1#$#.wb-adv-path { display: none !important; }",
            "127.0.0.1#$#.wb-adv-forced { display: none !important; }",
            // The converter takes a `#$#` rule only when it ends with `}`; this one leaves its first
            // block open all the same.
            "127.0.0.1#$#.wb-adv-open { display: none !important; .wb-adv-x { }",
            "127.0.0.1#$#.wb-adv-ok1 { display: none !important; }",
            "127.0.0.1#$#.wb-adv-paren:not(.x { display: none !important; }",
            "127.0.0.1#$#.wb-adv-ok2 { display: none !important; }",
            "127.0.0.1#$#.wb-adv-comment /* { display: none !important; }",
            "127.0.0.1#$#.wb-adv-ok3 { display: none !important; }",
            "127.0.0.1#$#.wb-adv-ok4 { display: none !important; }",
        ].flatMap { ["-WBTestAdvancedRules", $0] } + ["-settings.cookieBanners", "off"]

    /// How long the `/advanced-css` tests wait for a report: the page first waits for the engine,
    /// which a launch with test rules builds (4 to 30 s in the simulator on 2026-11-21).
    private static let engineWait: TimeInterval = 75

    private static func queryValue(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? text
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

    /// A userscript among the page's scripts must leave the page nothing to recognise it by
    /// (docs/bugs/2026-11-16-userscript-hook-name-links-sites.md). Its reply hook was a property of
    /// `window` whose name held a token made once per launch, so `Object.getOwnPropertyNames` gave
    /// every site the same name until the app restarted. WB Reply Hook Sample runs after the
    /// page's scripts and asks for its tab object; `/userscripts/hooks` on the server's two names,
    /// one after the other in one launch, replaces what the bridge passes through before anything
    /// runs. Neither finds a new name or symbol on its window, neither is handed a name of the
    /// script's channel, and both get the script's answer, so the hook works where the page cannot
    /// see it. The page also walks `caller` up from the built-ins the script's address check calls:
    /// until 2026-12-04 that check and the script's wrapper were sloppy-mode functions, so the walk
    /// reached the wrapper and its source gave the hook's name and the secret, the same on every
    /// site in a launch (docs/bugs/2026-12-03-userscript-wrapper-source-through-caller.md).
    @MainActor
    func testTwoSitesFindNoNameOfAPageWorldScript() throws {
        XCTAssertNotNil(reports("userscripts/hooks", reset: true), "No test server answers at \(server)")
        // A test profile of its own, so the pool simulator's default profile keeps no add-on.
        let profile = ["-WBProfile", "5a5a0006"]
        installUserscript("/userscripts/hooks.user.js", extra: profile)

        launch(page: "/userscripts/hooks?step=1", extra: profile)
        let second = waitForReport("userscripts/hooks") { $0["step"] == "2" }
        let all = reports("userscripts/hooks") ?? []
        XCTAssertNotNil(second, "the second site never reported: \(all)")
        XCTAssertEqual(Set(all.compactMap { $0["host"] }).count, 2, "not two sites: \(all)")
        for report in all {
            XCTAssertEqual(report["answered"], "1", "the script got no answer through its hook: \(report)")
            XCTAssertEqual(report["added"], "[]", "the page found a new name on its window: \(report)")
            XCTAssertEqual(report["symbols"], "0", "the page found a new symbol on its window: \(report)")
            XCTAssertEqual(report["caught"], "[]", "the page was handed a name of the script's channel: \(report)")
        }
    }

    /// C44: a userscript among the page's scripts hears full screen through
    /// `GM_addFullscreenListener`, the page's element full screen from the document's own events
    /// and the browser's video player from the app, which the page's `fullscreenchange` never
    /// tells. WB Full Screen Sample reports each change from `/fullscreen?anyclick=1`, where a
    /// click asks for player 1's full screen: the native player opens over the full-screen page,
    /// and Back closes both.
    @MainActor
    func testAUserscriptHearsThePlayerAndThePageGoFullScreen() throws {
        XCTAssertNotNil(reports("userscripts/hooks", reset: true), "No test server answers at \(server)")
        let profile = ["-WBProfile", "5a5a0044"]
        installUserscript("/userscripts/fullscreen.user.js", extra: profile)

        // The pointer, which starts in the middle of the page, clicks; smart focus would not.
        let app = launch(page: "/fullscreen?anyclick=1", extra: profile + ["-settings.pointerMode", "pointer"])
        func events() -> [String] {
            (reports("userscripts/hooks") ?? []).filter { $0["kind"] == "fullscreen" }.compactMap { $0["event"] }
        }
        func heard(_ event: String) -> Bool {
            waitForReport("userscripts/hooks", timeout: 15) { $0["kind"] == "fullscreen" && $0["event"] == event }
                != nil
        }
        XCTAssertTrue(heard("started"), "the script did not run on the page")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(heard("player-true"), "the script did not hear the native player open: \(events())")
        XCTAssertTrue(heard("page-true"), "the script did not hear the page go full screen: \(events())")
        Thread.sleep(forTimeInterval: 2)
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(heard("player-false"), "the script did not hear the native player close: \(events())")
        XCTAssertTrue(heard("page-false"), "the script did not hear the page leave full screen: \(events())")
        let events = events()
        // Each change once: WebKit's standard and prefixed events make one page change.
        XCTAssertEqual(events.filter { $0 == "page-true" }.count, 1, "\(events)")
        XCTAssertEqual(events.filter { $0 == "player-true" }.count, 1, "\(events)")
        app.terminate()
    }

    /// A page can prepare a frame's window before the frame's first document comes: until a
    /// same-origin `src` answers, the frame holds WebKit's first empty document, which gets no user
    /// scripts, and WebKit keeps its window for the document that comes. A userscript among the
    /// page's scripts from document start, in frames too (WB Frame Hook Sample), then takes the
    /// page's built-ins there, and the page reads the name of its handler
    /// (docs/bugs/2026-12-03-prepared-frame-reads-launch-names.md). Until 2026-12-04 that name held
    /// a token made once per launch and the script's install id, so two sites compared it, and the
    /// script's wrapper gave its hook and secret through `caller`. `/userscripts/frames` on the
    /// server's two names, one after the other, must share no part of what it read, read no hook
    /// or secret, and the script must still get its answer in the frame.
    @MainActor
    func testAPreparedFrameGetsNoLaunchNameOfAUserscript() throws {
        XCTAssertNotNil(reports("userscripts/hooks", reset: true), "No test server answers at \(server)")
        let profile = ["-WBProfile", "5a5a0007"]
        installUserscript("/userscripts/frames.user.js", extra: profile)

        launch(page: "/userscripts/frames?step=1", extra: profile)
        let second = waitForReport("userscripts/hooks", timeout: 40) { $0["kind"] == "frames" && $0["step"] == "2" }
        let all = (reports("userscripts/hooks") ?? []).filter { $0["kind"] == "frames" }
        XCTAssertNotNil(second, "the second site never reported: \(all)")
        XCTAssertEqual(Set(all.compactMap { $0["host"] }).count, 2, "not two sites: \(all)")
        for report in all {
            XCTAssertEqual(report["marked"], "1", "WebKit did not keep the prepared window: \(report)")
            XCTAssertEqual(report["answered"], "1", "the script got no answer in the prepared frame: \(report)")
            XCTAssertEqual(report["hook"], "0", "the page read the script's hook or secret: \(report)")
        }
        let parts = try all.map { Set(try Self.strings($0["parts"])) }
        XCTAssertEqual(parts.count, 2, "\(all)")
        XCTAssertTrue(
            parts.first?.isDisjoint(with: parts.last ?? []) ?? false,
            "two sites read a name with a part in common: \(all)")
    }

    /// The video shim in a frame the page prepared before its first document came takes the page's
    /// built-ins, so the page reads the channel the shim tells the browser's worlds with
    /// (docs/bugs/2026-12-03-prepared-frame-reads-launch-names.md). Until 2026-12-04 the channel
    /// was made once per launch: the same in every tab, private tab and profile, so two sites
    /// compared it, and the page could send the media session chain's tell itself, which the app
    /// took for a press of Play/Pause (two within half a second raised the toolbar, one let
    /// Autoplay > Block's site play). `/browser-names?prepared=1` reads the channel on one site,
    /// then on the server's other name, then on the first again: no two of the three loads may
    /// read the same channel, and the presses each sends must not raise the toolbar.
    @MainActor
    func testAPreparedFrameLinksNothingAndFakesNoPress() throws {
        XCTAssertNotNil(reports("browser-names", reset: true), "No test server answers at \(server)")
        let app = launch(page: "/browser-names?prepared=1", extra: [])
        let address = app.descendants(matching: .any)["toolbar.address"].firstMatch
        for step in ["1", "2", "3"] {
            let report = waitForReport("browser-names", timeout: 20) { $0["kind"] == "prepared" && $0["step"] == step }
            XCTAssertNotNil(report, "step \(step) never reported: \(reports("browser-names") ?? [])")
            XCTAssertEqual(report?["marked"], "1", "WebKit did not keep the prepared window: \(report ?? [:])")
            XCTAssertFalse(
                ToolbarPath.waitForFocus(on: address, timeout: 2),
                "the page's own Play/Pause tells raised the toolbar on step \(step): \(report ?? [:])")
        }
        let all = (reports("browser-names") ?? []).filter { $0["kind"] == "prepared" }
        XCTAssertEqual(Set(all.compactMap { $0["host"] }).count, 2, "not two sites: \(all)")
        let channels = try all.flatMap { try Self.strings($0["channels"]) }
        XCTAssertEqual(Set(channels).count, channels.count, "two loads read the same channel: \(all)")
    }

    /// Every page must find nothing the browser's own scripts left that tells it which browser it
    /// runs in, beyond the video shim's few functions. The start script ran in the page's world and
    /// put `__wbInstalled` and `__wbSend` on `window`, replaced `window.open`, looked its handler
    /// `__wbBridge` up after the page's scripts ran (where a page that replaced the getter of
    /// `webkit.messageHandlers` saw the name), cancelled clicks on `target=_blank` links before the
    /// page's own listeners saw them, and added a style with `.__wb-focus`
    /// (docs/bugs/2026-11-21-bootstrap-names-identify-browser.md). The video bridge put
    /// `__wbVideo` on `window` and in `webkit.messageHandlers` (so `window.webkit` existed at all),
    /// replaced WebKit's Picture in Picture methods, and fired `__wbMediaSession.*` events on
    /// `window` (docs/bugs/2026-11-21-video-bridge-names-identify-browser.md). `/browser-names`
    /// looks for each of these, and for any name, handler or replaced function of any script, as a
    /// page's first script and again 3 s after its load. A new name, handler or replaced function
    /// fails here, whatever it is called. Blocking is off, so every replaced function is the
    /// browser's own: the block lists' scriptlets are tried with blocking on, below.
    @MainActor
    func testThePageFindsNoNameOfTheBrowsersStartScript() throws {
        let replaced = try browserNames(extra: ["-settings.blockAds", "NO"])
        XCTAssertEqual(
            Set(replaced), Self.videoShim, "the page found other functions than the video shim's: \(replaced)")
    }

    /// The same page with blocking on, as people use the browser: still no name, handler, value or
    /// event of the browser's. The block lists' advanced rules may replace functions too: their
    /// generic `set-constant` scriptlets redefine `navigator.getBattery` and
    /// `navigator.privateAttribution` on every page, as they do for every user of the lists, so
    /// those are allowed here and nothing else is (`listScriptlets`). They reach the page only once
    /// the lists have compiled and their engine is ready when the page starts, which takes the
    /// first launches after an install: run right after one (2026-12-01, and the two cases alone
    /// on 2026-12-04, when the app's log showed no advanced rules looked up) the page got no
    /// scriptlet; run after twelve other cases it found these two (2026-12-04,
    /// docs/bugs/2026-12-03-prepared-frame-reads-launch-names.md).
    @MainActor
    func testThePageFindsNoNameOfTheBrowsersStartScriptWithBlockingOn() throws {
        let replaced = Set(try browserNames(extra: ["-settings.blockAds", "YES"]))
        XCTAssertTrue(replaced.isSuperset(of: Self.videoShim), "the video shim did not run: \(replaced)")
        XCTAssertEqual(
            replaced.subtracting(Self.videoShim).subtracting(Self.listScriptlets), [],
            "the page found replaced functions that are neither the shim's nor the lists' scriptlets'")
    }

    /// A game controller in use adds exactly the Gamepad API bridge's `getGamepads` (C46,
    /// `PageFunctions.gamepadBridge`), and only then: the cases above, with no controller held,
    /// must find it WebKit's own. The tvOS simulator reports a controller nobody holds, so a
    /// bridge tied to the connection showed on every page there (2026-12-18). The made-up
    /// controller (`-WBTestGamepad`) counts as in use from the launch; its script presses nothing.
    @MainActor
    func testAControllerInUseAddsOnlyTheGamepadBridge() throws {
        let replaced = Set(
            try browserNames(extra: ["-settings.blockAds", "NO", "-WBTestGamepad", "60 lx=0"]))
        XCTAssertFalse(Self.videoShim.contains(Self.gamepadBridge), "the shim's list holds getGamepads")
        XCTAssertEqual(
            replaced, Self.videoShim.union([Self.gamepadBridge]),
            "with a controller in use the page did not find exactly the shim's functions and getGamepads")
    }

    /// What the Gamepad API bridge replaces once a controller is in use.
    private static let gamepadBridge = "Navigator.prototype.getGamepads"

    /// Opens `/browser-names`, checks that the page found no name, handler, value, style, symbol or
    /// event of the browser's, and returns the functions it found replaced.
    @MainActor
    private func browserNames(extra: [String]) throws -> [String] {
        XCTAssertNotNil(reports("browser-names", reset: true), "No test server answers at \(server)")
        launch(page: "/browser-names", extra: extra)
        let found = try XCTUnwrap(
            waitForReport("browser-names") { $0["kind"] == "names" }, "no report: \(reports("browser-names") ?? [])")
        XCTAssertEqual(found["names"], "[]", "the page found a name of the browser's on window: \(found)")
        XCTAssertEqual(found["handlers"], "[]", "the page reached a handler of the browser's: \(found)")
        XCTAssertEqual(found["webkit"], "undefined", "a script message handler is in the page's world: \(found)")
        XCTAssertEqual(found["listed"], "0", "webkit.messageHandlers lists its names: \(found)")
        XCTAssertEqual(found["open"], "native", "window.open is not WebKit's own: \(found)")
        XCTAssertEqual(found["caught"], "[]", "the page saw a handler's name looked up: \(found)")
        XCTAssertEqual(found["styles"], "0", "the page found a style of the browser's: \(found)")
        XCTAssertEqual(found["cancelled"], "no", "something cancelled the page's target=_blank click: \(found)")
        XCTAssertEqual(found["plain"], "[]", "a script of the browser's left a value on window: \(found)")
        XCTAssertEqual(found["symbols"], "0", "a script of the browser's left a symbol on window: \(found)")
        XCTAssertEqual(found["session"], "object", "the page has no media session to try: \(found)")
        XCTAssertEqual(found["events"], "[]", "the page heard the media session chain's events: \(found)")
        let replaced = try JSONDecoder().decode([String].self, from: Data((found["replaced"] ?? "").utf8))
        XCTAssertEqual(
            Set(replaced).intersection(Self.fetchedSubtitleReaders), [],
            "a page with no video found the fetched-subtitle hook's readers replaced")
        XCTAssertNotNil(found["source"], "the page did not report what source it read: \(found)")
        XCTAssertEqual(
            Set(try Self.strings(found["source"])).subtracting(Self.listScriptlets), [],
            "the page read the source of a script of the browser's: \(found)")
        return replaced
    }

    /// What the block lists' generic scriptlets replace on every page (the privacy list's
    /// `set-constant` rules), allowed with blocking on. A list that adds another adds it here.
    private static let listScriptlets: Set<String> = [
        "navigator.getBattery (get)", "navigator.getBattery (set)", "navigator.privateAttribution (get)",
        "navigator.privateAttribution (set)",
    ]

    /// The functions of WebKit's the video shim replaces in the page's world, and must: a page's own
    /// full-screen calls only reach the browser there, and a Play/Pause press only reaches the app
    /// through the page's own media session handler. Their names, lengths and `new` answer as
    /// WebKit's do, and `toString` gives native code, but JavaScriptCore's text for a proxy, so a
    /// page can still tell them from WebKit's; it reads no source of the browser's (`source`)
    /// (docs/bugs/2026-11-21-video-bridge-names-identify-browser.md, What is left). The two
    /// `…FullscreenEnabled` getters are Full Screen Like an iPhone's, on by default: they answer
    /// false, as an iPhone does, so a player adds its subtitles as a track.
    private static let videoShim: Set<String> = [
        "HTMLVideoElement.prototype.webkitEnterFullscreen", "HTMLVideoElement.prototype.webkitEnterFullScreen",
        "HTMLVideoElement.prototype.webkitSupportsFullscreen (get)",
        "HTMLVideoElement.prototype.webkitDisplayingFullscreen (get)",
        "HTMLVideoElement.prototype.webkitPresentationMode (get)", "Document.prototype.fullscreenEnabled (get)",
        "Document.prototype.webkitFullscreenEnabled (get)", "Element.prototype.requestFullscreen",
        "Element.prototype.webkitRequestFullscreen", "Element.prototype.webkitRequestFullScreen",
        "MediaSession.prototype.setActionHandler",
    ]

    /// What the fetched-subtitle hook replaces (`FetchedSubtitles.hook`), and only in a frame that
    /// has a video (`FetchedSubtitles.whenVideo`): a page without one must find all four WebKit's
    /// own. From 2026-12-16 (c6b68a9b) the shim replaced them in every frame of every page, and
    /// the two `browserNames` cases failed (docs/bugs/2026-12-17-fetched-subtitle-hooks-on-every-page.md).
    private static let fetchedSubtitleReaders: Set<String> = [
        "Response.prototype.text", "Response.prototype.arrayBuffer", "XMLHttpRequest.prototype.responseText (get)",
        "XMLHttpRequest.prototype.response (get)",
    ]

    /// A page's video in the native player leaves no trace on it either. `?video=1`'s button calls
    /// the video's own `webkitEnterFullscreen`, which opens the native player: the request reached the
    /// browser's world. While the player shows, the page's `webkitDisplayingFullscreen` is true, and
    /// false again once Menu closed it: the shim asked that world. The video never has a property of
    /// its own (the bridge marked it `__wbNative` until 2026-12-01), and WebKit offers the page no
    /// Picture in Picture (`allowsPictureInPictureMediaPlayback` off, where the shim answered
    /// before). A page with a video does find the fetched-subtitle hook's four readers replaced,
    /// beside the shim's functions, and nothing else: what such a page can still tell.
    @MainActor
    func testTheNativePlayerLeavesNoTraceOnThePagesVideo() throws {
        XCTAssertNotNil(reports("browser-names", reset: true), "No test server answers at \(server)")
        launch(page: "/browser-names?video=1", extra: [])
        let names = try XCTUnwrap(
            waitForReport("browser-names") { $0["kind"] == "names" }, "no report: \(reports("browser-names") ?? [])")
        let replaced = Set(try Self.strings(names["replaced"])).subtracting(Self.listScriptlets)
        XCTAssertEqual(
            replaced, Self.videoShim.union(Self.fetchedSubtitleReaders),
            "a page with a video found other functions than the shim's and the subtitle hook's")
        XCTAssertEqual(
            Set(try Self.strings(names["source"])).subtracting(Self.listScriptlets), [],
            "the page read the source of the shim or the subtitle hook: \(names)")
        XCTAssertNotNil(
            waitForReport("browser-names") { $0["kind"] == "video" },
            "the page does not report its video: \(reports("browser-names") ?? [])")
        // The first Select after a launch can go to showing the pointer rather than clicking.
        var shown: [String: String]?
        for _ in 0..<3 where shown == nil {
            XCUIRemote.shared.press(.select)
            shown = waitForReport("browser-names", timeout: 8) { $0["kind"] == "video" && $0["now"] == "yes" }
        }
        XCTAssertNotNil(
            shown, "the native player did not open, or the page was not told: \(reports("browser-names") ?? [])")
        Thread.sleep(forTimeInterval: 1)
        // Menu may first show the player's controls; the next one closes it.
        let before = reports("browser-names")?.count ?? 0
        var closed = false
        for _ in 0..<3 where !closed {
            XCUIRemote.shared.press(.menu)
            let deadline = Date().addingTimeInterval(4)
            repeat {
                Thread.sleep(forTimeInterval: 0.5)
                closed = (reports("browser-names") ?? []).dropFirst(before).contains {
                    $0["kind"] == "video" && $0["now"] == "no"
                }
            } while !closed && Date() < deadline
        }
        let all = reports("browser-names") ?? []
        XCTAssertTrue(closed, "the page still believes its video is full screen after the player closed: \(all)")
        for report in all where report["kind"] == "video" {
            XCTAssertEqual(report["expando"], "[]", "the page's video got a property of the browser's: \(report)")
            XCTAssertNotEqual(report["pip"], "true", "WebKit offers the page Picture in Picture: \(report)")
        }
    }

    /// With no script of the browser's in the page's world, a page's windows still become tabs only
    /// after a click into it: Select on a button that calls `window.open` opens one tab, Select on a
    /// `target=_blank` link opens one, and the window `/browser-names` asks for from a timer, before
    /// any click, opens none. That window still reaches the browser, which blocks it with its toast
    /// (`PopupPolicy`): WebKit asks for every window, not only one a user gesture opened, so This
    /// Site > Pop-ups can still allow it.
    @MainActor
    func testAPagesWindowsOpenTabsOnlyAfterAClick() throws {
        for (click, via) in [("open", "open"), ("blank", "blank")] {
            XCTAssertNotNil(reports("browser-names", reset: true), "No test server answers at \(server)")
            let app = launch(page: "/browser-names?click=" + click, extra: [])
            XCTAssertTrue(
                app.staticTexts["Blocked a pop-up"].waitForExistence(timeout: 15),
                "the window asked for without a click never reached the browser (?click=\(click))")
            XCTAssertNotNil(
                waitForReport("browser-names") { $0["kind"] == "names" }, "the page did not load: \(click)")
            // The first Select after a launch can go to showing the pointer rather than clicking
            // (IdleTabsTests): press again while no tab has loaded.
            var opened: [String: String]?
            for _ in 0..<3 where opened == nil {
                XCUIRemote.shared.press(.select)
                opened = waitForReport("browser-names", timeout: 4) { $0["kind"] == "opened" && $0["via"] == via }
            }
            XCTAssertNotNil(opened, "Select opened no tab with ?click=\(click): \(reports("browser-names") ?? [])")
            Thread.sleep(forTimeInterval: 2)
            let all = reports("browser-names") ?? []
            let tabs = all.filter { $0["kind"] == "opened" }.count
            XCTAssertEqual(tabs, 1, "not one tab for one click with ?click=\(click): \(all)")
            XCTAssertFalse(all.contains { $0["via"] == "timer" }, "a window with no click opened a tab: \(all)")
            app.terminate()
        }
    }

    /// Find on Page over a page that watches its DOM, its selection and its custom highlights:
    /// searching, stepping to the last match and closing the bar show the page nothing of the
    /// words, the matches or which one is current, nor that Find is open
    /// (docs/bugs/2026-11-16-find-on-page-shows-query.md). The page may see itself scroll to the
    /// match, as in any browser. The current match is drawn by the browser over the page, on screen
    /// and clear of the find bar.
    @MainActor
    func testThePageCannotSeeWhatFindOnPageLooksFor() throws {
        XCTAssertNotNil(reports("find-watch", reset: true), "No test server answers at \(server)")
        // Answer Cookie Banners stays on: its prehide was a style element in every page until
        // docs/bugs/2026-11-21-cookie-answerer-prehide-visible.md, and must stay out of this one too.
        let app = launch(page: "/find-watch", extra: ["-settings.cookieBanners", "reject"])
        XCTAssertTrue(ToolbarPath.waitForTitle(app, containing: "Find watch"), "the page did not open")
        XCTAssertNotNil(waitForReport("find-watch") { $0["kind"] == "armed" }, "the page never started watching")
        // What the browser does to every page in its first seconds is not Find's: it is the baseline.
        Thread.sleep(forTimeInterval: 3)
        let baseline = Set((reports("find-watch") ?? []).map(Self.line))
        /// What the page saw since the baseline, but its own scrolling.
        func seen() -> [String] {
            (reports("find-watch") ?? []).map(Self.line).filter { !baseline.contains($0) && !$0.hasPrefix("scroll ") }
        }

        ToolbarPath.raise(app)
        choose(app, "toolbar.pageMenu")
        choose(app, "page.find")
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "Find on Page has no field")
        XCTAssertTrue(ToolbarPath.waitForFocus(on: field, timeout: 5), "the find bar did not focus its field")
        // Select opens the keyboard; a Select that came while the bar was still settling is lost.
        for _ in 0..<3 where !app.keyboards.firstMatch.exists {
            XCUIRemote.shared.press(.select)
            _ = app.keyboards.firstMatch.waitForExistence(timeout: 3)
        }
        app.typeText("wbfindsecret\n")
        XCTAssertTrue(app.staticTexts["1 of 3"].waitForExistence(timeout: 10), "the three matches were not found")
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertEqual(seen(), [], "the page saw the search")

        if app.keyboards.firstMatch.exists {
            XCUIRemote.shared.press(.menu)
            _ = app.keyboards.firstMatch.waitForNonExistence(timeout: 3)
        }
        let next = app.buttons["Next Match"].firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 3), "the find bar has no Next Match")
        moveFocus(app, to: next)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.staticTexts["2 of 3"].waitForExistence(timeout: 5), "Next did not go to the second match")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.staticTexts["3 of 3"].waitForExistence(timeout: 5), "Next did not go to the last match")
        // The last match is far down: the page scrolled to it, and the browser's ring is on it,
        // where the bar does not cover it.
        let ring = app.descendants(matching: .any)["find.match"].firstMatch
        XCTAssertTrue(ring.waitForExistence(timeout: 5), "no highlight on the current match")
        Thread.sleep(forTimeInterval: 1)
        let screen = app.windows.firstMatch.frame
        XCTAssertTrue(screen.contains(ring.frame), "the current match is off screen: \(ring.frame)")
        XCTAssertFalse(ring.frame.intersects(next.frame), "the find bar covers the current match: \(ring.frame)")
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(seen(), [], "the page saw the current match move")

        let done = app.buttons["Done"].firstMatch
        moveFocus(app, to: done)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(done.waitForNonExistence(timeout: 5), "Done did not close the find bar")
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertEqual(seen(), [], "the page saw Find on Page close")
    }

    /// Answer Cookie Banners hides a banner it knows from the load until it has answered it (the
    /// prehide), and the page must not see how (docs/bugs/2026-11-21-cookie-answerer-prehide-visible.md).
    /// Before the fix autoconsent put `style#autoconsent-prehide` in every page for its first
    /// seconds, so a page that watched its DOM or `document.styleSheets` learned the setting was on.
    /// `/cookie-prehide` has a banner autoconsent's OneTrust rule answers and the dark filter that
    /// rule hides too. When Reject all is pressed both are still hidden; then the filter shows
    /// again, as the prehide ends when autoconsent says; and the style elements and sheets the page
    /// saw are the ones it sees with the setting off.
    @MainActor
    func testThePageCannotSeeTheCookieBannerPrehide() throws {
        let off = try cookiePrehideReports(extra: ["-settings.cookieBanners", "off"])
        XCTAssertNil(off.first { $0["step"] == "clicked" }, "the banner was answered with the setting off: \(off)")
        let all = try cookiePrehideReports(extra: ["-settings.cookieBanners", "reject"])
        let clicked = try XCTUnwrap(all.first { $0["step"] == "clicked" }, "the banner was not answered: \(all)")
        XCTAssertEqual(clicked["choice"], "reject", "\(clicked)")
        // Hidden until it was answered, over the page's own `opacity: 1 !important`, which has more ids
        // than the prehide's rule: the sheet is the user's, whose `!important` wins whatever the ids…
        XCTAssertEqual(clicked["banner"], "0", "the banner showed before it was answered: \(clicked)")
        XCTAssertEqual(clicked["filter"], "0", "the dark filter showed before the banner was answered: \(clicked)")
        // …and no longer than that. The page must have looked often enough after the answer to say so:
        // when it looked only as it drew, a busy Mac gave it one frame before the answer and it
        // reported nothing, which read as a prehide that never ended (2026-12-22).
        let answeredAt = Int(clicked["t"] ?? "") ?? .max
        let looks = Int(all.first { $0["step"] == "done" }?["looks"] ?? "") ?? 0
        XCTAssertGreaterThanOrEqual(looks, 5, "too few looks after the answer to judge the prehide's end: \(all)")
        XCTAssertTrue(
            all.contains { $0["step"] == "shown" && Int($0["t"] ?? "") ?? 0 >= answeredAt },
            "the prehide did not end after the answer: \(all)")
        // The page saw nothing it does not see with the setting off.
        XCTAssertEqual(Self.styleTraces(all), Self.styleTraces(off), "the page saw the prehide come or go")
        XCTAssertEqual(Self.answererTraces(all), [], "the page found the answerer's own style")
    }

    /// Where a rule can only hide a pop-up (a cosmetic rule), autoconsent hides it for the page's
    /// life. As published it put the rule in `style#autoconsent-css-rules` and left it there, which
    /// told a page that the setting was on and which consent manager matched. On
    /// `/cookie-prehide?kind=cosmetic` the banner only the cc_banner rule knows ends up hidden, and
    /// the page saw no style element or sheet it does not see with the setting off.
    @MainActor
    func testThePageCannotSeeHowACookieBannerIsHidden() throws {
        let page = "/cookie-prehide?kind=cosmetic"
        let off = try cookiePrehideReports(page: page, extra: ["-settings.cookieBanners", "off"])
        XCTAssertNil(off.first { $0["step"] == "cosmetic" }, "the banner was hidden with the setting off: \(off)")
        let all = try cookiePrehideReports(page: page, extra: ["-settings.cookieBanners", "reject"])
        XCTAssertNotNil(all.first { $0["step"] == "cosmetic" }, "the banner was not hidden: \(all)")
        XCTAssertEqual(Self.styleTraces(all), Self.styleTraces(off), "the page saw how its banner was hidden")
        XCTAssertEqual(Self.answererTraces(all), [], "the page found the answerer's own style")
    }

    /// The hiding lasts as long as the page, also in the back-forward cache: back from a page of the
    /// server's other name, the banner is still hidden. WebKit takes the sheet out of a page of
    /// another site when the next one commits (docs/research/2026-11-21-extension-css-probe), so
    /// the client-world script gives the app the page's rules again when it comes back.
    @MainActor
    func testAHiddenCookieBannerStaysHiddenAfterBack() throws {
        XCTAssertNotNil(reports("cookie-prehide", reset: true), "No test server answers at \(server)")
        let url = try XCTUnwrap(URL(string: server))
        let other = "http://localhost\(url.port.map { ":\($0)" } ?? "")/cookie-prehide?kind=none&back=1"
        launch(
            page: "/cookie-prehide?kind=cosmetic&go=" + Self.queryValue(other),
            extra: ["-settings.blockAds", "NO", "-settings.cookieBanners", "reject"])
        let restored = waitForReport("cookie-prehide", timeout: 60) { $0["step"] == "restored" }
        let all = reports("cookie-prehide") ?? []
        print("cookie-prehide back: \(all)")
        XCTAssertNotNil(all.first { $0["step"] == "cosmetic" }, "the banner was not hidden: \(all)")
        let back = try XCTUnwrap(restored, "the page never came back from the back-forward cache: \(all)")
        XCTAssertEqual(back["display"], "none", "the banner showed again after Back: \(back)")
        XCTAssertEqual(Self.answererTraces(all), [], "the page found the answerer's own style")
    }

    /// On a WebKit without user style sheets there is no prehide, and nothing goes into the page
    /// instead: the banner is answered while it shows. `-WBTestNoUserStyleSheets` stands in for it.
    @MainActor
    func testWithoutUserStyleSheetsTheCookieBannerPrehideStaysOutOfThePage() throws {
        let noSheets = ["-WBTestNoUserStyleSheets", "YES"]
        let off = try cookiePrehideReports(extra: noSheets + ["-settings.cookieBanners", "off"])
        let all = try cookiePrehideReports(extra: noSheets + ["-settings.cookieBanners", "reject"])
        let clicked = try XCTUnwrap(all.first { $0["step"] == "clicked" }, "the banner was not answered: \(all)")
        XCTAssertEqual(clicked["choice"], "reject", "\(clicked)")
        XCTAssertEqual(clicked["banner"], "1", "the banner was hidden without user style sheets: \(clicked)")
        XCTAssertEqual(Self.styleTraces(all), Self.styleTraces(off), "the prehide went into the page instead")
    }

    // MARK: Helpers

    /// Opens the userscript at `path` of the test server and installs it from its sheet.
    @MainActor
    private func installUserscript(_ path: String, extra: [String]) {
        let sheet = launch(page: path, extra: extra)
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
    }

    /// A report's value that is a JSON list of strings.
    private static func strings(_ json: String?) throws -> [String] {
        try JSONDecoder().decode([String].self, from: Data((json ?? "[]").utf8))
    }

    /// Opens `/cookie-prehide` and returns its reports once it is done watching (3 s after the
    /// answer, 25 s at most). Blocking is off: the block lists' cookie notices list hides the
    /// banner itself, and autoconsent answers only a banner it can see (seen 2026-11-22, when the
    /// lists were compiled for the second launch and not yet for the first).
    @MainActor
    private func cookiePrehideReports(page: String = "/cookie-prehide", extra: [String]) throws -> [[String: String]] {
        XCTAssertNotNil(reports("cookie-prehide", reset: true), "No test server answers at \(server)")
        let app = launch(page: page, extra: ["-settings.blockAds", "NO"] + extra)
        let done = waitForReport("cookie-prehide", timeout: 60) { $0["step"] == "done" }
        let all = reports("cookie-prehide") ?? []
        XCTAssertNotNil(done, "the page never finished watching: \(all)")
        // The times (`t`, `visible`, `first`) are measurements for the bug file, not checks.
        print("cookie-prehide \(page) \(extra): \(all)")
        app.terminate()
        return all
    }

    /// What `/cookie-prehide` saw of style elements and sheets: every element that was there or came,
    /// every one that went, and the most sheets at once. Not in order, as the browser's own style
    /// element can come just before or just after the page's script starts.
    private static func styleTraces(_ reports: [[String: String]]) -> [String] {
        var seen: Set<String> = []
        var most = 0
        for report in reports {
            switch report["step"] {
            case "start": for name in (report["styles"] ?? "").split(separator: ",") { seen.insert("there \(name)") }
            case "added": seen.insert("there \(report["node"] ?? "")")
            case "removed": seen.insert("gone \(report["node"] ?? "")")
            default: break
            }
            let sheets = (report["sheets"] ?? "").split(separator: "/").compactMap { Int($0) }.reduce(0, +)
            most = max(most, sheets)
        }
        return seen.sorted() + ["at most \(most) sheets"]
    }

    /// Every style element the page saw whose id names the answerer (`autoconsent-*`).
    private static func answererTraces(_ reports: [[String: String]]) -> [String] {
        styleTraces(reports).filter { $0.contains("autoconsent") }
    }

    /// A report of `/find-watch` as one line: its kind, then what the page saw.
    private static func line(_ report: [String: String]) -> String {
        "\(report["kind"] ?? "") \(report["s"] ?? "")"
    }

    /// Moves focus to the element named `identifier` and presses Select on it.
    @MainActor
    private func choose(_ app: XCUIApplication, _ identifier: String) {
        let target = app.descendants(matching: .any)[identifier].firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: 5), "\(identifier) is not on screen")
        moveFocus(app, to: target)
        XCUIRemote.shared.press(.select)
    }

    /// Presses arrows toward `target` until it has focus.
    @MainActor
    private func moveFocus(_ app: XCUIApplication, to target: XCUIElement) {
        for _ in 0..<24 {
            if target.hasFocus { return }
            guard let from = FocusLook.focused(app) else { break }
            let a = from.frame
            let b = target.frame
            let button: XCUIRemote.Button =
                b.minY >= a.maxY - 4 ? .down : b.maxY <= a.minY + 4 ? .up : b.midX > a.midX ? .right : .left
            XCUIRemote.shared.press(button)
            Thread.sleep(forTimeInterval: 0.3)
        }
        XCTAssertTrue(target.hasFocus, "could not move focus to \(target.identifier) \(target.label)")
    }

    /// Launch arguments that give `host` the rules the attack page looks for: `#plain` hidden and
    /// a colour for `#styled`. UserDefaults reads `<hex>` in the argument domain as data, as the
    /// app stores the rules.
    private func seededRules(host: String) throws -> [String] {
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
        return ["-addOns.siteRules", "<" + data.map { String(format: "%02x", $0) }.joined() + ">"]
    }

    /// Launch arguments that store `rules` as the site rules, each given an id: what an older
    /// build, a backup or iCloud left there, unchecked.
    private func storedRules(_ rules: [[String: String]]) throws -> [String] {
        let stored = ["rules": rules.map { $0.merging(["id": UUID().uuidString]) { old, _ in old } }]
        let data = try JSONSerialization.data(withJSONObject: stored)
        return ["-addOns.siteRules", "<" + data.map { String(format: "%02x", $0) }.joined() + ">"]
    }

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    /// Launches the app on `page`. A launch without `-WBProfile` in `extra` opens the default
    /// profile: the app opens the profile used last, and a test's own profile with a userscript in
    /// it made `window.webkit` show on the next test's page (seen 2026-12-03, when the prepared-frame
    /// userscript case came to run first).
    @MainActor
    @discardableResult
    private func launch(page: String, extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        let profile = extra.contains("-WBProfile") ? [] : ["-WBProfile", "default"]
        app.launchArguments =
            TestLaunch.arguments + [
                "-settings.showHints", "NO", "-settings.restoreTabs", "NO", "-WBOpenURL", server + page,
            ] + profile
            + extra
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        return app
    }

    /// Waits up to `timeout` seconds for a report of `name` `matching`.
    private func waitForReport(
        _ name: String, timeout: TimeInterval = 30, _ matching: ([String: String]) -> Bool
    ) -> [String: String]? {
        let deadline = Date().addingTimeInterval(timeout)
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
