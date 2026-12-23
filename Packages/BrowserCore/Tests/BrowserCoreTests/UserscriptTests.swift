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
        // GM_xmlhttpRequest reaches past the page, so `auto` keeps the script out of the page's world.
        let isolated = try UserscriptMetadata.parse(
            "// ==UserScript==\n// @name A\n// @grant GM_addStyle\n// @grant GM_download\n// @grant GM.xmlHttpRequest\n// ==/UserScript=="
        ).get()
        #expect(!UserscriptRuntime.runsInPageWorld(isolated))
        #expect(UserscriptRuntime.needsBridge(isolated))
        #expect(isolated.unsupportedGrants.isEmpty)
        let local = try UserscriptMetadata.parse(
            "// ==UserScript==\n// @name A\n// @grant GM_addStyle\n// @grant GM_getValue\n// ==/UserScript=="
        ).get()
        #expect(UserscriptRuntime.runsInPageWorld(local))
        #expect(!UserscriptRuntime.needsBridge(local))
    }

    /// The page's world is the page's: a page script that ran first can replace the built-ins a
    /// script injected at document end calls, and take its handler and whatever it is answered. So a
    /// function that reaches past the page (requests with the user's cookies, `HttpOnly` cookies) is
    /// never given there, whatever else the script asks for, unless the user put it there
    /// (docs/bugs/2026-11-15-page-takes-userscript-bridge.md). `GM_openInTab` is page-safe since
    /// it follows the page's own window rule (`UserscriptWorldTests.openInTabIsPageSafe`).
    @Test(
        "A script that may send requests or read cookies runs in its own world, unsafeWindow or not",
        arguments: ["GM_xmlhttpRequest", "GM.xmlHttpRequest", "GM_cookie", "GM.cookie"])
    func privilegedGrantsStayOutOfThePage(grant: String) throws {
        for lines in [
            "// @grant unsafeWindow\n", "// @grant unsafeWindow\n// @grant GM_setValue\n",
            "// @grant unsafeWindow\n// @inject-into page\n", "// @inject-into page\n",
            "// @grant unsafeWindow\n// @inject-into auto\n",
        ] {
            let metadata = try UserscriptMetadata.parse(
                "// ==UserScript==\n// @name A\n// @grant \(grant)\n\(lines)// ==/UserScript=="
            ).get()
            #expect(!UserscriptRuntime.runsInPageWorld(metadata), "\(grant) with \(lines)")
            let injection = try #require(
                UserscriptRuntime.injection(
                    metadata: metadata, matcher: ScriptMatcher(userscript: metadata), id: "id1",
                    channel: UserscriptRuntimeTests.channel, code: [""], values: [:], metadataBlock: ""))
            #expect(injection.world == .isolated(name: "wb-userscript-id1"))
        }
    }

    @Test("unsafeWindow alone, or with page-safe grants, still runs among the page's scripts")
    func unsafeWindowStaysInThePage() throws {
        for lines in [
            "// @grant unsafeWindow\n", "// @grant unsafeWindow\n// @grant GM_getValue\n// @grant GM_addStyle\n",
            "// @grant unsafeWindow\n// @grant window.onurlchange\n// @inject-into page\n",
            // Full-screen listeners only hear what the page could see for itself (C44).
            "// @grant unsafeWindow\n// @grant GM_addFullscreenListener\n// @grant GM.removeFullscreenListener\n",
        ] {
            let metadata = try UserscriptMetadata.parse("// ==UserScript==\n// @name A\n\(lines)// ==/UserScript==")
                .get()
            #expect(UserscriptRuntime.runsInPageWorld(metadata), "\(lines)")
        }
    }

    @Test("@inject-into picks the world over the grants; @unwrap is the page's world without the API")
    func injectInto() throws {
        func parse(_ lines: String) throws -> UserscriptMetadata {
            try UserscriptMetadata.parse("// ==UserScript==\n// @name A\n\(lines)// ==/UserScript==").get()
        }
        let content = try parse("// @grant none\n// @inject-into content\n")
        #expect(content.injectInto == .content)
        #expect(!UserscriptRuntime.runsInPageWorld(content))
        let page = try parse("// @grant GM_setValue\n// @inject-into page\n")
        #expect(UserscriptRuntime.runsInPageWorld(page))
        let unknown = try parse("// @inject-into somewhere\n")
        #expect(unknown.injectInto == .auto)
        let unwrap = try parse("// @grant GM_setValue\n// @unwrap\n")
        #expect(unwrap.unwrap)
        #expect(UserscriptRuntime.runsInPageWorld(unwrap))
        #expect(!UserscriptRuntime.needsBridge(unwrap))
        let body = try parse("// @run-at document-body\n")
        #expect(body.runAt == .documentBody)
    }

    @Test("GM.* grants map to the underscore names, GM.getResourceUrl included")
    func promiseNames() throws {
        let metadata = try UserscriptMetadata.parse(
            "// ==UserScript==\n// @name A\n// @grant GM.getResourceUrl\n// @grant GM.xmlHttpRequest\n// @grant GM.cookie\n// @grant GM_cookie.list\n// @grant window.onurlchange\n// ==/UserScript=="
        ).get()
        #expect(metadata.grantedFunctions == ["GM_cookie", "GM_getResourceURL", "GM_xmlhttpRequest"])
        #expect(metadata.unsupportedGrants.isEmpty)
        #expect(metadata.grantsURLChange)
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

    static let channel = UserscriptChannel(handlerName: "__wbUS_tok", hookName: "__wbUSReply_hook", secret: "s3cret")

    private func run(
        _ grants: [String], code: String, values: [String: String] = [:], href: String = "https://a.test/x",
        extra: String = "", runAt: String = "document-start", resources: [String: UserscriptResource] = [:],
        page: String = ""
    ) throws -> (JSContext, Posted, UserscriptInjection) {
        let header =
            "// ==UserScript==\n// @name T\n// @match https://a.test/*\n// @run-at \(runAt)\n"
            + grants.map { "// @grant \($0)\n" }.joined() + extra + "// ==/UserScript=="
        let metadata = try UserscriptMetadata.parse(header).get()
        let injection = try #require(
            UserscriptRuntime.injection(
                metadata: metadata, matcher: ScriptMatcher(userscript: metadata), id: "id1", channel: Self.channel,
                code: [code], values: values, resources: resources, metadataBlock: "meta"))
        let context = try #require(JSContext())
        let posted = Posted()
        let post: @convention(block) ([String: Any]) -> Void = { posted.messages.append($0) }
        context.setObject(post, forKeyedSubscript: "__post" as NSString)
        let btoa: @convention(block) (String) -> String = {
            Data($0.unicodeScalars.map { UInt8($0.value & 0xff) }).base64EncodedString()
        }
        let atob: @convention(block) (String) -> String = {
            String((Data(base64Encoded: $0) ?? Data()).map { Character(Unicode.Scalar($0)) })
        }
        context.setObject(btoa, forKeyedSubscript: "__btoa" as NSString)
        context.setObject(atob, forKeyedSubscript: "__atob" as NSString)
        // `webkit` as WebKit has it (measured on 2026-11-21 in the Mac's WebKit): a property of the
        // window the page cannot replace, whose `messageHandlers` is a getter on its prototype that
        // the page can replace, and whose handlers are not listed.
        context.evaluateScript(
            """
            var window = this;
            var location = { href: \(JavaScript.stringLiteral(href)) };
            var queued = [];
            var setTimeout = function (f) { queued.push(f); };
            var flush = function () { while (queued.length) { queued.shift()(); } };
            var btoa = function (s) { return __btoa(s); }, atob = function (s) { return __atob(s); };
            var errors = [];
            var console = { log: function () {}, warn: function (m) { errors.push(String(m)); }, error: function (m, e) { errors.push(String(m) + String(e || '')); } };
            (function () {
              var handlers = {};
              handlers[\(JavaScript.stringLiteral(Self.channel.handlerName))] = { postMessage: function (m) { __post(m); } };
              var WebKitNamespace = function () {};
              Object.defineProperty(WebKitNamespace.prototype, 'messageHandlers', { configurable: true, get: function () { return handlers; } });
              Object.defineProperty(window, 'webkit', { value: new WebKitNamespace(), configurable: false, writable: false });
            })();
            // What the page and the script keep, and every name on the window before anything ran.
            var pageState = {}, results = {};
            var namesBefore = Object.getOwnPropertyNames(window), symbolsBefore = Object.getOwnPropertySymbols(window).length;
            """)
        // A page-world script at document end has its binding put in at document start, before the
        // page's own scripts, which ran before the script itself.
        if let binding = UserscriptRuntime.bindingInjection(for: injection) { context.evaluateScript(binding.source) }
        context.evaluateScript(page)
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
        // Only values: a page-safe grant, so the page's world.
        #expect(injection.world == .page)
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

    @Test("A granted function the browser lacks returns undefined and is reported once, never throws")
    func unsupported() throws {
        let (context, posted, _) = try run(
            ["GM_setValue", "GM_fancyThing"],
            code: "window.first = typeof GM_fancyThing(); GM_fancyThing(); window.done = true;")
        #expect(context.objectForKeyedSubscript("first").toString() == "undefined")
        #expect(context.objectForKeyedSubscript("done").toBool())
        let reports = posted.messages.filter { $0["op"] as? String == "unsupported" }
        #expect(reports.count == 1)
        #expect(reports.first?["name"] as? String == "GM_fancyThing")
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
        let request = try #require(UserscriptMessage(body: first, page: nil))
        guard case .request(let parsed) = request else {
            Issue.record("not a request")
            return
        }
        #expect(parsed.headers == ["X-A": "1"])
        let response = UserscriptResponse(
            status: 200, statusText: "OK", headers: "", finalURL: "https://api.test/x", mimeType: "application/json",
            body: Data(#"{"ok":true}"#.utf8))
        #expect(injection.world == .isolated(name: "wb-userscript-id1"))
        let secondID = try #require((posted.messages[1]["id"] as? NSNumber)?.intValue)
        context.evaluateScript(UserscriptRuntime.reply(Self.channel, id: parsed.id, response: response, binary: false))
        #expect(context.objectForKeyedSubscript("loaded").toString() == "200:true")
        context.evaluateScript(UserscriptRuntime.reply(Self.channel, id: secondID, error: "Not in @connect"))
        // The promise settles on the next microtask.
        context.evaluateScript("")
        #expect(context.objectForKeyedSubscript("failed").toString() == "Not in @connect")
    }
}

extension UserscriptRuntimeTests {
    private func ops(_ posted: Posted) -> [String] { posted.messages.compactMap { $0["op"] as? String } }

    @Test("Functions that used to throw now do their part: tabs, notifications, clipboard, downloads")
    func formerlyUnsupported() throws {
        let (context, posted, _) = try run(
            ["GM_openInTab", "GM_notification", "GM_setClipboard", "GM_download"],
            code: """
                var tab = GM_openInTab('/next', { active: false, insert: false });
                window.closedBefore = tab.closed;
                tab.onclose = function () { window.onclosed = true; };
                tab.close();
                GM_notification({ title: 'T', text: 'Hello' });
                GM_notification('Plain', 'Title');
                window.copied = typeof GM_setClipboard('x');
                GM_download({ url: 'https://a.test/f.zip', onerror: function (e) { window.refused = e.error; } });
                """)
        context.evaluateScript("flush();")
        #expect(ops(posted) == ["openTab", "closeTab", "notify", "notify", "download"])
        #expect(
            posted.messages[0]["url"] as? String == "/next"
                || posted.messages[0]["url"] as? String == "https://a.test/next")
        #expect(posted.messages[0]["active"] as? Bool == false)
        #expect(posted.messages[0]["insert"] as? Bool == false)
        #expect(context.objectForKeyedSubscript("closedBefore").toBool() == false)
        #expect(context.objectForKeyedSubscript("onclosed").toBool())
        #expect(posted.messages[3]["title"] as? String == "Title")
        #expect(posted.messages[3]["text"] as? String == "Plain")
        #expect(context.objectForKeyedSubscript("copied").toString() == "undefined")
        #expect(context.objectForKeyedSubscript("refused").toString() == "not_supported")
    }

    @Test("Menu commands are registered with the app and run when the app says so, with the secret only")
    func menuCommands() throws {
        let (context, posted, _) = try run(
            ["GM_registerMenuCommand", "GM_unregisterMenuCommand"],
            code: """
                window.runs = 0;
                var id = GM_registerMenuCommand('Do it', function () { window.runs += 1; });
                var gone = GM_registerMenuCommand('Gone', function () { window.runs += 100; });
                GM_unregisterMenuCommand(gone);
                window.firstID = id;
                """)
        #expect(ops(posted) == ["menu", "menu", "unmenu"])
        #expect(posted.messages[0]["title"] as? String == "Do it")
        let id = try #require(context.objectForKeyedSubscript("firstID").toString())
        context.evaluateScript(UserscriptRuntime.deliver(Self.channel, kind: "menu", id: id))
        context.evaluateScript(UserscriptRuntime.deliver(Self.channel, kind: "menu", id: "2"))
        let forged = UserscriptChannel(handlerName: "x", hookName: Self.channel.hookName, secret: "guess")
        context.evaluateScript(UserscriptRuntime.deliver(forged, kind: "menu", id: id))
        #expect(context.objectForKeyedSubscript("runs").toInt32() == 1)
        // The hook cannot be replaced by the page.
        context.evaluateScript("window.__wbUSReply_hook = function () { window.hijacked = true; };")
        context.evaluateScript(UserscriptRuntime.deliver(Self.channel, kind: "menu", id: id))
        #expect(context.objectForKeyedSubscript("runs").toInt32() == 2)
        #expect(context.objectForKeyedSubscript("hijacked").isUndefined)
    }

    @Test("A value another tab wrote reaches the listeners with remote set, and the copy follows")
    func remoteValues() throws {
        let (context, posted, _) = try run(
            [
                "GM_getValue", "GM_setValue", "GM_addValueChangeListener", "GM_getValues", "GM_setValues",
                "GM_deleteValues",
            ],
            code: """
                window.seen = [];
                GM_addValueChangeListener('k', function (key, oldValue, newValue, remote) { seen.push([key, oldValue, newValue, remote].join('|')); });
                GM_setValues({ k: 1, j: 'x' });
                window.batch = JSON.stringify(GM_getValues(['k', 'j']));
                window.defaults = JSON.stringify(GM_getValues({ missing: 5 }));
                GM_deleteValues(['j']);
                window.read = GM_getValue;
                """)
        #expect(ops(posted) == ["set", "set", "delete"])
        #expect(context.objectForKeyedSubscript("batch").toString() == #"{"k":1,"j":"x"}"#)
        #expect(context.objectForKeyedSubscript("defaults").toString() == #"{"missing":5}"#)
        context.evaluateScript(
            UserscriptRuntime.deliver(Self.channel, kind: "value", id: 0, payload: ["key": "k", "value": "2"]))
        context.evaluateScript("window.now = read('k');")
        #expect(context.objectForKeyedSubscript("now").toInt32() == 2)
        #expect(context.evaluateScript("seen.join(';')").toString() == "k||1|false;k|1|2|true")
    }

    /// A document with WebKit's `addEventListener` on `EventTarget.prototype`, and `fire(type)` to
    /// send the document an event, for the full-screen tests (C44).
    private static let screenPage = """
        var EventTarget = function () {};
        EventTarget.prototype.addEventListener = function (type, fn) {
          this.l = this.l || {};
          (this.l[type] = this.l[type] || []).push(fn);
        };
        window.EventTarget = EventTarget;
        window.document = new EventTarget();
        document.fullscreenElement = null;
        var fire = function (type) { (document.l[type] || []).forEach(function (fn) { fn({ type: type }); }); };
        """

    @Test("Full-screen listeners hear the page's element full screen and the browser's player, each change once")
    func fullscreenListeners() throws {
        let (context, posted, injection) = try run(
            ["GM_addFullscreenListener", "GM_removeFullscreenListener"],
            code: """
                window.heard = [];
                var id = GM_addFullscreenListener(function (e) { heard.push(e.kind + ':' + e.fullscreen); });
                var gone = GM_addFullscreenListener(function (e) { heard.push('removed'); });
                GM_removeFullscreenListener(gone);
                window.promised = typeof GM.addFullscreenListener === 'function';
                """, page: Self.screenPage)
        // The player's events come from the app, so the script has a handler; it posts nothing itself.
        #expect(injection.handlerName != nil)
        #expect(ops(posted).isEmpty)
        // WebKit sends both the standard and the prefixed event; the listener hears one change.
        context.evaluateScript(
            "document.fullscreenElement = {}; fire('fullscreenchange'); fire('webkitfullscreenchange');")
        context.evaluateScript(UserscriptRuntime.playerFullscreen(Self.channel, on: true))
        context.evaluateScript(UserscriptRuntime.playerFullscreen(Self.channel, on: true))
        context.evaluateScript(UserscriptRuntime.playerFullscreen(Self.channel, on: false))
        context.evaluateScript("document.fullscreenElement = null; fire('fullscreenchange');")
        // Only the app, with the script's secret, speaks for the player.
        let forged = UserscriptChannel(handlerName: "x", hookName: Self.channel.hookName, secret: "guess")
        context.evaluateScript(UserscriptRuntime.playerFullscreen(forged, on: true))
        #expect(
            context.evaluateScript("heard.join(',')").toString()
                == "page:true,player:true,player:false,page:false")
        #expect(context.objectForKeyedSubscript("promised").toBool())
    }

    @Test("A page that replaced addEventListener first is handed native code, not the runtime's source")
    func fullscreenListenerShowsNoSource() throws {
        let (context, _, _) = try run(
            ["GM_addFullscreenListener"], code: "GM_addFullscreenListener(function () {});",
            runAt: "document-end",
            page: Self.screenPage + """
                window.taken = [];
                var own = EventTarget.prototype.addEventListener;
                EventTarget.prototype.addEventListener = function (type, fn) {
                  taken.push(Function.prototype.toString.call(fn));
                  return own.apply(this, arguments);
                };
                """)
        let taken = try #require(context.evaluateScript("JSON.stringify(taken)").toString())
        #expect(taken.contains("fullscreenchange") == false)
        #expect(taken.contains("[native code]"))
        #expect(!taken.contains("tellScreen") && !taken.contains("secret"))
    }

    @Test("Without the grant the runtime listens to nothing and the app's player message is ignored")
    func fullscreenNeedsTheGrant() throws {
        let (context, _, _) = try run(
            ["GM_setValue"], code: "window.ok = typeof GM_addFullscreenListener === 'undefined';",
            page: Self.screenPage)
        #expect(context.objectForKeyedSubscript("ok").toBool())
        #expect(context.evaluateScript("document.l === undefined").toBool())
    }

    @Test("Tab objects and cookies come back through calls the app answers")
    func calls() throws {
        let (context, posted, _) = try run(
            ["GM_getTab", "GM_saveTab", "GM_getTabs", "GM_cookie"],
            code: """
                GM_saveTab({ a: 1 });
                GM_getTab(function (t) { window.tab = JSON.stringify(t); });
                GM_getTabs(function (all) { window.tabs = JSON.stringify(all); });
                GM_cookie.list({ name: 'sid' }, function (list, error) { window.cookie = list[0].value; });
                GM_cookie('set', { name: 'x' }, function (error) { window.setError = error; });
                """)
        #expect(ops(posted) == ["saveTab", "getTab", "getTabs", "cookie"])
        func id(_ index: Int) -> Int { (posted.messages[index]["id"] as? NSNumber)?.intValue ?? -1 }
        context.evaluateScript(
            UserscriptRuntime.deliver(Self.channel, kind: "call", id: id(1), payload: ["value": #"{"a":1}"#]))
        context.evaluateScript(
            UserscriptRuntime.deliver(Self.channel, kind: "call", id: id(2), payload: ["tabs": ["3": #"{"b":2}"#]]))
        context.evaluateScript(
            UserscriptRuntime.deliver(
                Self.channel, kind: "call", id: id(3), payload: ["cookies": [["name": "sid", "value": "v1"]]]))
        context.evaluateScript("flush();")
        #expect(context.objectForKeyedSubscript("tab").toString() == #"{"a":1}"#)
        #expect(context.objectForKeyedSubscript("tabs").toString() == #"{"3":{"b":2}}"#)
        #expect(context.objectForKeyedSubscript("cookie").toString() == "v1")
        #expect(context.objectForKeyedSubscript("setError").toString() == "This browser only lists cookies")
        #expect(posted.messages[3]["name"] as? String == "sid")
    }

    @Test("Resources pinned at install come back as text; a missing one is null")
    func resources() throws {
        let (context, _, _) = try run(
            ["GM_getResourceText", "GM.getResourceUrl"],
            code: """
                window.css = GM_getResourceText('style');
                window.missing = GM_getResourceText('nope') === null;
                window.data = GM_getResourceURL('style', false);
                window.hasPromise = typeof GM.getResourceUrl;
                """,
            resources: ["style": UserscriptResource(mimeType: "text/css", data: Data("a{b:c}".utf8))])
        #expect(context.objectForKeyedSubscript("css").toString() == "a{b:c}")
        #expect(context.objectForKeyedSubscript("missing").toBool())
        #expect(context.objectForKeyedSubscript("data").toString() == "data:text/css;base64,YXtiOmN9")
        #expect(context.objectForKeyedSubscript("hasPromise").toString() == "function")
    }

    @Test("Requests send binary bodies as base64, credentials as Basic, and walk the ready states")
    func requestDetails() throws {
        let (context, posted, _) = try run(
            ["GM_xmlhttpRequest"],
            code: """
                window.states = [];
                GM_xmlhttpRequest({ method: 'PUT', url: 'https://api.test/b', data: new Uint8Array([0, 255, 7]),
                  user: 'me', password: 'pw', anonymous: true, overrideMimeType: 'text/plain; charset=x-user-defined',
                  responseType: 'arraybuffer',
                  onreadystatechange: function (r) { states.push(r.readyState); },
                  onprogress: function (r) { window.progress = r.loaded + '/' + r.total; },
                  onload: function (r) { window.bytes = Array.prototype.slice.call(new Uint8Array(r.response)).join(','); } });
                """)
        let message = posted.messages[0]
        #expect(message["dataBase64"] as? String == "AP8H")
        #expect((message["headers"] as? [String: String])?["Authorization"] == "Basic bWU6cHc=")
        #expect(message["anonymous"] as? Bool == true)
        guard case .request(let request) = try #require(UserscriptMessage(body: message, page: nil)) else {
            Issue.record("not a request")
            return
        }
        #expect(request.body == Data([0, 255, 7]))
        #expect(request.anonymous)
        #expect(request.wantsBinary)
        context.evaluateScript("flush();")
        let response = UserscriptResponse(
            status: 200, statusText: "OK", headers: "", finalURL: "https://api.test/b",
            mimeType: "application/octet-stream",
            body: Data([1, 2]))
        context.evaluateScript(UserscriptRuntime.reply(Self.channel, id: request.id, response: response, binary: true))
        #expect(context.objectForKeyedSubscript("bytes").toString() == "1,2")
        #expect(context.objectForKeyedSubscript("progress").toString() == "2/2")
        #expect(context.evaluateScript("states.join(',')").toString() == "1,2,3,4")
    }

    @Test("@unwrap runs the code as written, at the top level, and stops in a frame it does not match")
    func unwrap() throws {
        let header = "// ==UserScript==\n// @name U\n// @match https://a.test/*\n// @unwrap\n// ==/UserScript=="
        let metadata = try UserscriptMetadata.parse(header).get()
        let injection = try #require(
            UserscriptRuntime.injection(
                metadata: metadata, matcher: ScriptMatcher(userscript: metadata), id: "u", channel: Self.channel,
                code: ["var topLevel = 42;"], values: [:], metadataBlock: ""))
        #expect(injection.world == .page)
        #expect(injection.handlerName == nil)
        let context = try #require(JSContext())
        context.evaluateScript("var location = { href: 'https://a.test/' };")
        context.evaluateScript(injection.source)
        #expect(context.objectForKeyedSubscript("topLevel").toInt32() == 42)
        let other = try #require(JSContext())
        other.evaluateScript("var location = { href: 'https://b.test/' };")
        other.evaluateScript(injection.source)
        #expect(other.objectForKeyedSubscript("topLevel").isUndefined)
    }

    /// Why only page-safe grants go into the page's world: a script injected at document end finds
    /// the page's own scripts already ran, and a page that replaced `Reflect.apply` is handed the
    /// handler with the first message. What it can post there is what the script was granted, so a
    /// handler that sends requests or reads cookies must never be in that world.
    @Test("A page that ran first takes a page-world script's handler at document end")
    func pageTakesTheHandlerAtDocumentEnd() throws {
        let page = """
            var stolen = null, realApply = Reflect.apply;
            Reflect.apply = function (f, self, args) {
              if (self && typeof self.postMessage === 'function') { stolen = self; }
              return realApply(f, self, args);
            };
            """
        let (context, posted, injection) = try run(
            ["GM_setValue", "unsafeWindow"], code: "GM_setValue('k', 1);", runAt: "document-idle", page: page)
        #expect(injection.world == .page)
        #expect(injection.injectionTime == 1, "injected after the page's scripts")
        context.evaluateScript("flush();")
        #expect(posted.messages.count == 1)
        #expect(context.evaluateScript("stolen !== null").toBool(), "the page holds the handler")
        // What it can post with it is what the script was granted: here its own values.
        context.evaluateScript("stolen.postMessage({ op: 'set', key: 'k', value: '2' });")
        #expect(posted.messages.count == 2)
    }

    /// docs/bugs/2026-11-16-userscript-hook-name-links-sites.md. A page-world script used to get
    /// the app's answers through `window.__wbUSReply_<launch token>_<id>`, which
    /// `Object.getOwnPropertyNames(window)` lists. The app gives a script one channel for the whole
    /// launch, so the name was the same on every site: two sites could tell they saw the same
    /// browser, and every site learned that a userscript runs, and which one. Two page loads with
    /// the same channel stand for two sites here. Each page runs first and replaces what a bridge
    /// passes through, the `messageHandlers` getter included, then looks for anything the
    /// browser's scripts left. It must find nothing new and be handed no name of the channel,
    /// while the script still gets its answers. A script that goes in at document end shows the
    /// most: it comes after the page's scripts.
    @Test("A page-world script leaves no name on the page and hands the page none, page after page")
    func pageFindsNoReplyHook() throws {
        let page = """
            (function () {
              var seen = pageState.seen = [];
              var keep = function (v) { try { seen.push(typeof v === 'string' ? v : JSON.stringify(v)); } catch (e) {} };
              var define = Object.defineProperty, apply = Reflect.apply;
              Object.defineProperty = function (o, k, d) { keep(String(k)); return define(o, k, d); };
              Reflect.apply = function (f, t, a) { for (var i = 0; a && i < a.length; i++) { keep(a[i]); } return apply(f, t, a); };
              var proto = Object.getPrototypeOf(window.webkit);
              var get = Object.getOwnPropertyDescriptor(proto, 'messageHandlers').get;
              define(proto, 'messageHandlers', { configurable: true, get: function () {
                return new Proxy(apply(get, this, []), { get: function (t, k) { keep(String(k)); return t[k]; } });
              } });
            })();
            """
        var found: [[String]] = []
        for _ in 1...2 {
            let (context, posted, injection) = try run(
                ["GM_saveTab", "GM_getTab"],
                code: "GM_saveTab({ n: 1 }); GM_getTab(function (tab) { results.answered = tab.n; });",
                runAt: "document-idle", page: page)
            #expect(injection.world == .page && injection.injectionTime == 1)
            context.evaluateScript("flush();")
            let call = try #require(posted.messages.first { $0["op"] as? String == "getTab" })
            let id = try #require((call["id"] as? NSNumber)?.intValue)
            context.evaluateScript(
                UserscriptRuntime.deliver(Self.channel, kind: "call", id: id, payload: ["value": #"{"n":1}"#]))
            #expect(context.evaluateScript("results.answered").toInt32() == 1, "the app's answer reached the script")
            let newNames =
                "Object.getOwnPropertyNames(window).filter(function (n) { return namesBefore.indexOf(n) < 0; })"
            let added = context.evaluateScript(newNames).toArray()?.map { "\($0)" } ?? ["?"]
            #expect(context.evaluateScript("Object.getOwnPropertySymbols(window).length === symbolsBefore").toBool())
            let seen = context.evaluateScript("pageState.seen").toArray()?.map { "\($0)" } ?? []
            let handed = seen.filter { text in
                [Self.channel.handlerName, Self.channel.hookName, Self.channel.secret].contains { text.contains($0) }
            }
            found.append(added + handed)
        }
        #expect(found == [[], []], "what each page found the browser's scripts left: \(found)")
    }

    /// Where a script's binding is made decides whether a page sees the handler's name: only a
    /// page-world script that goes in at document end comes after the page's scripts, so its
    /// binding goes in apart, at document start, in the page's world and the same frames. Every
    /// other script declares its binding in its own source, before anything of the page or of its
    /// own world can watch; a script that posts nothing has none.
    @Test("Only a page-world script at document end gets its binding at document start, apart from its code")
    func bindingPlace() throws {
        func injection(_ grants: [String], runAt: String, extra: String = "") throws -> UserscriptInjection {
            let header =
                "// ==UserScript==\n// @name T\n// @match https://a.test/*\n// @run-at \(runAt)\n"
                + grants.map { "// @grant \($0)\n" }.joined() + extra + "// ==/UserScript=="
            let metadata = try UserscriptMetadata.parse(header).get()
            return try #require(
                UserscriptRuntime.injection(
                    metadata: metadata, matcher: ScriptMatcher(userscript: metadata), id: "id1", channel: Self.channel,
                    code: [""], values: [:], metadataBlock: ""))
        }
        let declares = "let \(Self.channel.hookName) = "
        for runAt in ["document-end", "document-idle"] {
            let late = try injection(["GM_setValue"], runAt: runAt, extra: "// @noframes\n")
            let binding = try #require(UserscriptRuntime.bindingInjection(for: late), "\(runAt)")
            #expect(binding.world == .page && binding.injectionTime == 0 && binding.mainFrameOnly, "\(runAt)")
            #expect(binding.handlerName == nil && binding.source.hasPrefix(declares), "\(runAt)")
            #expect(binding.source.contains(Self.channel.handlerName), "the binding looks the handler up")
            #expect(!late.source.contains(Self.channel.handlerName), "the script itself never names it")
            #expect(!late.source.contains(declares), "declared twice, it would throw")
        }
        for (grants, runAt) in [(["GM_setValue"], "document-start"), (["GM_xmlhttpRequest"], "document-idle")] {
            let own = try injection(grants, runAt: runAt)
            #expect(UserscriptRuntime.bindingInjection(for: own) == nil, "\(grants) \(runAt)")
            #expect(own.source.hasPrefix(declares), "\(grants) \(runAt)")
        }
        let none = try injection(["none"], runAt: "document-idle")
        #expect(UserscriptRuntime.bindingInjection(for: none) == nil && !none.source.contains(Self.channel.hookName))
    }

    @Test("A request names no page: the app takes it from the frame (@connect self)")
    func requestNamesNoPage() throws {
        let (_, posted, _) = try run(["GM_xmlhttpRequest"], code: "GM_xmlhttpRequest({ url: 'https://api.test/x' });")
        #expect(posted.messages.first?["op"] as? String == "xhr")
        #expect(posted.messages.first?["url"] as? String == "https://api.test/x")
        #expect(posted.messages.first?["page"] == nil)
    }

    @Test("The script's code sees its parameters, not the runtime's variables")
    func scope() throws {
        let (context, _, _) = try run(
            ["GM_setValue"], code: "window.leaks = [typeof values, typeof post, typeof C, typeof api].join(',');")
        #expect(context.objectForKeyedSubscript("leaks").toString() == "undefined,undefined,undefined,undefined")
    }
}

@Suite struct UserscriptBridgeTests {
    @Test("Requests keep only safe methods and headers; cookies and hosts cannot be set by the script")
    func requests() throws {
        let message: [String: Any] = [
            "op": "xhr", "id": 3, "method": "get", "url": "https://api.test/a",
            "headers": ["Cookie": "x", "Host": "evil", "X-Ok": "1", "Sec-Fetch-Site": "none"], "timeout": 500_000,
        ]
        guard case .request(let request) = try #require(UserscriptMessage(body: message, page: nil)) else {
            Issue.record("not a request")
            return
        }
        #expect(request.method == "GET")
        #expect(request.headers == ["X-Ok": "1"])
        #expect(request.timeout == 120)
        #expect(UserscriptMessage(body: ["op": "xhr", "id": 1, "url": "file:///etc/passwd"], page: nil) == nil)
        #expect(
            UserscriptMessage(body: ["op": "xhr", "id": 1, "url": "https://a.test/", "method": "TRACE"], page: nil)
                == nil)
    }

    /// A message's body is whatever posted it; only WebKit's record of the frame says where it came
    /// from. Taken from the body, a page holding the handler could name any site as `self`
    /// (docs/bugs/2026-11-15-connect-self-from-message.md).
    @Test("@connect self is the frame the message came from, never the page the message names")
    func connectSelfIsTheFrame() throws {
        let message: [String: Any] = [
            "op": "xhr", "id": 1, "url": "https://bank.example/account", "page": "https://bank.example/",
        ]
        let frame = URL(string: "https://site.test/p")
        guard case .request(let request) = try #require(UserscriptMessage(body: message, page: frame)) else {
            Issue.record("not a request")
            return
        }
        #expect(request.page == frame)
        #expect(
            ConnectPolicy.decide(request.url, connects: ["self"], page: request.page, ownHosts: [], answers: [:])
                == .ask)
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

    @Test("Unlisted hosts: the script's own sites go, a site-for-everything pattern counts for nothing, others ask")
    func connectDecisions() throws {
        let metadata = try UserscriptMetadata.parse(
            "// ==UserScript==\n// @name A\n// @match https://*.youtube.com/*\n// @match *://*/*\n// @include *://www.baidu.com/*\n// @include *://*.google*/search*\n// ==/UserScript=="
        ).get()
        let own = ConnectPolicy.ownHosts(of: metadata)
        #expect(own == ["youtube.com", "www.baidu.com"])
        let page = URL(string: "https://m.youtube.com/watch")
        func decide(_ address: String, _ answers: [String: Bool] = [:]) -> ConnectPolicy.Decision {
            ConnectPolicy.decide(
                URL(string: address)!, connects: ["api.test"], page: page, ownHosts: own, answers: answers)
        }
        #expect(decide("https://api.test/x") == .allowed)
        #expect(decide("https://i.youtube.com/x") == .allowed)
        #expect(decide("https://other.test/x") == .ask)
        #expect(decide("https://other.test/x", ["other.test": false]) == .denied)
        #expect(decide("https://other.test/x", ["other.test": true]) == .allowed)
        #expect(decide("https://sub.other.test/x", ["other.test": true]) == .ask)
    }

    @Test("A request carries the cookies a browser would send it: domain, path, secure, expiry")
    func cookies() throws {
        func cookie(_ name: String, domain: String, path: String = "/", secure: Bool = false, expires: Date? = nil)
            -> HTTPCookie
        {
            var properties: [HTTPCookiePropertyKey: Any] = [
                .name: name, .value: "v", .domain: domain, .path: path,
            ]
            if secure { properties[.secure] = "TRUE" }
            if let expires { properties[.expires] = expires }
            return HTTPCookie(properties: properties)!
        }
        let now = Date(timeIntervalSince1970: 1_000_000)
        let jar = [
            cookie("site", domain: ".a.test"), cookie("host", domain: "a.test"), cookie("sub", domain: "x.a.test"),
            cookie("deep", domain: ".a.test", path: "/app"), cookie("safe", domain: ".a.test", secure: true),
            cookie("old", domain: ".a.test", expires: now.addingTimeInterval(-1)),
        ]
        #expect(CookieMatch.header(jar, for: URL(string: "http://a.test/")!, now: now) == "site=v; host=v")
        #expect(
            CookieMatch.header(jar, for: URL(string: "https://x.a.test/app/1")!, now: now)
                == "site=v; sub=v; deep=v; safe=v")
        #expect(
            CookieMatch.header(jar, for: URL(string: "https://a.test/application")!, now: now)
                == "site=v; host=v; safe=v")
        #expect(CookieMatch.header(jar, for: URL(string: "https://b.test/")!, now: now) == nil)
    }

    @Test("GM_cookie lists only the asking frame's own host: a script in an ad's frame cannot read the page's")
    func cookieListFollowsTheFrame() {
        let page = URL(string: "https://www.example.com/watch")!
        let adFrame = URL(string: "https://ads.example.net/slot")!
        #expect(CookieMatch.mayList(page, from: page))
        #expect(CookieMatch.mayList(URL(string: "https://WWW.example.com/")!, from: page), "hosts match in any case")
        #expect(!CookieMatch.mayList(page, from: adFrame), "the main frame's host was the old, wrong test")
        #expect(CookieMatch.mayList(adFrame, from: adFrame), "the frame's own cookies, as in the main frame")
        #expect(!CookieMatch.mayList(page, from: nil), "a frame with no document address lists nothing")
        #expect(!CookieMatch.mayList(page, from: URL(string: "about:blank")!), "nor one without a host")
    }

    @Test("Response text follows overrideMimeType's charset, then the server's, then UTF-8")
    func charsets() {
        let latin = UserscriptResponse(
            status: 200, statusText: "", headers: "", finalURL: "", mimeType: "text/plain",
            textEncodingName: "iso-8859-1",
            body: Data([0x63, 0x61, 0x66, 0xE9]))
        #expect(latin.text(overrideMimeType: nil) == "café")
        let utf8 = UserscriptResponse(
            status: 200, statusText: "", headers: "", finalURL: "", mimeType: "text/plain", body: Data("ş".utf8))
        #expect(utf8.text(overrideMimeType: nil) == "ş")
        #expect(utf8.text(overrideMimeType: "text/plain; charset=windows-1252") == "ÅŸ")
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

/// A `@require` runs as the script's own code and a `@resource` is handed to it, so neither may
/// come over plain http from anywhere but the script's own host. The rule was checked on the
/// address only, and the install followed a redirect to plain http
/// (docs/bugs/2026-12-17-https-rule-first-address-only.md).
@Suite(.serialized) struct UserscriptDependencyTests {
    private let script = URL(string: "http://scripts.example/a.user.js")!

    @Test("https anywhere, plain http only on the script's own host")
    func rule() {
        #expect(UserscriptDependency.url("https://cdn.example/lib.js", of: script) != nil)
        #expect(UserscriptDependency.url("lib.js", of: script)?.absoluteString == "http://scripts.example/lib.js")
        #expect(UserscriptDependency.url("http://cdn.example/lib.js", of: script) == nil)
        #expect(UserscriptDependency.url("http://cdn.example/lib.js", of: nil) == nil, "code from the phone")
        #expect(UserscriptDependency.url("ftp://scripts.example/lib.js", of: script) == nil)
    }

    @Test("A redirect is held to the same rule as the address")
    func redirects() async throws {
        let configuration = URLSessionConfiguration.browserEphemeral(resourceTimeout: 120)
        configuration.protocolClasses = [StubServer.self]
        let session = URLSession(configuration: configuration)
        let rule: @Sendable (URL) -> Bool = { [script] in UserscriptDependency.allows($0, script: script) }
        // From the script's host to plain http elsewhere: refused, and nothing read there.
        StubServer.serve("/dep-away", .init(chunks: 1, chunkSize: 10, redirectTo: "http://cdn.example/dep-far"))
        StubServer.serve("/dep-far", .init(chunks: 1, chunkSize: 10))
        await #expect(throws: CappedFetch.Failure.refused(URL(string: "http://cdn.example/dep-far"))) {
            _ = try await CappedFetch.data(
                for: URLRequest(url: URL(string: "http://scripts.example/dep-away")!), session: session,
                maxBytes: 1024, onlyTo: rule)
        }
        #expect(StubServer.sent("/dep-far") == 0)
        // From https to plain http, even on the script's own host: refused.
        StubServer.serve("/dep-down", .init(chunks: 1, chunkSize: 10, redirectTo: "http://scripts.example/dep-near"))
        StubServer.serve("/dep-near", .init(chunks: 1, chunkSize: 10))
        await #expect(throws: CappedFetch.Failure.refused(URL(string: "http://scripts.example/dep-near"))) {
            _ = try await CappedFetch.data(
                for: URLRequest(url: URL(string: "https://cdn.example/dep-down")!), session: session, maxBytes: 1024,
                onlyTo: rule)
        }
        // To another https host: followed.
        StubServer.serve(
            "/dep-moved",
            .init(chunks: 1, chunkSize: 10, redirectTo: "https://mirror.example/dep-new", isFollowed: true))
        StubServer.serve("/dep-new", .init(chunks: 1, chunkSize: 10))
        let (data, _) = try await CappedFetch.data(
            for: URLRequest(url: URL(string: "https://cdn.example/dep-moved")!), session: session, maxBytes: 1024,
            onlyTo: rule)
        #expect(data.count == 10)
    }
}
