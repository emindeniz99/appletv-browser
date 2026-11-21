import BrowserCore
import Foundation
import JavaScriptCore
import Testing

/// `chrome.scripting` and MV2's `tabs.executeScript`: both forms must read as the same injection,
/// or an MV2 extension injects nothing (Dark Reader's tabs open before its install stayed light).
@Suite struct ExtensionInjectionTests {
    private func parse(_ action: String, _ json: String) -> Result<
        ExtensionScripting.Injection, ExtensionScripting.Failure
    > {
        ExtensionScripting.Injection.parse(action: action, json: json)
    }

    @Test("MV3 func with args, files, frames and the page's world read as Chrome names them")
    func mv3() throws {
        let call = try parse(
            "executeScript",
            #"{"tabId": 4, "frameIds": [0, 2], "func": "function (a) { return a; }", "args": [1, "x"], "world": "MAIN"}"#
        ).get()
        #expect(call.tabId == 4)
        #expect(call.frameIds == [0, 2])
        #expect(call.mainWorld)
        #expect(call.source == .function(source: "function (a) { return a; }", arguments: #"[1,"x"]"#))
        let files = try parse("executeScript", #"{"files": ["/a.js", "./b.js"], "allFrames": true}"#).get()
        #expect(files.source == .files(["a.js", "b.js"]))
        #expect(files.allFrames && !files.mainWorld && files.tabId == nil)
    }

    @Test("MV2 code and CSS code read as script and style; one source exactly, as Chrome insists")
    func mv2() throws {
        #expect(try parse("executeScript", #"{"code": "document.title"}"#).get().source == .code("document.title"))
        #expect(try parse("insertCSS", #"{"code": "a{}"}"#).get().source == .css("a{}"))
        #expect(try parse("removeCSS", #"{"files": ["s.css"]}"#).get().source == .cssFiles(["s.css"]))
        #expect(
            (try? parse("executeScript", #"{"files": ["a.js"], "func": "function () {}"}"#).get()) == nil,
            "files and func together")
        guard case .failure(let failure) = parse("insertCSS", "{}") else {
            Issue.record("insertCSS without css or files was accepted")
            return
        }
        #expect(failure.message == "Exactly one of 'css' and 'files' must be specified.")
    }

    private func run(_ script: String, hook: Bool = false) throws -> (JSContext, String) {
        let context = try #require(JSContext())
        context.evaluateScript("var window = this; window.calls = [];")
        if hook {
            context.evaluateScript(
                "window.r = function (kind, id, value) { window.calls.push(kind + ':' + id); window.p = value; };")
        }
        return (context, context.evaluateScript(script).toString())
    }

    @Test("A function's value, a thrown error and a promise each answer as the app reads them")
    func functionCall() throws {
        let (_, value) = try run(
            ExtensionScripting.functionCall("(a, b) => a + b", arguments: "[2, 3]", reply: "r", call: 1))
        #expect(value == #"{"v":5}"#)
        let (_, thrown) = try run(
            ExtensionScripting.functionCall(
                "function () { throw new Error('no'); }", arguments: "[]", reply: "r", call: 2))
        #expect(thrown == #"{"e":"no"}"#)
        // A promise goes to the shim's hook under its call number; the app waits for that answer.
        let (context, pending) = try run(
            ExtensionScripting.functionCall("async function () { return 1; }", arguments: "[]", reply: "r", call: 3),
            hook: true)
        #expect(pending == #"{"p":1}"#)
        #expect(context.evaluateScript("window.calls.join()").toString() == "awaitResult:3")
        // In the page's world there is no hook: the promise answers null rather than never.
        let (_, pageWorld) = try run(
            ExtensionScripting.functionCall(
                "function () { return Promise.resolve(1); }", arguments: "[]", reply: "r", call: 4))
        #expect(pageWorld == #"{"v":null}"#)
        let (_, notAFunction) = try run(ExtensionScripting.functionCall("42", arguments: "[]", reply: "r", call: 5))
        #expect(notAFunction == #"{"e":"func is not a function"}"#)
    }

    @Test("A completion value becomes JSON, and what JSON cannot carry becomes null")
    func results() {
        #expect(ExtensionScripting.resultJSON("t") == #""t""#)
        #expect(ExtensionScripting.resultJSON(3) == "3")
        #expect(ExtensionScripting.resultJSON(["a": [1]]) == #"{"a":[1]}"#)
        #expect(ExtensionScripting.resultJSON(nil) == "null")
        #expect(ExtensionScripting.resultJSON(Date()) == "null")
    }
}

/// Registered content scripts are how uBlock Origin Lite filters pages: a script registered twice,
/// or one naming a file it lacks, must fail without changing the list, as in Chrome.
@Suite struct RegisteredContentScriptTests {
    let files: Set<String> = ["a.js", "b.css", "c.js"]

    @Test("Registering checks ids, matches and files, and a failure changes nothing")
    func register() throws {
        let list = try RegisteredContentScripts.register(
            [], [["id": "one", "matches": ["https://*.example.com/*"], "js": ["/a.js"], "runAt": "document_start"]],
            files: files
        ).get()
        #expect(list.map(\.id) == ["one"])
        #expect(list[0].js == ["a.js"])
        let failures: [([String: Any], String)] = [
            (["id": "one", "matches": ["*://*/*"], "js": ["a.js"]], "Duplicate script ID 'one'"),
            (["id": "_x", "matches": ["*://*/*"], "js": ["a.js"]], "Script's ID '_x' must not start with '_'"),
            (["id": "two", "js": ["a.js"]], "Script with ID 'two' must specify 'matches'"),
            (
                ["id": "two", "matches": ["*://*/*"]],
                "Script with ID 'two' must specify at least one 'css' or 'js' file."
            ),
            (["id": "two", "matches": ["*://*/*"], "js": ["gone.js"]], "Could not load file: 'gone.js'."),
        ]
        for (object, message) in failures {
            guard case .failure(let failure) = RegisteredContentScripts.register(list, [object], files: files) else {
                Issue.record("accepted \(object)")
                continue
            }
            #expect(failure.message == message)
        }
        // Two in one call where the second fails: neither is added.
        let mixed = RegisteredContentScripts.register(
            list,
            [
                ["id": "ok", "matches": ["*://*/*"], "js": ["c.js"]],
                ["id": "ok", "matches": ["*://*/*"], "js": ["c.js"]],
            ],
            files: files)
        #expect((try? mixed.get()) == nil)
    }

    @Test("Updating changes only the named fields; unregistering a missing id fails; nil ids mean all")
    func updateAndUnregister() throws {
        let start = [
            RegisteredContentScript(id: "one", matches: ["*://a.test/*"], js: ["a.js"]),
            RegisteredContentScript(id: "two", matches: ["*://b.test/*"], css: ["b.css"]),
        ]
        let updated = try RegisteredContentScripts.update(start, [["id": "one", "allFrames": true]], files: files).get()
        #expect(updated[0].allFrames && updated[0].matches == ["*://a.test/*"] && updated[0].js == ["a.js"])
        #expect(
            (try? RegisteredContentScripts.update(start, [["id": "three", "js": ["a.js"]]], files: files).get()) == nil)
        #expect(try RegisteredContentScripts.unregister(start, ids: ["two"]).get().map(\.id) == ["one"])
        #expect((try? RegisteredContentScripts.unregister(start, ids: ["nope"]).get()) == nil)
        #expect(try RegisteredContentScripts.unregister(start, ids: nil).get().isEmpty)
        #expect(RegisteredContentScripts.filter(start, ids: ["two"]).map(\.id) == ["two"])
    }

    @Test("A registered script becomes a content script entry with its timing and world")
    func entry() {
        let script = RegisteredContentScript(
            id: "s", matches: ["https://*.example.com/*"], excludeMatches: ["https://skip.example.com/*"], js: ["a.js"],
            runAt: "document_start", world: "MAIN")
        let entry = script.contentScript
        #expect(entry.runAt == .documentStart)
        #expect(entry.mainWorld)
        #expect(entry.matcher.matches(URL(string: "https://www.example.com/")!))
        #expect(!entry.matcher.matches(URL(string: "https://skip.example.com/")!))
        #expect(script.object["world"] as? String == "MAIN")
        #expect(script.object["persistAcrossSessions"] as? Bool == true)
    }
}

/// Menu items are how extensions offer commands without a toolbar; the TV shows them in This Site.
/// An item for links only would do nothing there, and an extension that makes its items at every
/// start would fail if they stayed from the last launch.
@Suite struct ExtensionMenuTests {
    @Test("A duplicate id fails within a launch; an item kept from the last launch is replaced")
    func duplicates() {
        var menus = ExtensionMenus()
        #expect((try? menus.create(["id": "a", "title": "A"], generated: "1").get()) == "a")
        guard case .failure(let failure) = menus.create(["id": "a", "title": "A"], generated: "2") else {
            Issue.record("a duplicate id was accepted")
            return
        }
        #expect(failure.message == "Cannot create item with duplicate id a")
        // Read back as the next launch does: the ids made then are not kept.
        let data = try? JSONEncoder().encode(menus)
        var next = (data.flatMap { try? JSONDecoder().decode(ExtensionMenus.self, from: $0) }) ?? ExtensionMenus()
        #expect(next.items.count == 1)
        #expect((try? next.create(["id": "a", "title": "A again"], generated: "1").get()) == "a")
        #expect(next.items.map(\.title) == ["A again"])
        #expect((try? next.create(["id": "b"], generated: "1").get()) == nil, "a normal item needs a title")
    }

