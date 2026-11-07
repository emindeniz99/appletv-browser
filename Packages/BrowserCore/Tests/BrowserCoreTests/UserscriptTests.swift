import BrowserCore
import Foundation
import JavaScriptCore
import Testing

/// Userscripts are code from strangers that the user chose to run. The metadata decides where it runs and what
/// it may reach, so it must be read exactly as Greasemonkey and Tampermonkey read it: a pattern read too
/// loosely runs the script on sites the install sheet never named.
@Suite struct UserscriptMetadataTests {
    private let source = """
        // ==UserScript==
        // @name         Example Script
        // @name:tr      Örnek Betik
        // @namespace    https://example.org
        // @version      1.2.3
        // @description  Does a thing
        // @description:tr Bir şey yapar
        // @match        https://*.example.com/*
        // @match        http://localhost/*
        // @include      *://news.test/*
        // @exclude      *://news.test/private/*
        // @exclude-match https://admin.example.com/*
        // @grant        GM_getValue
        // @grant        GM.setValue
        // @grant        GM_xmlhttpRequest
        // @require      https://cdn.example.org/lib.js#sha256=abc
        // @resource     font https://cdn.example.org/font.woff
        // @connect      api.example.com
        // @connect      Self
        // @run-at       document-start
        // @noframes
        // @updateURL    https://example.org/s.meta.js
        // @downloadURL  https://example.org/s.user.js
        // ==/UserScript==
        console.log('hi');
        """

    @Test("Every key reads as Tampermonkey reads it, lists keep their order, localised names stay apart")
    func parsesEverything() throws {
        let metadata = try UserscriptMetadata.parse(source).get()
        #expect(metadata.name == "Example Script")
        #expect(metadata.localizedNames == ["tr": "Örnek Betik"])
        #expect(metadata.namespace == "https://example.org")
        #expect(metadata.version == "1.2.3")
        #expect(metadata.description == "Does a thing")
        #expect(metadata.matches == ["https://*.example.com/*", "http://localhost/*"])
        #expect(metadata.includes == ["*://news.test/*"])
        #expect(metadata.excludes == ["*://news.test/private/*"])
        #expect(metadata.excludeMatches == ["https://admin.example.com/*"])
        #expect(metadata.grants == ["GM_getValue", "GM.setValue", "GM_xmlhttpRequest"])
        #expect(metadata.grantedFunctions == ["GM_getValue", "GM_setValue", "GM_xmlhttpRequest"])
        #expect(metadata.requires == ["https://cdn.example.org/lib.js#sha256=abc"])
        #expect(metadata.resources == ["font": "https://cdn.example.org/font.woff"])
        #expect(metadata.connects == ["api.example.com", "self"])
        #expect(metadata.runAt == .documentStart)
        #expect(metadata.noframes)
        #expect(metadata.updateURL == "https://example.org/s.meta.js")
        #expect(metadata.downloadURL == "https://example.org/s.user.js")
        #expect(metadata.displayName(languages: ["tr-TR", "en"]) == "Örnek Betik")
        #expect(metadata.displayName(languages: ["de"]) == "Example Script")
        #expect(metadata.displayName(languages: ["en-US", "tr-TR"]) == "Example Script")
    }

    @Test("A script without a block or without a name is refused; no @run-at is document-idle")
    func refusals() throws {
        #expect(UserscriptMetadata.parse("console.log(1)") == .failure(.noMetadataBlock))
        #expect(UserscriptMetadata.parse("// ==UserScript==\n// @version 1\n// ==/UserScript==") == .failure(.noName))
        let plain = try UserscriptMetadata.parse("// ==UserScript==\n// @name A\n// ==/UserScript==").get()
        #expect(plain.runAt == .documentIdle)
        #expect(plain.grantsNone)
        let menu = try UserscriptMetadata.parse(
            "// ==UserScript==\n// @name A\n// @run-at context-menu\n// ==/UserScript=="
        ).get()
        #expect(menu.unsupportedRunAt == "context-menu")
    }

