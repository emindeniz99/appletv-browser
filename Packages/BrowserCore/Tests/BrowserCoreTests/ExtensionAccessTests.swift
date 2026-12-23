import BrowserCore
import Foundation
import Synchronization
import Testing

// What an extension may reach beyond its own files: holes the 2026-11-15 publishing
// checks found (the docs/bugs/2026-11-15-extension-… files). Each test names the hole it
// closes; a check that passed everything would fail them.

/// A script registered with `scripting.registerContentScripts` runs only where the extension's host
/// permissions reach: a registration for `<all_urls>` by an extension allowed on one site used
/// to run on every site.
@Suite struct RegisteredScriptHostTests {
    @Test("A registration's patterns narrow to the hosts the extension holds")
    func narrows() {
        #expect(ExtensionPermissions.intersect(["<all_urls>"], hosts: ["http://127.0.0.1/*"]) == ["http://127.0.0.1/*"])
        #expect(
            ExtensionPermissions.intersect(["https://a.example.com/x/*"], hosts: ["https://*.example.com/*"])
                == ["https://a.example.com/x/*"])
        #expect(ExtensionPermissions.intersect(["https://other.test/*"], hosts: ["https://*.example.com/*"]).isEmpty)
        #expect(ExtensionPermissions.intersect(["*://*/*"], hosts: []).isEmpty, "no host permission, no page")
        #expect(ExtensionPermissions.intersect(["https://x.test/*"], hosts: ["<all_urls>"]) == ["https://x.test/*"])
        // The pattern keeps its path; the scheme and host narrow (the WB Scripting test extension).
        #expect(
            ExtensionPermissions.intersect(["*://*/ext-scripting*"], hosts: ["http://*/*"])
                == ["http://*/ext-scripting*"])
        #expect(ExtensionPermissions.intersect(["https://x.test/*"], hosts: ["http://x.test/*"]).isEmpty)
        #expect(
            ExtensionPermissions.intersect(["http://127.0.0.1:8200/*"], hosts: ["http://127.0.0.1/*"])
                == ["http://127.0.0.1:8200/*"], "a host without a port covers every port")
    }

    @Test("A script for every site runs on the permitted host only, and not at all without one")
    func entry() throws {
        let script = RegisteredContentScript(id: "all", matches: ["<all_urls>"], js: ["a.js"])
        let allowed = try #require(script.contentScript(within: ["http://127.0.0.1/*"]))
        #expect(allowed.matcher.matches(URL(string: "http://127.0.0.1:8200/page")!))
        #expect(!allowed.matcher.matches(URL(string: "http://localhost:8200/page")!))
        #expect(script.contentScript(within: []) == nil)
        // Excluded patterns stay excluded.
        let narrowed = RegisteredContentScript(
            id: "n", matches: ["https://*.example.com/*"], excludeMatches: ["https://skip.example.com/*"], js: ["a.js"])
        let entry = try #require(narrowed.contentScript(within: ["<all_urls>"]))
        #expect(!entry.matcher.matches(URL(string: "https://skip.example.com/")!))
    }
}