    @Test("This Site shows page items with their parents' titles, never link-only items, separators or parents")
    func entries() throws {
        var menus = ExtensionMenus()
        for properties: [String: Any] in [
            ["id": "top", "title": "Tools", "contexts": ["all"]],
            ["id": "child", "parentId": "top", "title": "Dark %s"],
            ["id": "sep", "type": "separator"],
            ["id": "link", "title": "Open Link", "contexts": ["link"]],
            ["id": "hidden", "title": "Hidden", "visible": false],
            ["id": "yt", "title": "Only on YouTube", "documentUrlPatterns": ["https://*.youtube.com/*"]],
            ["id": 7, "title": "Numbered", "contexts": ["action"], "enabled": false],
        ] {
            _ = menus.create(properties, generated: "g")
        }
        let page = URL(string: "https://example.com/")
        #expect(menus.entries(for: page).map(\.title) == ["Tools › Dark ", "Numbered"])
        #expect(menus.entries(for: page).last?.enabled == false)
        #expect(menus.entries(for: URL(string: "https://m.youtube.com/watch")).map(\.id).contains("yt"))
        #expect(menus.remove("top") == nil)
        #expect(!menus.items.contains { $0.id == "child" }, "removing a parent removes its children")
        #expect(menus.update("nope", ["title": "x"])?.message == "Cannot find menu item with id nope")
    }