    @Test("@grant none means none even beside nothing else; unsupported grants are named")
    func grants() throws {
        let none = try UserscriptMetadata.parse("// ==UserScript==\n// @name A\n// @grant none\n// ==/UserScript==")
            .get()
        #expect(none.grantsNone)
        #expect(UserscriptRuntime.runsInPageWorld(none))
        let page = try UserscriptMetadata.parse(
            "// ==UserScript==\n// @name A\n// @grant unsafeWindow\n// @grant GM_setValue\n// ==/UserScript=="
        ).get()
        #expect(UserscriptRuntime.runsInPageWorld(page))
        #expect(UserscriptRuntime.needsBridge(page))
        let isolated = try UserscriptMetadata.parse(
            "// ==UserScript==\n// @name A\n// @grant GM_addStyle\n// @grant GM_download\n// @grant GM.openInTab\n// ==/UserScript=="
        ).get()
        #expect(!UserscriptRuntime.runsInPageWorld(isolated))
        #expect(!UserscriptRuntime.needsBridge(isolated))
        #expect(isolated.unsupportedGrants == ["GM_download", "GM_openInTab"])
    }

    @Test("Versions compare part by part as numbers, and a suffix sorts before the release")
    func versions() {
        #expect(UserscriptVersion.isNewer("1.10", than: "1.9"))
        #expect(UserscriptVersion.isNewer("2.5.117", than: "2.5.99"))
        #expect(!UserscriptVersion.isNewer("1.0", than: "1"))
        #expect(UserscriptVersion.isNewer("1.0.1", than: "1"))
        #expect(UserscriptVersion.isNewer("1.0", than: "1.0b2"))
        #expect(!UserscriptVersion.isNewer("1.0a", than: "1.0b"))
        #expect(UserscriptVersion.compare("1.1.38", "1.1.38") == .orderedSame)
    }
}

@Suite struct MatchPatternTests {
    private func matches(_ pattern: String, _ address: String) -> Bool {
        guard let rule = MatchPattern.rule(pattern) else { return false }
        return ScriptMatcher(includes: [rule], excludes: [], invalid: [], matchesNothing: false).matches(
            url: URL(string: address)!)
    }

    @Test("Scheme * is http and https only; <all_urls> adds the other schemes")
    func schemes() {
        #expect(matches("*://*/*", "http://a.test/"))
        #expect(matches("*://*/*", "https://a.test/x"))
        #expect(!matches("*://*/*", "ftp://a.test/"))
        #expect(!matches("*://*/*", "file:///etc/hosts"))
        #expect(matches("<all_urls>", "ftp://a.test/"))
        #expect(matches("<all_urls>", "file:///etc/hosts"))
        #expect(!matches("http://*/*", "https://a.test/"))
        #expect(matches("file:///Users/*", "file:///Users/me/a.html"))
    }

    @Test("*.example.com covers the domain and its subdomains, never a look-alike")
    func hosts() {
        let pattern = "https://*.example.com/*"
        #expect(matches(pattern, "https://example.com/"))
        #expect(matches(pattern, "https://a.b.example.com/x"))
        #expect(!matches(pattern, "https://badexample.com/"))
        #expect(!matches(pattern, "https://example.com.evil.test/"))
        #expect(!matches(pattern, "https://evil.test/?https://example.com/"))
        #expect(matches("https://EXAMPLE.com/*", "https://example.com/a"))
        #expect(!matches("https://example.com/*", "https://user@evil.test/?@example.com/"))
    }

    @Test("The path is matched against path and query, never the fragment")
    func paths() {
        #expect(matches("http://a.test/foo*", "http://a.test/foo?x=1"))
        #expect(matches("http://a.test/foo*", "http://a.test/foobar"))
        #expect(!matches("http://a.test/foo", "http://a.test/foo/bar"))
        #expect(!matches("http://a.test/foo", "http://a.test/foo?x"))
        #expect(matches("http://a.test/foo", "http://a.test/foo#frag"))
        #expect(matches("http://a.test/*/b", "http://a.test/x/y/b"))
        #expect(!matches("http://a.test/a.b", "http://a.test/axb"))
    }

