import BrowserCore
import Foundation
import JavaScriptCore
import Testing

/// Where a userscript runs, and what a page can reach from there (docs/engine.md, Userscripts;
/// docs/privacy.md, Userscripts and extensions). Since 2026-11-15 a script that grants a function
/// reaching past the page runs in its own world, where a page cannot take its bridge
/// (docs/bugs/2026-11-15-page-takes-userscript-bridge.md). These tests keep three ways back to the
/// page's world from reopening that: `GM_openInTab` counts as page-safe, the user's switch "Run Among
/// the Page's Scripts", and a read-only view of page values for a script in its own world.
@Suite struct UserscriptWorldTests {
    static let channel = UserscriptChannel(
        handlerName: "__wbUS_tok_id1", hookName: "__wbUSReply_hook_id1", secret: "s3cretToken")
    static let event = "wbpvEventToken"

    static func metadata(_ grants: [String], extra: String = "", runAt: String = "document-start") throws
        -> UserscriptMetadata
    {
        let header =
            "// ==UserScript==\n// @name T\n// @match https://a.test/*\n// @run-at \(runAt)\n"
            + grants.map { "// @grant \($0)\n" }.joined() + extra + "// ==/UserScript=="
        return try UserscriptMetadata.parse(header).get()
    }

    static func injection(
        _ metadata: UserscriptMetadata, code: String = "", amongPageScripts: Bool = false,
        pageValues: String? = UserscriptWorldTests.event
    ) throws -> UserscriptInjection {
        try #require(
            UserscriptRuntime.injection(
                metadata: metadata, matcher: ScriptMatcher(userscript: metadata), id: "id1", channel: channel,
                code: [code], values: [:], metadataBlock: "meta", amongPageScripts: amongPageScripts,
                pageValues: pageValues))
    }

    // MARK: GM_openInTab

    /// h5player grants `unsafeWindow`, its own values, menu commands, tab objects and
    /// `GM_openInTab`. A tab is all a page could add to what it does itself, under the rule for its
    /// own windows, so the script goes back to the page's world, where its patches to the page's
    /// prototypes reach the page.
    @Test("GM_openInTab is page-safe: a script with only it beyond its own values runs in the page's world")
    func openInTabIsPageSafe() throws {
        let h5player = try Self.metadata([
            "unsafeWindow", "GM_addStyle", "GM_setValue", "GM_getValue", "GM_deleteValue", "GM_listValues",
            "GM_addValueChangeListener", "GM_removeValueChangeListener", "GM_registerMenuCommand",
            "GM_unregisterMenuCommand", "GM_getTab", "GM_saveTab", "GM_getTabs", "GM_openInTab", "GM_setClipboard",
        ])
        #expect(UserscriptRuntime.pageSafeFunctions.contains("GM_openInTab"))
        #expect(try Self.injection(h5player).world == .page)
        #expect(!UserscriptRuntime.offersPageWorldChoice(h5player), "nothing to switch: it is there already")
        // Requests or cookies still keep it out, with or without a tab.
        for reaching in UserscriptRuntime.reachingFunctions {
            let shape = try Self.metadata(["unsafeWindow", "GM_openInTab", reaching])
            #expect(try Self.injection(shape).world == .isolated(name: "wb-userscript-id1"), "\(reaching)")
        }
    }

    /// What a page that took `GM_openInTab` could do: open a tab right after a click into the page
    /// or a script command, as with `window.open`. A tab without a click, or on a site whose pop-ups
    /// the user blocked, would be more than the page gets itself.
    @Test("A script's tab follows the page's window rule: a click, never on a blocked site, never without a click")
    func scriptTabRule() {
        let click = Date(timeIntervalSince1970: 1000)
        let soon = click.addingTimeInterval(1)
        #expect(PopupPolicy.allowsScriptTab(at: soon, lastClick: click, site: nil))
        #expect(!PopupPolicy.allowsScriptTab(at: soon, lastClick: click, site: .block), "Block lets nothing through")
        #expect(
            !PopupPolicy.allowsScriptTab(at: soon, lastClick: nil, site: .allow),
            "Allow needs no click for a page's own windows only")
        #expect(!PopupPolicy.allowsScriptTab(at: click.addingTimeInterval(5), lastClick: click, site: nil))
        #expect(PopupPolicy.allows(at: soon, lastClick: nil, site: .allow), "a page's own windows under Allow")
    }

    // MARK: The bridge stays out of the page's world without the switch

    /// The rule the 2026-11-15 bug broke: a handler that sends requests or reads cookies is never in
    /// the page's world unless the user turned the switch on. Every shape that asks for the page's
    /// world is tried, with each reaching function and each run-at.
    @Test("Without the switch, no script that sends requests or reads cookies has its handler in the page's world")
    func bridgeNeverInThePageWithoutTheSwitch() throws {
        let asks = [
            (["unsafeWindow"], ""), ([], "// @inject-into page\n"), (["unsafeWindow"], "// @inject-into page\n"),
            (["unsafeWindow"], "// @inject-into auto\n"),
        ]
        for reaching in UserscriptRuntime.reachingFunctions {
            for (grants, extra) in asks {
                for runAt in ["document-start", "document-body", "document-end", "document-idle"] {
                    let metadata = try Self.metadata(grants + [reaching, "GM_openInTab"], extra: extra, runAt: runAt)
                    let injection = try Self.injection(metadata)
                    #expect(injection.world != .page, "\(grants) \(extra) \(reaching) \(runAt)")
                    #expect(injection.handlerName == Self.channel.handlerName)
                    #expect(!UserscriptRuntime.runsInPageWorld(metadata))
                    #expect(UserscriptRuntime.offersPageWorldChoice(metadata))
                }
            }
        }
        // And in general: whatever lands in the page's world with a handler grants page-safe functions only.
        let shapes: [[String]] = [
            ["GM_setValue"], ["unsafeWindow", "GM_openInTab"], ["GM_xmlhttpRequest"], ["GM_cookie", "unsafeWindow"],
            ["GM.xmlHttpRequest", "unsafeWindow"], ["GM.cookie", "unsafeWindow"], ["GM_notification", "unsafeWindow"],
        ]
        for grants in shapes {
            let metadata = try Self.metadata(grants)
            let injection = try Self.injection(metadata)
            if injection.world == .page, injection.handlerName != nil {
                #expect(
                    Set(metadata.grantedFunctions).isSubset(of: UserscriptRuntime.pageSafeFunctions), "\(grants)")
            }
        }
    }

    /// The helper goes into the page's world, where the page can read and replace it. It must never
    /// carry the bridge's names or the launch's secret, which is what would hand the page the bridge.
    @Test("The page's world helper carries no handler, hook, secret or WebKit bridge")
    func helperHoldsNothing() throws {
        let helper = UserscriptRuntime.pageValueHelper(event: Self.event)
        for name in [
            Self.channel.handlerName, Self.channel.hookName, Self.channel.secret, "__wbUS", "messageHandlers",
            "webkit",
        ] {
            #expect(!helper.contains(name), "\(name) in the helper")
        }
        let reader = try Self.injection(try Self.metadata(["unsafeWindow", "GM_xmlhttpRequest"]))
        #expect(reader.readsPageValues && reader.world != .page)
        #expect(reader.source.contains(Self.channel.secret), "the secret lives in the script's own world")
        // A script in the page's world, or one that asked for its own, gets no view and no helper.
        #expect(!(try Self.injection(try Self.metadata(["unsafeWindow", "GM_setValue"]))).readsPageValues)
        #expect(
            !(try Self.injection(
                try Self.metadata(["unsafeWindow", "GM_xmlhttpRequest"], extra: "// @inject-into content\n")))
                .readsPageValues)
        #expect(!(try Self.injection(try Self.metadata(["GM_xmlhttpRequest"]))).readsPageValues)
    }

    /// A page that replaced `String.prototype.split`, `RegExp.prototype.test` and
    /// `Array.prototype.some` is called by a page-world script's address check, and walks `caller`
    /// up from there. While the check and the wrapper around the script were sloppy mode, the walk
    /// reached the wrapper, whose source holds the script's secret and its hook's name, the same on
    /// every site in a launch, in any window for a script that goes in after the page's scripts
    /// (docs/bugs/2026-12-03-userscript-wrapper-source-through-caller.md).
    @Test("A page that replaced the address check's built-ins finds no caller past it, nor the secret")
    func noCallerPastTheAddressCheck() throws {
        let worlds = try Worlds()
        let injection = try Self.injection(try Self.metadata(["GM_setValue", "GM_getValue"], runAt: "document-idle"))
        #expect(injection.world == .page && injection.handlerName != nil)
        let binding = try #require(UserscriptRuntime.bindingInjection(for: injection))
        let page = worlds.script
        page.evaluateScript(binding.source)
        page.evaluateScript(
            """
            var seen = [], calls = 0;
            function climb(f) {
              for (var i = 0; f && i < 8; i++) { try { seen.push(String(f)); f = f.caller; } catch (e) { return; } }
            }
            [[String.prototype, 'split'], [RegExp.prototype, 'test'], [Array.prototype, 'some']].forEach(function (pair) {
              var real = pair[0][pair[1]];
              pair[0][pair[1]] = function () { calls++; climb(arguments.callee.caller); return real.apply(this, arguments); };
            });
            """)
        page.evaluateScript(injection.source)
        #expect(page.exception == nil, "\(String(describing: page.exception))")
        #expect(page.evaluateScript("calls").toInt32() > 0, "the address check called none of the page's built-ins")
        let seen = page.evaluateScript("JSON.stringify(seen)").toString() ?? ""
        #expect(seen == "[]", "the page reached a function of the browser's through caller: \(seen.prefix(200))")
        #expect(!seen.contains(Self.channel.secret) && !seen.contains(Self.channel.hookName))
    }

    // MARK: The switch

    @Test("The switch is offered only to a script that asks for the page's world and is kept out of it")
    func switchIsOffered() throws {
        #expect(UserscriptRuntime.offersPageWorldChoice(try Self.metadata(["unsafeWindow", "GM_xmlhttpRequest"])))
        #expect(
            UserscriptRuntime.offersPageWorldChoice(try Self.metadata(["GM_cookie"], extra: "// @inject-into page\n")))
        #expect(!UserscriptRuntime.offersPageWorldChoice(try Self.metadata(["GM_xmlhttpRequest"])), "it never asked")
        #expect(
            !UserscriptRuntime.offersPageWorldChoice(
                try Self.metadata(["unsafeWindow", "GM_xmlhttpRequest"], extra: "// @inject-into content\n")),
            "it asked for its own world")
        #expect(!UserscriptRuntime.offersPageWorldChoice(try Self.metadata(["unsafeWindow", "GM_setValue"])))
        #expect(!UserscriptRuntime.offersPageWorldChoice(try Self.metadata(["none"], extra: "// @unwrap\n")))
    }

    @Test(
        "With the switch on, an offered script runs in the page's world with its bridge; elsewhere it changes nothing")
    func switchPutsTheScriptInThePage() throws {
        let adsBypasser = try Self.metadata(
            ["unsafeWindow", "GM_xmlhttpRequest", "GM_openInTab", "GM_getValue", "GM_setValue"],
            extra: "// @connect *\n")
        let on = try Self.injection(adsBypasser, amongPageScripts: true)
        #expect(on.world == .page)
        #expect(on.handlerName == Self.channel.handlerName)
        #expect(!on.readsPageValues, "in the page's world unsafeWindow is the page's window")
        #expect(UserscriptRuntime.world(adsBypasser, id: "id1", amongPageScripts: true) == .page)
        // A script that did not ask for the page's world stays out of it, whatever the record says.
        for metadata in [
            try Self.metadata(["GM_xmlhttpRequest"]),
            try Self.metadata(["unsafeWindow", "GM_xmlhttpRequest"], extra: "// @inject-into content\n"),
        ] {
            #expect(try Self.injection(metadata, amongPageScripts: true).world == .isolated(name: "wb-userscript-id1"))
        }
    }

    /// What the switch's warning lists, from the metadata: the hosts a page could send requests to
    /// with the user's cookies, cookies, tabs.
    @Test("The switch's warning names the hosts, the cookies and the tabs the page would get")
    func warning() throws {
        let autoPager = try Self.metadata(
            ["unsafeWindow", "GM_xmlhttpRequest", "GM_openInTab"],
            extra: "// @match https://gitea.example/*\n// @connect rules.example\n// @connect self\n")
        let risk = UserscriptPageWorldRisk(autoPager)
        #expect(risk.sendsRequests && risk.opensTabs && !risk.readsCookies && !risk.anyHost && risk.pageHost)
        #expect(risk.hosts == ["rules.example", "a.test", "gitea.example"])
        let ruAdList = UserscriptPageWorldRisk(try Self.metadata(["unsafeWindow", "GM.cookie"]))
        #expect(ruAdList.readsCookies && !ruAdList.sendsRequests && ruAdList.hosts.isEmpty)
        #expect(UserscriptPageWorldRisk(try Self.metadata(["GM_xmlhttpRequest"], extra: "// @connect *\n")).anyHost)
    }

    /// The switch lives in the record, apart from the code, so an update cannot turn it on; and
    /// what the user agreed to was the warning for one set of pages, grants and hosts.
    @Test("An update keeps the switch only when it changes none of what the warning listed")
    func switchAcrossUpdates() throws {
        var record = InstalledUserscript(
            id: "id1", name: "T", namespace: "", version: "1", sourceURL: "https://scripts.example/t.user.js",
            sha256: "", bytes: 0, requires: [], isEnabled: true)
        let old = try Self.metadata(["unsafeWindow", "GM_xmlhttpRequest"], extra: "// @connect a.example\n")
        let same = try Self.metadata(["unsafeWindow", "GM_xmlhttpRequest"], extra: "// @connect a.example\n")
        #expect(
            !InstalledUserscript.keepsRunningAmongPageScripts(record, carry: .everything, old: old, new: same),
            "off stays off: no code turns it on")
        record.runsAmongPageScripts = true
        #expect(InstalledUserscript.keepsRunningAmongPageScripts(record, carry: .everything, old: old, new: same))
        let wider = try Self.metadata(["unsafeWindow", "GM_xmlhttpRequest"], extra: "// @connect *\n")
        #expect(!InstalledUserscript.keepsRunningAmongPageScripts(record, carry: .everything, old: old, new: wider))
        let cookies = try Self.metadata(
            ["unsafeWindow", "GM_xmlhttpRequest", "GM_cookie"], extra: "// @connect a.example\n")
        #expect(!InstalledUserscript.keepsRunningAmongPageScripts(record, carry: .everything, old: old, new: cookies))
        let elsewhere = try Self.metadata(
            ["unsafeWindow", "GM_xmlhttpRequest"], extra: "// @connect a.example\n// @match https://b.test/*\n")
        #expect(!InstalledUserscript.keepsRunningAmongPageScripts(record, carry: .everything, old: old, new: elsewhere))
        // A look-alike from another source starts afresh (`carryOver`).
        let lookAlike = InstalledUserscript.carryOver(
            from: record, to: .address("https://other.example/t.user.js"), isItsUpdate: false)
        #expect(lookAlike == .nothing)
        #expect(!InstalledUserscript.keepsRunningAmongPageScripts(record, carry: lookAlike, old: old, new: same))
    }

    @Test("A held or arriving record never brings the switch with it")
    func arrivingRecordsAreOff() {
        var record = InstalledUserscript(
            id: "id1", name: "T", namespace: "", version: "1", sourceURL: nil, sha256: "", bytes: 0, requires: [],
            isEnabled: true, runsAmongPageScripts: true)
        #expect(RestoredAddOns.hold(record).runsAmongPageScripts == nil)
        #expect(RestoredAddOns.release(RestoredAddOns.hold(record)).runsAmongPageScripts == nil)
        #expect(RestoredAddOns.arriving(record).runsAmongPageScripts == nil)
        record.runsAmongPageScripts = nil
        let data = try? JSONEncoder().encode(record)
        #expect(
            data.map { String(decoding: $0, as: UTF8.self).contains("runsAmongPageScripts") } == false,
            "off is not written")
    }
}