    @Test("A press turns a checkbox over and chooses one radio item of its group, with Chrome's click info")
    func clicks() throws {
        var menus = ExtensionMenus()
        _ = menus.create(["id": "box", "type": "checkbox", "title": "Box"], generated: "")
        _ = menus.create(["id": "r1", "type": "radio", "title": "One", "checked": true], generated: "")
        _ = menus.create(["id": "r2", "type": "radio", "title": "Two"], generated: "")
        _ = menus.create(["id": 5, "title": "Five"], generated: "")
        let page = URL(string: "https://example.com/a")
        let clicked = menus.click("box", page: page)
        let box = try #require(clicked)
        #expect(box["checked"] as? Bool == true && box["wasChecked"] as? Bool == false)
        #expect(box["pageUrl"] as? String == "https://example.com/a")
        _ = menus.click("r2", page: page)
        #expect(menus.items.filter { $0.type == "radio" }.map(\.checked) == [false, true])
        // An id the extension gave as a number comes back as one.
        #expect(menus.click("5", page: page)?["menuItemId"] as? Int == 5)
        _ = menus.update("5", ["enabled": false])
        #expect(menus.click("5", page: page) == nil)
    }
}

/// An extension holds what its manifest requires, and an optional permission only once the person
/// allowed it in Settings: before 2026-11-15 every optional one counted as granted, unseen
/// (docs/bugs/2026-11-15-extension-optional-permissions-granted.md). Anything the manifest never
/// declared is refused as Chrome refuses it.
@Suite struct ExtensionPermissionTests {
    static let json = #"""
        {"manifest_version": 3, "name": "P", "version": "1", "permissions": ["storage"],
         "optional_permissions": ["notifications"], "host_permissions": ["https://*.example.com/*"],
         "optional_host_permissions": ["https://other.test/*"]}
        """#

    @Test("Optional permissions are withheld until granted; required ones are held; undeclared ones fail")
    func requests() throws {
        let manifest = try ExtensionManifest.parse(Data(Self.json.utf8)).get()
        let ask = { (object: [String: Any], granted: Set<String>) in
            ExtensionPermissions.request(.init(object), in: manifest, granted: granted)
        }
        #expect(try ask(["origins": ["https://www.example.com/*"]], []).get(), "a required origin is held")
        #expect(try ask(["permissions": ["notifications"]], []).get() == false, "an optional one nobody granted")
        #expect(try ask(["origins": ["https://other.test/*"]], []).get() == false)
        #expect(try ask(["permissions": ["notifications"]], ["notifications"]).get())
        #expect(try ask(["origins": ["https://other.test/a/*"]], ["https://other.test/*"]).get())
        #expect((try? ask(["permissions": ["history"]], []).get()) == nil)
        #expect((try? ask(["origins": ["https://evil.test/*"]], []).get()) == nil)
        #expect(!ExtensionPermissions.declares(.init(["origins": ["<all_urls>"]]), in: manifest))
        #expect(!ExtensionPermissions.grants(.init(["origins": ["https://other.test/*"]]), in: manifest, granted: []))
    }

    @Test("getAll lists what is held; remove takes back a grant and refuses a required permission")
    func allAndRemove() throws {
        let manifest = try ExtensionManifest.parse(Data(Self.json.utf8)).get()
        let none = ExtensionPermissions.all(in: manifest, granted: [])
        #expect(none["permissions"] as? [String] == ["storage"])
        #expect(none["origins"] as? [String] == ["https://*.example.com/*"])
        let some = ExtensionPermissions.all(in: manifest, granted: ["notifications", "https://other.test/*"])
        #expect(some["permissions"] as? [String] == ["storage", "notifications"])
        #expect(some["origins"] as? [String] == ["https://*.example.com/*", "https://other.test/*"])
        let granted: Set<String> = ["notifications", "https://other.test/*"]
        let left = try ExtensionPermissions.remove(
            .init(["permissions": ["notifications"]]), in: manifest, granted: granted
        )
        .get()
        #expect(left == ["https://other.test/*"])
        #expect(
            (try? ExtensionPermissions.remove(.init(["permissions": ["storage"]]), in: manifest, granted: granted).get())
                == nil, "a required permission cannot be removed")
        #expect(ExtensionPermissions.optional(in: manifest) == ["notifications", "https://other.test/*"])
    }

    @Test("Host access and the activeTab-free checks use the required hosts and the granted optional ones")
    func hosts() throws {
        let manifest = try ExtensionManifest.parse(Data(Self.json.utf8)).get()
        let other = URL(string: "https://other.test/page")!
        #expect(ExtensionPermissions.reaches(URL(string: "https://www.example.com/")!, in: manifest, granted: []))
        #expect(!ExtensionPermissions.reaches(other, in: manifest, granted: []), "an optional host nobody granted")
        #expect(ExtensionPermissions.reaches(other, in: manifest, granted: ["https://other.test/*"]))
        #expect(ExtensionPermissions.has("storage", in: manifest, granted: []))
        #expect(!ExtensionPermissions.has("notifications", in: manifest, granted: []))
        #expect(ExtensionPermissions.has("notifications", in: manifest, granted: ["notifications"]))
    }

    @Test("MV2 host patterns among optional permissions count as origins; a toolbar button without a popup is noted")
    func mv2() throws {
        let json = #"""
            {"manifest_version": 2, "name": "P", "version": "1", "optional_permissions": ["tabs", "*://*/*"],
             "browser_action": {"default_title": "P"}}
            """#
        let manifest = try ExtensionManifest.parse(Data(json.utf8)).get()
        #expect(manifest.optionalPermissions == ["tabs"])
        #expect(manifest.optionalHostPermissions == ["*://*/*"])
        #expect(manifest.hasActionWithoutPopup)
        #expect(ExtensionPermissions.declares(.init(["origins": ["https://x.test/*"]]), in: manifest))
    }
}

/// The Chrome Web Store's download address redirects to a temporary one; installing must keep the
/// store's address, or the same extension installs twice and its record fills the add-ons' share.
@Suite struct ExtensionStoreAddressTests {
    @Test("The Web Store's download address opens the install sheet; its other pages do not")
    func store() throws {
        let download = try #require(
            URL(
                string:
                    "https://clients2.google.com/service/update2/crx?response=redirect&prodversion=131.0&acceptformat=crx2,crx3&x=id%3Dabc%26uc"
            ))
        #expect(ExtensionAddress.opensInstallSheet(download))
        #expect(!ExtensionAddress.opensInstallSheet(URL(string: "https://clients2.google.com/service/update2/crx")!))
        #expect(!ExtensionAddress.opensInstallSheet(URL(string: "https://chromewebstore.google.com/detail/x/abc")!))
        #expect(
            !ExtensionAddress.opensInstallSheet(
                URL(string: "http://clients2.google.com/service/update2/crx?response=redirect")!))
    }
}

/// The new namespaces in the chrome.* layer, run in JavaScriptCore with a stand-in for the app.
@Suite struct ExtensionScriptingShimTests {
    private final class Posted: @unchecked Sendable {
        var messages: [[String: Any]] = []
    }

    private func shim(background: Bool, firefox: Bool = false) throws -> (JSContext, Posted) {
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
        context.evaluateScript(
            ExtensionRuntime.shim(
                .init(
                    id: "abcdefghijklmnopabcdefghijklmnop", manifestJSON: #"{"name":"T","version":"1"}"#,
                    messages: ExtensionMessages(), uiLanguage: "en", handlerName: "h", replyName: "r",
                    isBackground: background, isFirefoxBuild: firefox, isPrivateTab: false)))
        return (context, posted)
    }

    private func api(_ posted: Posted) -> [(ns: String, action: String, args: Any?)] {
        posted.messages.filter { $0["op"] as? String == "api" }.map {
            (
                $0["ns"] as! String, $0["action"] as! String,
                try? JSONSerialization.jsonObject(
                    with: Data(($0["args"] as! String).utf8), options: [.fragmentsAllowed])
            )
        }
    }

    @Test("executeScript sends the function's text and arguments; a method's shorthand becomes a function")
    func executeScript() throws {
        let (context, posted) = try shim(background: true)
        context.evaluateScript(
            """
            chrome.scripting.executeScript({ target: { tabId: 3, allFrames: true }, func: function (a) { return a; }, args: [9] });
            chrome.scripting.executeScript({ target: { tabId: 3 }, func: ({ run(x) { return x; } }).run, args: [1] });
            """)
        let calls = api(posted)
        let first = try #require(calls.first?.args as? [String: Any])
        #expect(calls.first?.ns == "scripting" && calls.first?.action == "executeScript")
        #expect(first["tabId"] as? Int == 3 && first["allFrames"] as? Bool == true)
        #expect(first["args"] as? [Int] == [9])
        let method = try #require(calls.last?.args as? [String: Any])
        #expect((method["func"] as? String)?.hasPrefix("function run(x)") == true)
        // The answer comes back as the app gives it.
        let id = try #require(posted.messages.first { $0["op"] as? String == "api" }?["id"] as? Int)
        context.evaluateScript(
            "chrome.scripting.executeScript({ target: { tabId: 3 }, files: ['a.js'] }).then(function (r) { window.got = r[0].result; });"
        )
        let filesCall = try #require(posted.messages.last { $0["op"] as? String == "api" }?["id"] as? Int)
        context.evaluateScript(
            ExtensionRuntime.deliver(
                "r", kind: "reply", id: filesCall, payload: ["text": #"[{"frameId":0,"result":"ok"}]"#]))
        #expect(context.objectForKeyedSubscript("got").toString() == "ok")
        #expect(id > 0)
    }

    @Test("MV2 tabs.executeScript takes an optional tab and answers one result per frame")
    func mv2() throws {
        let (context, posted) = try shim(background: true)
        context.evaluateScript(
            """
            chrome.tabs.executeScript({ code: 'document.title', allFrames: true }, function (r) { window.got = r.join('|'); });
            chrome.tabs.insertCSS(5, { file: 's.css', frameId: 2 });
            """)
        let calls = api(posted)
        let first = try #require(calls.first?.args as? [String: Any])
        #expect(first["code"] as? String == "document.title" && first["tabId"] == nil)
        let css = try #require(calls.last?.args as? [String: Any])
        #expect(
            calls.last?.action == "insertCSS" && css["tabId"] as? Int == 5 && css["files"] as? [String] == ["s.css"])
        #expect(css["frameIds"] as? [Int] == [2])
        let id = try #require(posted.messages.first { $0["op"] as? String == "api" }?["id"] as? Int)
        context.evaluateScript(
            ExtensionRuntime.deliver(
                "r", kind: "reply", id: id,
                payload: ["text": #"[{"frameId":0,"result":"A"},{"frameId":1,"result":"B"}]"#]))
        #expect(context.objectForKeyedSubscript("got").toString() == "A|B")
    }

    /// uBlock Origin Lite and wBlock insert their cosmetic CSS with `origin: 'USER'` so a page's own
    /// `!important` cannot show what it hides: the shim must hand the origin to the app, or every
    /// sheet would go in at the author level.
    @Test("insertCSS hands MV3's origin and MV2's cssOrigin to the app")
    func cssOrigin() throws {
        let (context, posted) = try shim(background: true)
        context.evaluateScript(
            """
            chrome.scripting.insertCSS({ target: { tabId: 3 }, css: 'a{}', origin: 'USER' });
            chrome.tabs.insertCSS(5, { code: 'b{}', cssOrigin: 'user' });
            chrome.scripting.removeCSS({ target: { tabId: 3 }, css: 'a{}' });
            """)
        let calls = api(posted).compactMap { $0.args as? [String: Any] }
        #expect(calls.count == 3)
        #expect(calls.first?["origin"] as? String == "USER")
        #expect(calls.dropFirst().first?["cssOrigin"] as? String == "user")
        #expect(calls.last?["origin"] == nil, "no origin given: the app takes Chrome's default, author")
    }

    @Test("contextMenus.create answers its id at once; a press fires onClicked and the item's own onclick")
    func menus() throws {
        let (context, posted) = try shim(background: true)
        #expect(context.evaluateScript("chrome.contextMenus.create({ title: 'A' })").toInt32() == 1)
        context.evaluateScript(
            """
            chrome.contextMenus.create({ id: 'b', title: 'B', onclick: function (info) { window.own = info.menuItemId; } });
            chrome.contextMenus.onClicked.addListener(function (info, tab) { window.heard = info.menuItemId + '@' + tab.id; });
            """)
        let created = api(posted).filter { $0.action == "create" }.compactMap {
            ($0.args as? [String: Any])?["id"] as? String
        }
        #expect(created == ["b"])
        context.evaluateScript(
            ExtensionRuntime.deliver(
                "r", kind: "event", id: 0,
                payload: ["name": "menuClicked", "details": ["info": ["menuItemId": "b"], "tab": ["id": 4]]]))
        #expect(context.objectForKeyedSubscript("heard").toString() == "b@4")
        #expect(context.objectForKeyedSubscript("own").toString() == "b")
    }

    @Test("Tab and navigation listeners in the background tell the app, and its events reach them")
    func events() throws {
        let (context, posted) = try shim(background: true)
        context.evaluateScript(
            """
            chrome.webNavigation.onCompleted.addListener(function (d) { window.done = d.tabId + ':' + d.url; });
            chrome.tabs.onUpdated.addListener(function (id, change) { window.change = id + ':' + change.status; });
            chrome.action.onClicked.addListener(function (tab) { window.clicked = tab.id; });
            """)
        let listened = posted.messages.filter { $0["op"] as? String == "listen" }.compactMap { $0["event"] as? String }
        #expect(listened == ["webNavigation.onCompleted", "tabs.onUpdated"])
        context.evaluateScript(
            ExtensionRuntime.deliver(
                "r", kind: "event", id: 0,
                payload: [
                    "name": "webNavigation.onCompleted", "details": ["args": [["tabId": 2, "url": "https://a.test/"]]],
                ]))
        context.evaluateScript(
            ExtensionRuntime.deliver(
                "r", kind: "event", id: 0,
                payload: ["name": "tabs.onUpdated", "details": ["args": [2, ["status": "complete"], ["id": 2]]]]))
        context.evaluateScript(
            ExtensionRuntime.deliver(
                "r", kind: "event", id: 0, payload: ["name": "actionClicked", "details": ["tab": ["id": 6]]]))
        #expect(context.objectForKeyedSubscript("done").toString() == "2:https://a.test/")
        #expect(context.objectForKeyedSubscript("change").toString() == "2:complete")
        #expect(context.objectForKeyedSubscript("clicked").toInt32() == 6)
        context.evaluateScript("chrome.idle.queryState(60, function (state) { window.idle = state; });")
        #expect(context.objectForKeyedSubscript("idle").toString() == "active", "Stylus waits for this at start")
        // The badge and the icon still do nothing.
        #expect(context.evaluateScript("chrome.action.setBadgeText({ text: '1' }); 'ok'").toString() == "ok")
    }

    @Test("Content scripts get none of the background's namespaces, as in Chrome; Firefox builds get menus")
    func contentScripts() throws {
        let (content, _) = try shim(background: false)
        #expect(
            content.evaluateScript(
                "[typeof chrome.scripting, typeof chrome.contextMenus, typeof chrome.notifications, typeof chrome.permissions, typeof chrome.webNavigation].join()"
            ).toString() == "undefined,undefined,undefined,undefined,undefined")
        let (firefox, _) = try shim(background: true, firefox: true)
        #expect(firefox.evaluateScript("browser.menus === browser.contextMenus").toBool())
    }

    @Test(
        "Feature detection on a missing namespace answers false instead of throwing, as Tampermonkey's background does it"
    )
    func featureDetection() throws {
        let (context, posted) = try shim(background: true)
        #expect(
            context.evaluateScript(
                "chrome.webRequest.OnBeforeSendHeadersOptions.hasOwnProperty('EXTRA_HEADERS') + ',' + ('x' in chrome.cookies)"
            ).toString() == "false,false")
        #expect(!posted.messages.contains { $0["op"] as? String == "unsupported" })
    }

    @Test("The first call of an API the browser lacks is reported once, naming it")
    func reported() throws {
        let (context, posted) = try shim(background: true)
        context.evaluateScript(
            """
            for (var i = 0; i < 3; i++) { try { chrome.cookies.getAll({}); } catch (e) {} }
            chrome.commands.getAll(function () {});
            """)
        let reports = posted.messages.filter { $0["op"] as? String == "unsupported" }.map {
            "\($0["name"]!):\($0["ignored"]!)"
        }
        #expect(reports == ["cookies.getAll:0", "commands.getAll:1"])
        let message = ExtensionMessage(body: [
            "op": "unsupported", "frame": "f", "name": "cookies.getAll", "ignored": false,
        ])
        #expect(message?.kind == .unsupported(name: "cookies.getAll", ignored: false))
        #expect(
            ExtensionMessage(body: ["op": "listen", "frame": "f", "event": "webRequest.onBeforeRequest"]) == nil,
            "an event the app never sends")
    }
}

/// MV3 service workers run as a page here, where `importScripts` does not exist; I don't care about
/// cookies and Enhancer for YouTube load their rules with it at the top of the worker and stopped
/// there.
@Suite struct ServiceWorkerImportTests {
    @Test("Literal importScripts names are found in order, relative to the worker's folder")
    func literals() {
        let code = """
            importScripts("rules.js"); importScripts('telemetry.js', "../shared/i18n.js");
            if (x) { importScripts(dynamicName); } importScripts("/top.js", "rules.js");
            """
        #expect(
            ExtensionRuntime.importedScripts(in: code, worker: "data/background.js")
                == ["data/rules.js", "data/telemetry.js", "shared/i18n.js", "top.js"])
    }

    @Test("The worker's page loads the imports before the worker and defines importScripts; MV2 pages get neither")
    func page() {
        let worker = ExtensionRuntime.generatedBackgroundPage(
            scripts: ["data/background.js"], serviceWorker: true, imports: ["data/rules.js"])
        let rules = worker.range(of: "src=\"/data/rules.js\"")
        let main = worker.range(of: "src=\"/data/background.js\"")
        #expect(rules != nil && main != nil && rules!.lowerBound < main!.lowerBound)
        #expect(worker.contains("self.importScripts = function"))
        let mv2 = ExtensionRuntime.generatedBackgroundPage(scripts: ["a.js"])
        #expect(!mv2.contains("importScripts"))
        let module = ExtensionRuntime.generatedBackgroundPage(scripts: ["m.js"], module: true, serviceWorker: true)
        #expect(!module.contains("importScripts") && module.contains("type=\"module\""))
    }
}

/// `executeScript` checked `view.url`, which during a load is the address being loaded, not the
/// page on screen: an extension could start a load to a slow host it may reach and script the
/// page still shown, one it may not reach (second security review, finding 8). The address that
/// counts is the document the script runs in, read from that document, and a load waiting to
/// replace it must be one the extension may reach too.
@Suite struct ExtensionInjectionTargetTests {
    private let allowed: (URL) -> Bool = { $0.host() == "allowed.example" }
    private func url(_ text: String) -> URL { URL(string: text)! }

    @Test("A load on its way to an allowed host does not open the page still shown")
    func pendingLoadDoesNotCount() {
        #expect(
            !ExtensionScripting.mayInject(
                document: url("https://bank.example/account"), loading: url("https://allowed.example/slow"),
                reaches: allowed))
        #expect(
            !ExtensionScripting.mayInject(
                document: url("https://allowed.example/a"), loading: url("https://bank.example/next"),
                reaches: allowed), "a page about to be replaced by one it may not reach")
        #expect(
            ExtensionScripting.mayInject(
                document: url("https://allowed.example/a"), loading: url("https://allowed.example/b"),
                reaches: allowed))
        #expect(
            ExtensionScripting.mayInject(document: url("https://allowed.example/a"), loading: nil, reaches: allowed))
    }

    @Test("Only web pages: no document, or one that is not http or https, is refused")
    func onlyWebPages() {
        #expect(!ExtensionScripting.mayInject(document: nil, loading: nil, reaches: { _ in true }))
        #expect(
            !ExtensionScripting.mayInject(
                document: url("wbext://abc/page.html"), loading: nil, reaches: { _ in true }))
        #expect(
            !ExtensionScripting.mayInject(
                document: url("https://allowed.example/"), loading: url("file:///etc/hosts"), reaches: { _ in true }))
    }

    @Test("A frame's own address is read from it; an about: frame counts as the origin it inherits")
    func documentAddress() {
        #expect(
            ExtensionScripting.documentURL(fromJSON: #"["https://allowed.example/a?b","https://allowed.example"]"#)
                == url("https://allowed.example/a?b"))
        #expect(
            ExtensionScripting.documentURL(fromJSON: #"["about:srcdoc","https://allowed.example"]"#)
                == url("https://allowed.example/"))
        #expect(ExtensionScripting.documentURL(fromJSON: #"["about:blank","null"]"#) == nil)
        #expect(ExtensionScripting.documentURL(fromJSON: "null") == nil)
    }
}