    @Test("A pattern without a port matches any port; one with a port only that port")
    func ports() {
        #expect(matches("http://127.0.0.1/*", "http://127.0.0.1:8400/x"))
        #expect(matches("http://127.0.0.1:8400/*", "http://127.0.0.1:8400/x"))
        #expect(!matches("http://127.0.0.1:8400/*", "http://127.0.0.1:8401/x"))
        #expect(matches("http://localhost:*/*", "http://localhost:3000/"))
    }

    @Test("Patterns Chrome rejects are rejected")
    func invalid() {
        for pattern in [
            "http://*foo/*", "http://a.test", "chrome://settings/*", "http://*.*/", "http:/a.test/*", "", "*",
            "http://a.test:port/*", "file://host/x",
        ] {
            #expect(MatchPattern.rule(pattern) == nil, "\(pattern)")
        }
    }
}

@Suite struct IncludeGlobTests {
    private func matches(_ glob: String, _ address: String) -> Bool {
        guard let rule = IncludeGlob.rule(glob) else { return false }
        return ScriptMatcher(includes: [rule], excludes: [], invalid: [], matchesNothing: false).matches(
            url: URL(string: address)!)
    }

    @Test("* is anything, across slashes and dots, and the glob is case-insensitive")
    func stars() {
        #expect(matches("*", "https://a.test/x"))
        #expect(matches("http*://*.example.com/*", "https://www.example.com/a/b"))
        #expect(matches("*example.com*", "https://evil.test/?example.com"))
        #expect(matches("HTTPS://A.TEST/*", "https://a.test/x"))
        #expect(!matches("https://a.test/", "https://a.test/x"))
    }

    @Test(".tld stands for one top-level domain, two-part country domains included")
    func topLevelDomains() {
        let glob = "*://www.google.tld/*"
        #expect(matches(glob, "https://www.google.com/search"))
        #expect(matches(glob, "https://www.google.co.uk/"))
        #expect(matches(glob, "https://www.google.com.tr/"))
        #expect(!matches(glob, "https://www.google.evil.test/"))
        #expect(!matches(glob, "https://www.google.com.evil.test/"))
    }

    @Test("/…/ is a regular expression, its flags kept; a broken one is refused")
    func regularExpressions() {
        #expect(matches(#"/^https:\/\/x\.test\//"#, "https://x.test/a"))
        #expect(!matches(#"/^https:\/\/x\.test\//"#, "https://X.test/a"))
        #expect(matches(#"/^https:\/\/x\.test\//i"#, "https://X.TEST/a"))
        #expect(IncludeGlob.rule("/(/") == nil)
    }
}

@Suite struct ScriptMatcherTests {
    private func matcher(_ lines: String) throws -> ScriptMatcher {
        ScriptMatcher(
            userscript: try UserscriptMetadata.parse("// ==UserScript==\n// @name A\n\(lines)\n// ==/UserScript==")
                .get())
    }

    @Test("No @match or @include runs everywhere; only invalid patterns run nowhere")
    func defaults() throws {
        #expect(try matcher("").matches(URL(string: "https://any.test/")!))
        let broken = try matcher("// @match http://*foo/*")
        #expect(broken.matchesNothing)
        #expect(broken.invalid == ["http://*foo/*"])
        #expect(!broken.matches(URL(string: "http://xfoo/")!))
    }

    @Test("An exclude wins over an include")
    func excludes() throws {
        let rules = try matcher(
            "// @match https://*.example.com/*\n// @exclude *://*/private/*\n// @exclude-match https://admin.example.com/*"
        )
        #expect(rules.matches(URL(string: "https://www.example.com/a")!))
        #expect(!rules.matches(URL(string: "https://www.example.com/private/a")!))
        #expect(!rules.matches(URL(string: "https://admin.example.com/")!))
    }

