import BrowserCore
import Foundation
import JavaScriptCore
import Testing

/// Extensions arrive as archives from the network and run in every page the user visits. The archive must be
/// read exactly or refused, nothing in it may land outside its folder, and the manifest decides where its code
/// runs and what it is told it can do.
@Suite struct ExtensionArchiveTests {
    /// A ZIP made by Python's zipfile: manifest.json, content.js (deflated), style.css (stored), an img/
    /// folder and _locales/en/messages.json.
    static let zip = Data(
        base64Encoded:
            "UEsDBBQAAAAIAAAAIQBXIuzvDwEAAMkBAAANAAAAbWFuaWZlc3QuanNvbm1Ru27DMAz8F46BYaPtZhRdO2XqWASCrNCOGj0MkkpSGPn3Um5aFEE3HXHHu6MWiDb5EVnMCYl9TtA/NZBsROjBmO3bq6nAGGjglwEP7aPiPY62BDEhOxsqH5NOXU6CSQw78rMw9O+Lmog7YH3DQWTmvus2LV5snAO2LsduA7sGPlbCTd8q0pnjdcjyWZm8zqgkY0X99tmVuHqJJVFvG4IZSfOqSKjgVdmDdceJckl76BdgpJN3aM6Zjki6Y5iq07WBMw7GOofMfghoCDkXcvhd4C8CHyeNP6ephvmn2l2xGmJGip7r9W51MtkJNbHYgX+OdpEtplJhyuJH76ysAtUfsv7Q3ZLn2rZQ4Bf1+AJQSwMEFAAAAAgAAAAhAHoCSV8ZAAAAaAEAAAoAAABjb250ZW50LmpzS87PK87PSdXLyU/XUM/IVNe0Th4VoYEIAFBLAwQUAAAAAAAAACEAWXGH4gYAAAAGAAAACQAAAHN0eWxlLmNzc2JvZHl7fVBLAwQUAAAAAAAAACEAAAAAAAAAAAAAAAAABAAAAGltZy9QSwMEFAAAAAgAAAAhAEySOCEfAAAAHwAAABkAAABfbG9jYWxlcy9lbi9tZXNzYWdlcy5qc29uq1bKS8xNVbKqVspNLS5OTAcylUJSi0sUXCtKlGprAVBLAQIUAxQAAAAIAAAAIQBXIuzvDwEAAMkBAAANAAAAAAAAAAAAAACAAQAAAABtYW5pZmVzdC5qc29uUEsBAhQDFAAAAAgAAAAhAHoCSV8ZAAAAaAEAAAoAAAAAAAAAAAAAAIABOgEAAGNvbnRlbnQuanNQSwECFAMUAAAAAAAAACEAWXGH4gYAAAAGAAAACQAAAAAAAAAAAAAAgAF7AQAAc3R5bGUuY3NzUEsBAhQDFAAAAAAAAAAhAAAAAAAAAAAAAAAAAAQAAAAAAAAAAAAAAIABqAEAAGltZy9QSwECFAMUAAAACAAAACEATJI4IR8AAAAfAAAAGQAAAAAAAAAAAAAAgAHKAQAAX2xvY2FsZXMvZW4vbWVzc2FnZXMuanNvblBLBQYAAAAABQAFACMBAAAgAgAAAAA="
    )!

    /// One entry named ../evil.js.
    static let evil = Data(
        base64Encoded:
            "UEsDBBQAAAAAAAAAIQCDFtyMAQAAAAEAAAAKAAAALi4vZXZpbC5qc3hQSwECFAMUAAAAAAAAACEAgxbcjAEAAAABAAAACgAAAAAAAAAAAAAAgAEAAAAALi4vZXZpbC5qc1BLBQYAAAAAAQABADgAAAApAAAAAAA="
    )!