/// A tab's address and title go to an extension only with the `tabs` permission, a host
/// permission or a content script for the page, or `activeTab` there, as in Chrome.
@Suite struct ExtensionTabVisibilityTests {
    @Test("Without tabs, an extension sees the address of pages it may reach and no others")
    func visibility() throws {
        let json = #"""
            {"manifest_version": 3, "name": "T", "version": "1", "host_permissions": ["https://a.test/*"],
             "optional_permissions": ["tabs"],
             "content_scripts": [{"matches": ["https://c.test/*"], "js": ["c.js"]}]}
            """#
        let manifest = try ExtensionManifest.parse(Data(json.utf8)).get()
        let sees = { (address: String, granted: Set<String>, active: Bool) in
            ExtensionPermissions.seesTab(URL(string: address), in: manifest, granted: granted, activeTab: active)
        }
        #expect(sees("https://a.test/x", [], false))
        #expect(sees("https://c.test/x", [], false), "a content script's page")
        #expect(!sees("https://b.test/x", [], false))
        #expect(sees("https://b.test/x", [], true), "activeTab after a press there")
        #expect(sees("https://b.test/x", ["tabs"], false), "tabs once granted")
    }

    @Test("A tab object loses its address and title for an extension that may not see them")
    func scrub() {
        let tab: [String: Any] = ["id": 3, "url": "https://b.test/", "title": "B", "favIconUrl": "x", "active": true]
        let scrubbed = ExtensionPermissions.scrub(tab, sees: false)
        #expect(scrubbed["url"] == nil && scrubbed["title"] == nil && scrubbed["favIconUrl"] == nil)
        #expect(scrubbed["id"] as? Int == 3 && scrubbed["active"] as? Bool == true)
        #expect(ExtensionPermissions.scrub(tab, sees: true)["url"] as? String == "https://b.test/")
    }

    // While a load waits, WebKit's URL is the next address and its title the old page's. Before
    // 2026-12-04 the tab paired them and checked access against the next address, so an
    // extension that may read b.test got the title of an a.test page it may not see, whenever
    // a.test started a load of b.test (docs/bugs/2026-12-04-pending-load-reaches-old-page.md).
    @Test("While a load waits, url and title are the page on screen's, and pendingUrl the next address")
    func tabWhileALoadWaits() throws {
        let shown = try #require(URL(string: "https://a.test/inbox"))
        let next = try #require(URL(string: "https://b.test/"))
        let base: [String: Any] = ["id": 3, "status": "loading"]
        func reads(_ hosts: Set<String>) -> (URL?) -> Bool { { $0.flatMap(\.host).map(hosts.contains) ?? false } }
        let onlyNext = ExtensionPermissions.tab(
            base, committed: shown, loading: next, title: "Inbox", sees: reads(["b.test"]))
        #expect(
            onlyNext["title"] == nil && onlyNext["url"] == nil,
            "the page on screen's title went to an extension that may not see it")
        #expect(onlyNext["pendingUrl"] as? String == "https://b.test/")
        let both = ExtensionPermissions.tab(
            base, committed: shown, loading: next, title: "Inbox", sees: reads(["a.test", "b.test"]))
        #expect(both["url"] as? String == "https://a.test/inbox" && both["title"] as? String == "Inbox")
        #expect(both["pendingUrl"] as? String == "https://b.test/")
        let onlyShown = ExtensionPermissions.tab(
            base, committed: shown, loading: next, title: "Inbox", sees: reads(["a.test"]))
        #expect(onlyShown["url"] as? String == "https://a.test/inbox" && onlyShown["pendingUrl"] == nil)
        // Nothing loading: no pendingUrl.
        let settled = ExtensionPermissions.tab(
            base, committed: shown, loading: shown, title: "Inbox", sees: reads(["a.test"]))
        #expect(settled["pendingUrl"] == nil && settled["id"] as? Int == 3)
    }
}

/// The calls of a namespace that names every tab's address need its permission, as its events do.
/// Until 2026-12-22 `webNavigation.getFrame` asked for none
/// (docs/bugs/2026-12-22-extension-reads-tab-addresses-through-webnavigation.md).
@Suite struct ExtensionCallPermissionTests {
    @Test("webNavigation's calls need the permission, required or turned on")
    func webNavigation() throws {
        func refused(_ extra: String, granted: Set<String> = []) throws -> Bool {
            let json = #"{"manifest_version": 3, "name": "T", "version": "1"\#(extra)}"#
            let manifest = try ExtensionManifest.parse(Data(json.utf8)).get()
            return ExtensionPermissions.refusal(ofCallTo: "webNavigation", in: manifest, granted: granted) != nil
        }
        #expect(try refused(""), "an extension that asked for nothing reads every tab's address")
        #expect(try refused(#", "permissions": ["tabs"], "host_permissions": ["<all_urls>"]"#), "tabs is another one")
        #expect(try !refused(#", "permissions": ["webNavigation"]"#))
        let optional = #", "optional_permissions": ["webNavigation"]"#
        #expect(try refused(optional), "an optional one nobody turned on")
        #expect(try !refused(optional, granted: ["webNavigation"]))
    }

    @Test("Calls that check for themselves go on, and a namespace nobody listed is refused")
    func others() throws {
        let manifest = try ExtensionManifest.parse(
            Data(#"{"manifest_version": 3, "name": "T", "version": "1"}"#.utf8)
        ).get()
        for namespace in ["scripting", "tabs", "permissions", "contextMenus", "notifications"] {
            #expect(ExtensionPermissions.refusal(ofCallTo: namespace, in: manifest, granted: []) == nil)
        }
        #expect(ExtensionPermissions.refusal(ofCallTo: "history", in: manifest, granted: []) != nil)
    }
}

/// A redirect is checked hop by hop: a background `fetch` to a permitted address that
/// redirected to any other host used to be followed and read.
@Suite struct FetchRedirectGuardTests {
    @Test("A hop to a refused address is not followed, and the guard says which it was")
    func hops() {
        let guardian = FetchRedirectGuard { $0.host() == "allowed.test" }
        let session = URLSession(configuration: .ephemeral)
        let task = session.dataTask(with: URL(string: "https://allowed.test/a")!)
        let response = HTTPURLResponse(
            url: URL(string: "https://allowed.test/a")!, statusCode: 302, httpVersion: nil, headerFields: nil)!
        let refused = answer(guardian, session, task, response, to: "https://other.test/secret")
        #expect(refused == .some(nil), "followed, or never answered")
        #expect(guardian.refused?.host() == "other.test")
        let followed = answer(guardian, session, task, response, to: "https://allowed.test/b")
        #expect(followed??.url == URL(string: "https://allowed.test/b"), "refused, or never answered")
        // From https to plain http is refused even to an allowed host: hand-set headers would go
        // in clear (`RedirectRule`).
        let secure = HTTPURLResponse(
            url: URL(string: "https://allowed.test/a")!, statusCode: 302, httpVersion: nil, headerFields: nil)!
        let downgraded = answer(guardian, session, task, secure, to: "http://allowed.test/b")
        #expect(downgraded == .some(nil), "followed, or never answered")
        task.cancel()
        session.invalidateAndCancel()
    }

    /// The guard's answer to one hop: `.some(nil)` refuses it, `.some(request)` follows it, `nil` is
    /// no answer. The guard answers before it returns, so the answer is read at once. Awaited in a
    /// continuation, a guard that never answered would hang the run: this suite has no time limit,
    /// and a time limit cannot end a continuation that nothing resumes (docs/testing.md, Timing in
    /// tests).
    private func answer(
        _ guardian: FetchRedirectGuard, _ session: URLSession, _ task: URLSessionTask,
        _ response: HTTPURLResponse, to address: String
    ) -> URLRequest?? {
        let answer = Mutex<URLRequest??>(nil)
        guardian.urlSession(
            session, task: task, willPerformHTTPRedirection: response,
            newRequest: URLRequest(url: URL(string: address)!)
        ) { request in answer.withLock { $0 = .some(request) } }
        return answer.withLock { $0 }
    }
}

/// An answer to a pending call counts only from the extension that made the call: any extension's
/// content script could answer another's `tabs.sendMessage` or injected function by its number.
@Suite struct ExtensionPendingCallTests {
    @Test("Another extension cannot take a call; its owner can, once")
    func owners() {
        var calls = ExtensionPendingCalls()
        let first = calls.add(owner: "aaaa")
        let second = calls.add(owner: "bbbb")
        #expect(first != second)
        #expect(calls.owns(first, owner: "aaaa") && !calls.owns(first, owner: "bbbb"))
        let byOther = calls.take(first, owner: "bbbb")
        let byOwner = calls.take(first, owner: "aaaa")
        let again = calls.take(first, owner: "aaaa")
        let second2 = calls.take(second, owner: "bbbb")
        #expect(!byOther, "another extension answered")
        #expect(byOwner)
        #expect(!again, "answered twice")
        #expect(second2)
    }
}

/// `wbext:` in a tab answers the same for an extension that is not installed and for a file an
/// installed one does not offer, so a page cannot list the extensions installed (they used to be
/// 404 and 403).
@Suite struct ExtensionResourceAccessTests {
    @Test("A tab gets a web-accessible file and the same not-found for everything else")
    func tabs() throws {
        let json = #"""
            {"manifest_version": 2, "name": "W", "version": "1", "web_accessible_resources": ["open.png"]}
            """#
        let manifest = try ExtensionManifest.parse(Data(json.utf8)).get()
        let page = URL(string: "https://site.test/")
        let status = { (manifest: ExtensionManifest?, path: String, has: Bool) in
            ExtensionResourceAccess.status(
                host: "aaaa", path: path, servingFor: nil, manifest: manifest, mainDocument: page, hasFile: has)
        }
        #expect(status(manifest, "open.png", true) == 200)
        #expect(status(manifest, "secret.js", true) == 404)
        #expect(status(nil, "secret.js", false) == 404, "not installed: the same answer")
        #expect(status(manifest, "open.png", false) == 404)
        // The extension's own pages get all its files, and none of another's.
        #expect(
            ExtensionResourceAccess.status(
                host: "aaaa", path: "secret.js", servingFor: "aaaa", manifest: manifest, mainDocument: nil,
                hasFile: true)
                == 200)
        #expect(
            ExtensionResourceAccess.status(
                host: "aaaa", path: "secret.js", servingFor: "bbbb", manifest: manifest, mainDocument: nil,
                hasFile: true)
                == 404)
    }
}

/// The background page stays on the extension's own origin: it had no navigation policy, so it
/// could load a website in its main frame, which then got the shim and the background's handler.
@Suite struct ExtensionBackgroundNavigationTests {
    @Test("The main frame stays on the extension's pages; frames may load websites")
    func navigation() {
        let allows = { (address: String, main: Bool) in
            ExtensionBackgroundPolicy.allows(URL(string: address), isMainFrame: main, extensionID: "aaaa")
        }
        #expect(allows("wbext://aaaa/_generated_background_page.html", true))
        #expect(!allows("wbext://bbbb/page.html", true))
        #expect(!allows("https://site.test/", true))
        #expect(!allows("about:blank", true))
        #expect(allows("https://site.test/frame", false))
        #expect(allows("about:blank", false))
        #expect(!allows("wbext://bbbb/x.html", false))
        #expect(!allows("file:///etc/passwd", false))
    }

    @Test("Only the extension's own main frame may post to the background's handler")
    func messages() {
        let accepts = { (scheme: String, host: String, main: Bool) in
            ExtensionBackgroundPolicy.accepts(scheme: scheme, host: host, isMainFrame: main, extensionID: "aaaa")
        }
        #expect(accepts("wbext", "aaaa", true))
        #expect(!accepts("wbext", "aaaa", false))
        #expect(!accepts("https", "site.test", true))
        #expect(!accepts("wbext", "bbbb", true))
    }
}