    @Test("The JavaScript test a frame runs answers exactly what Swift answers")
    func javaScriptAgrees() throws {
        let rules = try matcher(
            """
            // @match https://*.example.com/*
            // @match http://127.0.0.1/*
            // @include *://www.google.tld/*
            // @include /^https:\\/\\/re\\.test\\//i
            // @exclude *://*/private/*
            """)
        let context = try #require(JSContext())
        let test = try #require(context.evaluateScript("(\(rules.javaScriptTest))"))
        let addresses = [
            "https://example.com/", "https://a.example.com/x?y#z", "https://badexample.com/", "http://127.0.0.1:8400/p",
            "http://127.0.0.2/", "https://www.google.co.uk/search", "https://www.google.evil.test/",
            "https://RE.test/a", "https://a.example.com/private/x", "ftp://example.com/",
        ]
        for address in addresses {
            let swift = rules.matches(URL(string: address)!)
            let javaScript = test.call(withArguments: [address])?.toBool()
            #expect(javaScript == swift, "\(address)")
        }
    }
}

extension ScriptMatcher {
    fileprivate func matches(url: URL) -> Bool { matches(url) }
}

/// The GM API, run in JavaScriptCore with stand-ins for the page: what the script sees, and what reaches the app.
@Suite struct UserscriptRuntimeTests {
    private final class Posted: @unchecked Sendable {
        var messages: [[String: Any]] = []
    }