    @Test("A ZIP reads every file, deflated and stored, and skips folders")
    func reads() throws {
        let archive = try ExtensionArchive(data: Self.zip)
        #expect(Set(archive.files.keys) == ["manifest.json", "content.js", "style.css", "_locales/en/messages.json"])
        #expect(
            String(decoding: archive.files["content.js"]!, as: UTF8.self)
                == String(repeating: "console.log('hi');", count: 20))
        #expect(archive.files["style.css"] == Data("body{}".utf8))
    }

    @Test("CRX2 and CRX3 headers are skipped to reach the same files")
    func crxHeaders() throws {
        var crx3 = Data("Cr24".utf8)
        crx3.append(contentsOf: [3, 0, 0, 0, 5, 0, 0, 0])
        crx3.append(Data("HEADR".utf8))
        crx3.append(Self.zip)
        #expect(try ExtensionArchive(data: crx3).files.count == 4)
        var crx2 = Data("Cr24".utf8)
        crx2.append(contentsOf: [2, 0, 0, 0, 3, 0, 0, 0, 4, 0, 0, 0])
        crx2.append(Data("KEYSIGN".utf8))
        crx2.append(Self.zip)
        #expect(try ExtensionArchive(data: crx2).files.count == 4)
        var broken = Data("Cr24".utf8)
        broken.append(contentsOf: [3, 0, 0, 0, 0xFF, 0xFF, 0, 0])
        broken.append(Self.zip)
        #expect(throws: ExtensionArchiveError.badCRXHeader) { try ExtensionArchive(data: broken) }
        #expect(throws: ExtensionArchiveError.notAnArchive) { try ExtensionArchive(data: Data("<html>".utf8)) }
    }

    @Test("A path that climbs out of the folder refuses the whole archive")
    func traversal() {
        #expect(throws: ExtensionArchiveError.unsafePath("../evil.js")) { try ExtensionArchive(data: Self.evil) }
        for name in ["/abs.js", "a/../../b", "a\\b", "./x"] {
            #expect(throws: ExtensionArchiveError.self) { _ = try ExtensionArchive.safePath(name) }
        }
        #expect((try? ExtensionArchive.safePath("a//b/c.js")) == "a/b/c.js")
    }

    @Test("A file whose bytes changed fails its CRC-32 instead of installing")
    func checksum() throws {
        var bytes = [UInt8](Self.zip)
        let marker = [UInt8]("body{}".utf8)
        let index = try #require(
            (0..<(bytes.count - marker.count)).first { Array(bytes[$0..<($0 + marker.count)]) == marker })
        bytes[index] = UInt8(ascii: "B")
        #expect(throws: ExtensionArchiveError.checksum("style.css")) { try ExtensionArchive(data: Data(bytes)) }
        #expect(CRC32.checksum(Data("123456789".utf8)) == 0xCBF4_3926)
    }
}

@Suite struct ExtensionManifestTests {
    @Test("The manifest reads with its messages: content scripts, background, resources and permissions")
    func manifest() throws {
        let archive = try ExtensionArchive(data: ExtensionArchiveTests.zip)
        let messages = ExtensionMessages(files: archive.files, preferred: ["tr-TR"], defaultLocale: "en")
        let manifest = try ExtensionManifest.parse(archive.files["manifest.json"]!, messages: messages).get()
        #expect(manifest.name == "Test Ext")
        #expect(manifest.manifestVersion == 3)
        #expect(manifest.background == .serviceWorker("bg.js", module: false))
        let script = try #require(manifest.contentScripts.first)
        #expect(script.js == ["content.js"])
        #expect(script.css == ["style.css"])
        #expect(script.runAt == .documentStart)
        #expect(script.allFrames)
        #expect(script.matcher.matches(URL(string: "https://www.example.com/a")!))
        #expect(!script.matcher.matches(URL(string: "https://example.org/")!))
        #expect(manifest.hostPermissions == ["<all_urls>"])
        #expect(manifest.isWebAccessible("img/a.png", from: URL(string: "https://example.com/p")))
        #expect(!manifest.isWebAccessible("img/a.png", from: URL(string: "https://other.test/")))
        #expect(!manifest.isWebAccessible("content.js", from: URL(string: "https://example.com/p")))
        let support = Dictionary(uniqueKeysWithValues: manifest.permissionSupport.map { ($0.permission, $0.support) })
        // Menus show in This Site and notifications as a toast (docs/extension-compat.md).
        #expect(support == ["storage": .works, "tabs": .works, "contextMenus": .works, "notifications": .works])
    }