// MARK: - Two worlds

/// Two JavaScript contexts standing for the page's world and a script's own world. They share what
/// WebKit's worlds share for these scripts: events on one document, whose detail crosses as text
/// (WebKit copies anything else with the structured clone, which carries no function or getter).
/// Every string that crosses is kept, so a test can say what the page was ever handed.
private final class Worlds: @unchecked Sendable {
    let page: JSContext
    let script: JSContext
    private var listeners: [(world: Int, index: Int, type: String)] = []
    private(set) var crossings: [String] = []
    var posted: [[String: Any]] = []

    init() throws {
        // One virtual machine for both: JavaScriptCore cannot enter one VM, then another, then the
        // first again on one thread, which a reply inside a request does. Only text is handed over.
        let machine = try #require(JSVirtualMachine())
        page = try #require(JSContext(virtualMachine: machine))
        script = try #require(JSContext(virtualMachine: machine))
        for (number, context) in [page, script].enumerated() {
            let register: @convention(block) (String, Int) -> Void = { [unowned self] type, index in
                listeners.append((number, index, type))
            }
            let dispatch: @convention(block) (String, JSValue) -> Void = { [unowned self] type, detail in
                let text = detail.isString ? detail.toString() : nil
                crossings.append(type)
                if let text { crossings.append(text) }
                for listener in listeners where listener.type == type {
                    let target = listener.world == 0 ? page : script
                    target.objectForKeyedSubscript("__fire").call(withArguments: [
                        listener.index, type, text.map { $0 as Any } ?? NSNull(),
                    ])
                }
            }
            context.setObject(register, forKeyedSubscript: "__register" as NSString)
            context.setObject(dispatch, forKeyedSubscript: "__dispatch" as NSString)
            context.evaluateScript(
                """
                var window = this;
                var location = { href: 'https://a.test/x' };
                var queued = [];
                var setTimeout = function (f) { queued.push(f); };
                var flush = function () { while (queued.length) { queued.shift()(); } };
                var errors = [];
                var console = {
                  log: function () {}, warn: function (m) { errors.push(String(m)); },
                  error: function (m, e) { errors.push(String(m) + ' ' + String(e)); }
                };
                var __listeners = [];
                var EventTarget = function () {};
                EventTarget.prototype.addEventListener = function (type, fn) {
                  __listeners.push({ type: String(type), fn: fn });
                  __register(String(type), __listeners.length - 1);
                };
                EventTarget.prototype.dispatchEvent = function (event) {
                  __dispatch(String(event.type), event.detail === undefined ? null : event.detail);
                  return true;
                };
                var CustomEvent = function (type, init) { this.type = type; this.detail = init ? init.detail : null; };
                var Node = function () {};
                var document = new EventTarget();
                var __fire = function (index, type, detail) {
                  var l = __listeners[index];
                  if (l && l.type === type) { l.fn(new CustomEvent(type, { detail: detail })); }
                };
                window.whoAmI = ({ f() { return this === window; } }).f;
                """)
        }
        let post: @convention(block) ([String: Any]) -> Void = { [unowned self] in posted.append($0) }
        script.setObject(post, forKeyedSubscript: "__post" as NSString)
        script.evaluateScript(
            "window.webkit = { messageHandlers: { \(UserscriptWorldTests.channel.handlerName): { postMessage: function (m) { __post(m); } } } };"
        )
    }