    private func run(
        _ grants: [String], code: String, values: [String: String] = [:], href: String = "https://a.test/x",
        extra: String = "", runAt: String = "document-start"
    ) throws -> (JSContext, Posted, UserscriptInjection) {
        let header =
            "// ==UserScript==\n// @name T\n// @match https://a.test/*\n// @run-at \(runAt)\n"
            + grants.map { "// @grant \($0)\n" }.joined() + extra + "// ==/UserScript=="
        let metadata = try UserscriptMetadata.parse(header).get()
        let injection = try #require(
            UserscriptRuntime.injection(
                metadata: metadata, matcher: ScriptMatcher(userscript: metadata), id: "id1", token: "tok",
                code: [code], values: values, metadataBlock: "meta"))
        let context = try #require(JSContext())
        let posted = Posted()
        let post: @convention(block) ([String: Any]) -> Void = { posted.messages.append($0) }
        context.setObject(post, forKeyedSubscript: "__post" as NSString)
        context.evaluateScript(
            """
            var window = this;
            var location = { href: \(JavaScript.stringLiteral(href)) };
            var queued = [];
            var setTimeout = function (f) { queued.push(f); };
            var errors = [];
            var console = { log: function () {}, warn: function (m) { errors.push(String(m)); }, error: function (m, e) { errors.push(String(m) + String(e || '')); } };
            window.webkit = { messageHandlers: { __wbUS_tok: { postMessage: function (m) { __post(m); } } } };
            """)
        context.evaluateScript(injection.source)
        return (context, posted, injection)
    }

    @Test("Stored values arrive synchronously; writes reach the app and the page's copy at once")
    func values() throws {
        let (context, posted, injection) = try run(
            ["GM_getValue", "GM_setValue", "GM_deleteValue", "GM_listValues"],
            code: """
                window.before = GM_getValue('count', 0);
                GM_setValue('count', before + 1);
                GM_setValue('obj', {a: [1, 2]});
                window.after = GM_getValue('count');
                window.copy = GM_getValue('obj');
                copy.a.push(3);
                window.again = GM_getValue('obj').a.length;
                GM_deleteValue('gone');
                window.keys = GM_listValues().sort().join(',');
                window.fallback = GM_getValue('missing', 'dflt');
                """, values: ["count": "41", "gone": "true"])
        #expect(injection.world == .isolated(name: "wb-userscript-id1"))
        #expect(injection.handlerName == "__wbUS_tok")
        #expect(injection.injectionTime == 0)
        #expect(context.objectForKeyedSubscript("before").toInt32() == 41)
        #expect(context.objectForKeyedSubscript("after").toInt32() == 42)
        #expect(context.objectForKeyedSubscript("again").toInt32() == 2)
        #expect(context.objectForKeyedSubscript("keys").toString() == "count,obj")
        #expect(context.objectForKeyedSubscript("fallback").toString() == "dflt")
        let ops = posted.messages.map { "\($0["op"] ?? "")" + ":" + "\($0["key"] ?? "")" }
        #expect(ops == ["set:count", "set:obj", "delete:gone"])
        #expect(posted.messages[1]["value"] as? String == #"{"a":[1,2]}"#)
    }

    @Test("A value over the budget is refused in the page and never sent")
    func budget() throws {
        let (context, posted, _) = try run(
            ["GM_setValue", "GM_getValue"],
            code: "GM_setValue('big', new Array(70000).join('x')); window.big = GM_getValue('big', 'none');")
        #expect(context.objectForKeyedSubscript("big").toString() == "none")
        #expect(posted.messages.isEmpty)
        #expect(ScriptStorageBudget.allows(setting: "k", to: "1", in: [:]))
        #expect(!ScriptStorageBudget.allows(setting: "k", to: String(repeating: "x", count: 70_000), in: [:]))
    }

    @Test("@grant none gets no handler and no storage; only GM_info")
    func grantNone() throws {
        let (context, _, injection) = try run(
            ["none"], code: "window.kinds = [typeof GM_info, typeof GM_setValue, GM_info.script.name].join(',');")
        #expect(injection.world == .page)
        #expect(injection.handlerName == nil)
        #expect(context.objectForKeyedSubscript("kinds").toString() == "object,undefined,T")
    }

    @Test("A granted function the browser lacks throws a clear error instead of doing nothing")
    func unsupported() throws {
        let (context, _, _) = try run(
            ["GM_download"], code: "try { GM_download('x'); } catch (e) { window.message = e.message; }")
        #expect(context.objectForKeyedSubscript("message").toString() == "GM_download is not supported by this browser")
    }

    @Test("A frame the patterns do not match runs nothing")
    func frameCheck() throws {
        let (context, _, _) = try run(["none"], code: "window.ran = true;", href: "https://b.test/")
        #expect(context.objectForKeyedSubscript("ran").isUndefined)
    }

    @Test("document-idle waits for a turn of the event loop; document-end runs at once")
    func timing() throws {
        let (idle, _, idleInjection) = try run(["none"], code: "window.ran = true;", runAt: "document-idle")
        #expect(idleInjection.injectionTime == 1)
        #expect(idle.objectForKeyedSubscript("ran").isUndefined)
        idle.evaluateScript("queued.forEach(function (f) { f(); });")
        #expect(idle.objectForKeyedSubscript("ran").toBool())
        let (end, _, endInjection) = try run(["none"], code: "window.ran = true;", runAt: "document-end")
        #expect(endInjection.injectionTime == 1)
        #expect(end.objectForKeyedSubscript("ran").toBool())
    }

    @Test("GM_xmlhttpRequest posts the request and the app's answer reaches onload and the promise")
    func request() throws {
        let (context, posted, injection) = try run(
            ["GM_xmlhttpRequest", "GM.xmlHttpRequest"],
            code: """
                GM_xmlhttpRequest({ method: 'POST', url: 'https://api.test/x', headers: { 'X-A': 1 }, data: 'body',
                  responseType: 'json', onload: function (r) { window.loaded = r.status + ':' + r.response.ok; } });
                GM.xmlHttpRequest({ url: 'https://api.test/y' }).catch(function (r) { window.failed = r.error; });
                """)
        #expect(posted.messages.count == 2)
        let first = posted.messages[0]
        #expect(first["op"] as? String == "xhr")
        #expect(first["method"] as? String == "POST")
        #expect(first["data"] as? String == "body")
        #expect(first["responseType"] as? String == "json")
        let request = try #require(UserscriptMessage(body: first))
        guard case .request(let parsed) = request else {
            Issue.record("not a request")
            return
        }
        #expect(parsed.headers == ["X-A": "1"])
        let response = UserscriptResponse(
            status: 200, statusText: "OK", headers: "", finalURL: "https://api.test/x", mimeType: "application/json",
            body: Data(#"{"ok":true}"#.utf8))
        context.evaluateScript(
            UserscriptRuntime.reply(injection.replyName, id: parsed.id, response: response, binary: false))
        #expect(context.objectForKeyedSubscript("loaded").toString() == "200:true")
        context.evaluateScript(UserscriptRuntime.reply(injection.replyName, id: 2, error: "Not in @connect"))
        // The promise settles on the next microtask.
        context.evaluateScript("")
        #expect(context.objectForKeyedSubscript("failed").toString() == "Not in @connect")
    }
}

@Suite struct UserscriptBridgeTests {
    @Test("Requests keep only safe methods and headers; cookies and hosts cannot be set by the script")
    func requests() throws {
        let message: [String: Any] = [
            "op": "xhr", "id": 3, "method": "get", "url": "https://api.test/a",
            "headers": ["Cookie": "x", "Host": "evil", "X-Ok": "1", "Sec-Fetch-Site": "none"], "timeout": 500_000,
        ]
        guard case .request(let request) = try #require(UserscriptMessage(body: message)) else {
            Issue.record("not a request")
            return
        }
        #expect(request.method == "GET")
        #expect(request.headers == ["X-Ok": "1"])
        #expect(request.timeout == 120)
        #expect(UserscriptMessage(body: ["op": "xhr", "id": 1, "url": "file:///etc/passwd"]) == nil)
        #expect(UserscriptMessage(body: ["op": "xhr", "id": 1, "url": "https://a.test/", "method": "TRACE"]) == nil)
    }

    @Test("@connect covers the listed domain and its subdomains, self is the page, and nothing else")
    func connect() {
        let page = URL(string: "https://site.test/p")
        let connects = ["api.example.com", "self"]
        #expect(ConnectPolicy.allows(URL(string: "https://api.example.com/x")!, connects: connects, page: page))
        #expect(ConnectPolicy.allows(URL(string: "https://v2.api.example.com/x")!, connects: connects, page: page))
        #expect(!ConnectPolicy.allows(URL(string: "https://example.com/x")!, connects: connects, page: page))
        #expect(!ConnectPolicy.allows(URL(string: "https://evilapi.example.com/")!, connects: connects, page: page))
        #expect(ConnectPolicy.allows(URL(string: "https://site.test/data")!, connects: connects, page: page))
        #expect(!ConnectPolicy.allows(URL(string: "https://a.test/")!, connects: [], page: page))
        #expect(ConnectPolicy.allows(URL(string: "https://a.test/")!, connects: ["*"], page: page))
    }

    @Test("A @require with an integrity fragment must match it")
    func integrity() {
        let data = Data("abc".utf8)
        let hex = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        #expect(RequireIntegrity.check(data, from: "https://a.test/l.js#sha256=\(hex)"))
        #expect(
            RequireIntegrity.check(
                data, from: "https://a.test/l.js#sha256-ungWv48Bz+pBQUDeXa4iI7ADYaOWF3qctBD/YfIAFa0="))
        #expect(!RequireIntegrity.check(Data("abd".utf8), from: "https://a.test/l.js#sha256=\(hex)"))
        #expect(RequireIntegrity.check(data, from: "https://a.test/l.js"))
    }

    @Test("Only .user.js addresses open the install sheet; updates look at @updateURL first")
    func addresses() throws {
        #expect(UserscriptAddress.isInstallable(URL(string: "https://x.test/a.user.js")!))
        #expect(UserscriptAddress.isInstallable(URL(string: "http://127.0.0.1:8400/s/A.USER.JS?x=1")!))
        #expect(!UserscriptAddress.isInstallable(URL(string: "https://x.test/a.js")!))
        #expect(!UserscriptAddress.isInstallable(URL(string: "file:///a.user.js")!))
        var metadata = UserscriptMetadata(name: "A")
        metadata.updateURL = "https://x.test/a.meta.js"
        #expect(
            UserscriptAddress.updateCheckURL(metadata: metadata, installedFrom: "https://y.test/a.user.js")?
                .absoluteString == "https://x.test/a.meta.js")
        #expect(
            UserscriptAddress.downloadURL(metadata: metadata, installedFrom: "https://y.test/a.user.js")?
                .absoluteString == "https://y.test/a.user.js")
    }
}