    @Test("MV2: background scripts, string resources for every page, host patterns among the permissions")
    func manifestV2() throws {
        let json = #"""
            {"manifest_version": 2, "name": "Two", "version": "1", "background": {"scripts": ["a.js", "/b.js"]},
             "web_accessible_resources": ["fonts/*"], "permissions": ["storage", "<all_urls>", "*://*.x.test/*"],
             "content_scripts": [{"matches": ["<all_urls>"], "exclude_matches": ["*://skip.test/*"], "js": ["c.js"]}],
             "browser_specific_settings": {"gecko": {"id": "a@b"}}}
            """#
        let manifest = try ExtensionManifest.parse(Data(json.utf8)).get()
        #expect(manifest.background == .scripts(["a.js", "b.js"]))
        #expect(manifest.permissions == ["storage"])
        #expect(manifest.hostPermissions == ["<all_urls>", "*://*.x.test/*"])
        #expect(manifest.isWebAccessible("fonts/a/b.woff", from: nil))
        #expect(manifest.isFirefoxBuild)
        let script = try #require(manifest.contentScripts.first)
        #expect(script.runAt == .documentIdle)
        #expect(!script.matcher.matches(URL(string: "https://skip.test/a")!))
        #expect(script.matcher.matches(URL(string: "https://keep.test/a")!))
        #expect(
            ExtensionManifest.parse(Data(#"{"manifest_version": 4, "name": "x", "version": "1"}"#.utf8))
                == .failure(.unsupportedVersion(4)))
    }

    @Test("Messages fill named and numbered placeholders, and the user's locale wins over the default")
    func messages() {
        let files: [String: Data] = [
            "_locales/en/messages.json": Data(
                #"{"hello": {"message": "Hello $WHO$, $1 items", "placeholders": {"who": {"content": "$2"}}}, "only_en": {"message": "en"}}"#
                    .utf8),
            "_locales/tr/messages.json": Data(#"{"hello": {"message": "Merhaba $1"}}"#.utf8),
        ]
        let english = ExtensionMessages(files: files, preferred: ["en-US"], defaultLocale: "en")
        #expect(english.message("HELLO", substitutions: ["3", "Ann"]) == "Hello Ann, 3 items")
        let turkish = ExtensionMessages(files: files, preferred: ["tr-TR"], defaultLocale: "en")
        #expect(turkish.message("hello", substitutions: ["Ayşe"]) == "Merhaba Ayşe")
        #expect(turkish.message("only_en", substitutions: []) == "en")
        #expect(turkish.resolve("__MSG_only_en__") == "en")
        #expect(turkish.message("none", substitutions: []) == nil)
    }

    @Test("getManifest's copy has its messages filled in, as Chrome and Firefox localize the manifest")
    func localizedManifest() throws {
        let messages = ExtensionMessages(messages: ["extname": .init(message: "Monkey", placeholders: [:])])
        let json =
            #"{"name": "__MSG_extName__", "action": {"default_title": "__MSG_extName__"}, "version": "1", "x": [1]}"#
        let text = ExtensionManifest.localizedJSON(Data(json.utf8), messages: messages)
        let object = try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        #expect(object["name"] as? String == "Monkey")
        #expect((object["action"] as? [String: Any])?["default_title"] as? String == "Monkey")
        #expect(object["x"] as? [Int] == [1])
    }

    @Test("The code scan names the namespaces that would throw")
    func scan() {
        let code =
            "chrome.storage.local.get(); chrome.webRequest.onBeforeRequest.addListener(); browser.cookies.getAll(); chrome.browserAction.setIcon(); chrome.scripting.executeScript(); chrome.downloads.download(); chrome.dom"
        #expect(ExtensionManifest.missingNamespaces(in: code) == ["cookies", "downloads"])
    }

    @Test("Ids look like Chrome's and stay the same for the same address")
    func ids() {
        let id = ExtensionID.make(from: "https://x.test/a.crx")
        #expect(ExtensionID.isValid(id))
        #expect(id == ExtensionID.make(from: "https://x.test/a.crx"))
        #expect(id != ExtensionID.make(from: "https://x.test/b.crx"))
        #expect(ExtensionAddress.opensInstallSheet(URL(string: "https://x.test/a.CRX")!))
        #expect(!ExtensionAddress.opensInstallSheet(URL(string: "https://x.test/a.zip")!))
    }
}

/// The chrome.* layer, run in JavaScriptCore with a stand-in for the app's handler.
@Suite struct ExtensionRuntimeTests {
    private final class Posted: @unchecked Sendable {
        var messages: [[String: Any]] = []
    }

    private func shim(background: Bool, acceptLanguages: [String] = []) throws -> (JSContext, Posted) {
        let context = try #require(JSContext())
        let posted = Posted()
        let post: @convention(block) ([String: Any]) -> Void = { posted.messages.append($0) }
        context.setObject(post, forKeyedSubscript: "__post" as NSString)
        context.evaluateScript(
            """
            var window = this; var location = { href: 'https://www.example.com/page' };
            var timers = []; var setTimeout = function (f) { timers.push(f); return timers.length; }; var clearTimeout = function () {};
            var console = { error: function () {}, log: function () {} };
            window.webkit = { messageHandlers: { h: { postMessage: function (m) { __post(m); } } } };
            window.fetch = function () {}; window.addEventListener = function () {};
            """)
        let messages = ExtensionMessages(messages: [
            "greet": ExtensionMessages.Message(message: "Hi $1", placeholders: [:])
        ])
        context.evaluateScript(
            ExtensionRuntime.shim(
                .init(
                    id: "abcdefghijklmnopabcdefghijklmnop", manifestJSON: #"{"name":"T","version":"1"}"#,
                    messages: messages,
                    uiLanguage: "tr-TR", handlerName: "h", replyName: "r", isBackground: background,
                    isFirefoxBuild: false,
                    isPrivateTab: false, acceptLanguages: acceptLanguages)))
        return (context, posted)
    }

    /// Website Language and App Language are separate settings (docs/research/2026-11-16-language-settings.md):
    /// an extension that asks which languages the user reads must hear what sites are told, not
    /// the menus' language.
    @Test("getAcceptLanguages answers the websites' language; getUILanguage the menus'")
    func acceptLanguages() throws {
        let (context, _) = try shim(background: false, acceptLanguages: ["en-GB", "en"])
        context.evaluateScript("chrome.i18n.getAcceptLanguages(function (list) { window.langs = list.join(','); });")
        #expect(context.objectForKeyedSubscript("langs").toString() == "en-GB,en")
        #expect(context.evaluateScript("chrome.i18n.getUILanguage()").toString() == "tr-TR")
        // A context made without the list keeps the old answer, the UI language.
        let (old, _) = try shim(background: false)
        old.evaluateScript("chrome.i18n.getAcceptLanguages(function (list) { window.langs = list.join(','); });")
        #expect(old.objectForKeyedSubscript("langs").toString() == "tr-TR")
    }

    @Test("Synchronous parts answer without the app: getURL, getManifest, getMessage, the UI language")
    func synchronous() throws {
        let (context, posted) = try shim(background: false)
        #expect(
            context.evaluateScript("chrome.runtime.getURL('/a/b.png')").toString()
                == "wbext://abcdefghijklmnopabcdefghijklmnop/a/b.png")
        #expect(context.evaluateScript("chrome.runtime.getManifest().name").toString() == "T")
        #expect(context.evaluateScript("chrome.i18n.getMessage('greet', ['you'])").toString() == "Hi you")
        #expect(
            context.evaluateScript("chrome.i18n.getMessage('@@extension_id')").toString()
                == "abcdefghijklmnopabcdefghijklmnop")
        #expect(context.evaluateScript("chrome.i18n.getUILanguage()").toString() == "tr-TR")
        #expect(posted.messages.first?["op"] as? String == "hello")
        #expect(context.evaluateScript("typeof browser").toString() == "undefined")
        #expect(context.evaluateScript("typeof chrome.tabs.query").toString() == "function")
    }

    @Test("storage.get with defaults fills what is missing, and a callback sees runtime.lastError on failure")
    func storage() throws {
        let (context, posted) = try shim(background: false)
        context.evaluateScript(
            "chrome.storage.local.get({a: 1, b: 2}, function (v) { window.got = JSON.stringify(v); });"
                + "chrome.storage.sync.set({x: 1}, function () { window.err = chrome.runtime.lastError && chrome.runtime.lastError.message; });"
        )
        let get = try #require(posted.messages.first { $0["action"] as? String == "getAll" })
        #expect(get["area"] as? String == "local")
        let set = try #require(posted.messages.first { $0["action"] as? String == "set" })
        #expect((set["items"] as? [String: String]) == ["x": "1"])
        context.evaluateScript(
            ExtensionRuntime.deliver("r", kind: "reply", id: get["id"] as! Int, payload: ["values": ["b": "5"]]))
        #expect(context.objectForKeyedSubscript("got").toString() == #"{"a":1,"b":5}"#)
        context.evaluateScript(
            ExtensionRuntime.deliver(
                "r", kind: "reply", id: set["id"] as! Int, payload: ["error": "QUOTA_BYTES quota exceeded"]))
        #expect(context.objectForKeyedSubscript("err").toString() == "QUOTA_BYTES quota exceeded")
        #expect(context.evaluateScript("chrome.runtime.lastError === undefined").toBool())
    }

    @Test("A message reaches onMessage listeners; the answer goes back once, also when a listener answers later")
    func messaging() throws {
        let (context, posted) = try shim(background: true)
        context.evaluateScript(
            """
            chrome.runtime.onMessage.addListener(function (m, sender, respond) {
              window.sender = sender.tab.id;
              if (m.later) { setTimeout(function () { respond({n: m.n + 1}); respond('twice'); }); return true; }
              respond(m.n * 2);
            });
            """)
        context.evaluateScript(
            ExtensionRuntime.deliver(
                "r", kind: "message", id: 7, payload: ["text": #"{"n": 4}"#, "sender": ["tab": ["id": 3]]]))
        context.evaluateScript(
            ExtensionRuntime.deliver(
                "r", kind: "message", id: 8,
                payload: ["text": #"{"n": 1, "later": true}"#, "sender": ["tab": ["id": 3]]]))
        context.evaluateScript("timers.forEach(function (f) { f(); });")
        let answers = posted.messages.filter { $0["op"] as? String == "respond" }.map {
            "\($0["reply"]!)=\($0["text"] ?? "none")"
        }
        #expect(answers == ["7=8", #"8={"n":2}"#])
        #expect(context.objectForKeyedSubscript("sender").toInt32() == 3)
    }

    @Test("Missing APIs throw an error naming them; toolbar and menu calls do nothing; feature detection still works")
    func unsupported() throws {
        let (context, _) = try shim(background: true)
        #expect(
            context.evaluateScript(
                "try { chrome.cookies.getAll({}); 'no' } catch (e) { e.message }"
            ).toString() == "cookies.getAll is not supported by this browser")
        // webRequest listeners are accepted and never called, so the rest of a background runs.
        #expect(
            context.evaluateScript("chrome.webRequest.onBeforeRequest.addListener(function(){}, {urls: []}); 'ran on'")
                .toString() == "ran on")
        #expect(
            context.evaluateScript("try { chrome.tabs.executeScript(1, {}); 'returned' } catch (e) { 'threw' }")
                .toString() == "returned")
        #expect(
            context.evaluateScript(
                "chrome.browserAction.setBadgeText({text: '1'}); chrome.commands.onCommand.addListener(function(){}); 'ok'"
            ).toString() == "ok")
        #expect(context.evaluateScript("typeof chrome.dom").toString() == "undefined")
        let (content, _) = try shim(background: false)
        #expect(
            content.evaluateScript("try { chrome.tabs.query({}); 'no' } catch (e) { e.message }").toString()
                == "tabs.query is not supported by this browser")
    }

    @Test(
        "A content file's guard stops a frame the entry does not cover before its first statement, and keeps use strict first"
    )
    func contentGuard() throws {
        let matcher = ScriptMatcher(
            matches: ["https://*.example.com/*"], excludeMatches: [], includeGlobs: [], excludeGlobs: [])
        let source = ExtensionRuntime.contentFile("'use strict';\nvar ran = true;", matcher: matcher, allFrames: false)
        #expect(source.hasPrefix("'use strict';\nif ("))
        let context = try #require(JSContext())
        context.evaluateScript(
            "var window = this; window.top = window; var location = { href: 'https://other.test/' };")
        context.evaluateScript(source)
        #expect(context.objectForKeyedSubscript("ran").isUndefined)
        context.evaluateScript("location.href = 'https://a.example.com/';")
        context.evaluateScript(source)
        #expect(context.objectForKeyedSubscript("ran").toBool())
    }

    @Test("The storage message reads its area, and an unknown area is refused")
    func storageMessage() {
        let body: [String: Any] = [
            "op": "storage", "id": 2, "frame": "f", "frameUrl": "https://a.test/", "area": "sync", "action": "set",
            "items": ["k": "1"],
        ]
        let message = ExtensionMessage(body: body)
        #expect(message?.kind == .storage(area: "sync", action: "set", items: ["k": "1"], keys: []))
        #expect(message?.url?.host() == "a.test")
        #expect(ExtensionMessage(body: ["op": "storage", "frame": "f", "area": "evil", "action": "get"]) == nil)
    }
}