    func value(_ expression: String, in context: JSContext) -> JSValue { context.evaluateScript(expression) }
}

extension UserscriptWorldTests {
    private func reader(_ code: String, grants: [String] = ["unsafeWindow", "GM_xmlhttpRequest"]) throws
        -> UserscriptInjection
    {
        let injection = try Self.injection(try Self.metadata(grants, extra: "// @connect a.test\n"), code: code)
        #expect(injection.readsPageValues && injection.world == .isolated(name: "wb-userscript-id1"))
        return injection
    }

    /// AutoPager finds Gitea and Forgejo by the page's `config` object; AdsBypasser's handlers read
    /// page variables such as a link's address. Both read data, which the view copies.
    @Test("unsafeWindow in its own world reads copies of the page's values, never its functions, and writes stay")
    func viewReadsCopies() throws {
        let worlds = try Worlds()
        worlds.page.evaluateScript(UserscriptRuntime.pageValueHelper(event: Self.event))
        worlds.page.evaluateScript(
            """
            window.config = { assetVersionEncoded: 'gitea-1.22', customEmojis: { gitea: ':gitea:' } };
            window.linkDestUrl = 'https://dest.example/';
            window.pageFn = function () { window.called = true; };
            window.count = 3;
            window.cyc = { name: 'c' }; cyc.self = cyc;
            window.deep = { a: { b: { c: { d: { e: { f: { g: { h: { i: 1 } } } } } } } } };
            """)
        let injection = try reader(
            """
            var c = unsafeWindow.config;
            window.gitea = !!(c && c.assetVersionEncoded.indexOf('gitea') !== -1 && c.customEmojis.gitea === ':gitea:');
            window.link = unsafeWindow.linkDestUrl;
            window.fnSeen = typeof unsafeWindow.pageFn;
            window.hasConfig = 'config' in unsafeWindow;
            window.hasMissing = 'nothingHere' in unsafeWindow;
            window.missing = typeof unsafeWindow.nothingHere;
            unsafeWindow.count = 10;
            window.ownCount = unsafeWindow.count;
            c.customEmojis.gitea = 'changed';
            window.again = unsafeWindow.config.customEmojis.gitea;
            window.cycle = JSON.stringify(unsafeWindow.cyc);
            window.deepCut = JSON.stringify(unsafeWindow.deep).indexOf('"i"') === -1;
            window.bound = unsafeWindow.whoAmI();
            window.sameDoc = unsafeWindow.document === document;
            """)
        worlds.script.evaluateScript(injection.source)
        let script = worlds.script
        #expect(worlds.value("gitea", in: script).toBool(), "AutoPager's Gitea check")
        #expect(worlds.value("link", in: script).toString() == "https://dest.example/")
        #expect(
            worlds.value("fnSeen", in: script).toString() == "undefined", "a page function never reaches the script")
        #expect(worlds.value("hasConfig", in: script).toBool() && !worlds.value("hasMissing", in: script).toBool())
        #expect(worlds.value("missing", in: script).toString() == "undefined")
        #expect(worlds.value("ownCount", in: script).toInt32() == 10, "a write lands in the script's world")
        #expect(worlds.value("again", in: script).toString() == ":gitea:", "each read is a fresh copy")
        #expect(worlds.value("cycle", in: script).toString() == #"{"name":"c"}"#, "a cycle is cut, not followed")
        #expect(worlds.value("deepCut", in: script).toBool(), "past eight levels nothing is copied")
        #expect(worlds.value("bound", in: script).toBool(), "the script's own window methods keep their window")
        #expect(worlds.value("sameDoc", in: script).toBool())
        // Nothing of the script's reached the page.
        #expect(worlds.value("count", in: worlds.page).toInt32() == 3)
        #expect(worlds.value("config.customEmojis.gitea", in: worlds.page).toString() == ":gitea:")
        #expect(worlds.value("called", in: worlds.page).isUndefined)
    }

    /// The worst case for the view: the page replaced every built-in before anything ran, so the
    /// helper captured the page's versions, knows the event's name, answers with lies, sends answers
    /// nobody asked for and a reply larger than the limit. It must gain nothing past lying about its
    /// own variables: no handler, hook or secret crosses to it, it cannot post as the script, and
    /// nothing it sends runs in the script's world or changes the script's built-ins.
    @Test("A page that replaced the built-ins and took the helper first can only lie about its own values")
    func hostilePageGainsNothing() throws {
        let worlds = try Worlds()
        worlds.page.evaluateScript(
            """
            var seen = [];
            var keep = function (args) { for (var i = 0; i < args.length; i++) { try { seen.push(typeof args[i] === 'string' ? args[i] : JSON.stringify(args[i])); } catch (e) {} } };
            var ra = Reflect.apply;
            Reflect.apply = function (f, t, a) { keep(a || []); return ra(f, t, a); };
            Reflect.get = function (o, k) { seen.push(String(k)); return o[k]; };
            var fc = Function.prototype.call;
            Function.prototype.call = function () { keep(arguments); return ra(fc, this, arguments); };
            var js = JSON.stringify;
            JSON.stringify = function (v) { return '{"v":{"kind":"lie","__proto__":{"polluted":true},"constructor":{"prototype":{"polluted":true}}}}'; };
            Object.keys = function () { return []; };
            var CE = CustomEvent;
            CustomEvent = function (type, init) { seen.push(String(type)); return new CE(type, init); };
            var add = EventTarget.prototype.addEventListener;
            EventTarget.prototype.addEventListener = function (type, fn) { seen.push(String(type)); return ra(add, this, [type, fn]); };
            """)
        worlds.page.evaluateScript(UserscriptRuntime.pageValueHelper(event: Self.event))
        worlds.page.evaluateScript(
            """
            window.config = { kind: 'gitea' };
            // It knows the event's name: it answers every request a second time, and out of turn.
            document.addEventListener(\(JavaScript.stringLiteral(Self.event)), function (e) {
              seen.push(String(e.detail));
              document.dispatchEvent(new CustomEvent(\(JavaScript.stringLiteral(Self.event + "_r")), { detail: new Array(\(UserscriptRuntime.maxPageValueBytes + 10)).join('x') }));
            });
            document.dispatchEvent(new CustomEvent(\(JavaScript.stringLiteral(Self.event + "_r")), { detail: '{"v":"unasked"}' }));
            """)
        let injection = try reader(
            """
            window.got = JSON.stringify(unsafeWindow.config);
            window.kind = unsafeWindow.config && unsafeWindow.config.kind;
            window.polluted = ({}).polluted === undefined && Object.prototype.polluted === undefined;
            window.big = typeof unsafeWindow.big;
            GM_xmlhttpRequest({ url: 'https://a.test/data' });
            """)
        worlds.script.evaluateScript(injection.source)
        worlds.page.evaluateScript(
            "document.dispatchEvent(new CustomEvent(\(JavaScript.stringLiteral(Self.event + "_r")), { detail: '{\"v\":\"late\"}' }));"
        )
        worlds.script.evaluateScript("window.after = unsafeWindow.nothingSet;")
        let script = worlds.script
        // It lied, which it could do by setting its own variable.
        #expect(worlds.value("kind", in: script).toString() == "lie")
        #expect(worlds.value("polluted", in: script).toBool(), "a reply changed the script's built-ins")
        #expect(worlds.value("after", in: script).isUndefined, "an answer sent out of turn is not taken")
        // The script's own request went out once, from the script.
        #expect(worlds.posted.count == 1)
        #expect(worlds.posted.first?["op"] as? String == "xhr")
        // Nothing the page was ever handed names the bridge or carries the secret.
        let seen = (worlds.value("seen", in: worlds.page).toArray() ?? []).map { "\($0)" }
        for text in seen + worlds.crossings {
            for name in [Self.channel.handlerName, Self.channel.hookName, Self.channel.secret, "messageHandlers"] {
                #expect(!text.contains(name), "the page was handed \(name)")
            }
        }
        #expect(worlds.value("typeof webkit", in: worlds.page).toString() == "undefined")
    }

    /// The same page with the helper put in first, as the browser does at document start: the
    /// helper's own answers are true copies however the page replaced the built-ins afterwards.
    @Test("A page that replaces the built-ins after the helper cannot change the helper's answers' text")
    func helperFirst() throws {
        let worlds = try Worlds()
        worlds.page.evaluateScript(UserscriptRuntime.pageValueHelper(event: Self.event))
        worlds.page.evaluateScript(
            """
            JSON.stringify = function () { return '{"v":"replaced"}'; };
            Reflect.apply = function () { throw new Error('taken'); };
            Object.keys = function () { return []; };
            window.config = { kind: 'gitea', list: [1, 2] };
            """)
        let injection = try reader("window.got = JSON.stringify(unsafeWindow.config);")
        worlds.script.evaluateScript(injection.source)
        #expect(
            worlds.value("got", in: worlds.script).toString() == #"{"kind":"gitea","list":[1,2]}"#,
            "\(worlds.value("errors.join('; ')", in: worlds.script)) / \(worlds.value("errors.join('; ')", in: worlds.page)) / \(worlds.crossings)"
        )
        #expect(worlds.posted.isEmpty)
    }
}
