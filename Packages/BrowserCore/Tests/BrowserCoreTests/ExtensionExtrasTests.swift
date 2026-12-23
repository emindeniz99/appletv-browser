import BrowserCore
import Foundation
import JavaScriptCore
import Testing

/// Ports join a content script's frame, the background page and the extension's own pages. Only an
/// end may post into its port, and when an end goes the other is told, or an extension waits forever
/// on a page that has gone (Chrome's `onDisconnect`).
@Suite struct ExtensionPortTests {
    let frame = ExtensionEndpoint.frame(tab: 3, document: "doc-a")

    @Test("A port carries messages between its two ends only")
    func routing() {
        var ports = ExtensionPorts()
        let opened = ports.open("p1", from: frame, to: .background)
        #expect(opened)
        #expect(ports.peer(of: "p1", from: frame) == .background)
        #expect(ports.peer(of: "p1", from: .background) == frame)
        // Another frame naming the port reaches nobody.
        #expect(ports.peer(of: "p1", from: .frame(tab: 4, document: "doc-b")) == nil)
        #expect(ports.peer(of: "p1", from: .page(1)) == nil)
        // The same id twice would let a second opener take over the first one's port.
        let taken = ports.open("p1", from: .page(1), to: .background)
        let toItself = ports.open("self", from: .background, to: .background)
        #expect(!taken)
        #expect(!toItself)
    }

    @Test("Closing a port tells the other end, and only an end may close it")
    func closing() {
        var ports = ExtensionPorts()
        _ = ports.open("p1", from: frame, to: .background)
        let byStranger = ports.close("p1", from: .page(2))
        #expect(byStranger == nil)
        #expect(ports.count == 1)
        let byEnd = ports.close("p1", from: .background)
        #expect(byEnd == frame)
        #expect(ports.count == 0)
        let again = ports.close("p1", from: frame)
        #expect(again == nil)
    }

    @Test("A tab's new document or its closing closes its frames' ports and tells the background")
    func endsGoing() {
        var ports = ExtensionPorts()
        _ = ports.open("a", from: frame, to: .background)
        _ = ports.open("b", from: .background, to: .frame(tab: 3, document: "doc-b"))
        _ = ports.open("c", from: .frame(tab: 5, document: "doc-c"), to: .background)
        _ = ports.open("d", from: .page(1), to: .background)
        let notices = ports.remove { $0.isIn(tab: 3) }
        #expect(notices.map(\.port) == ["a", "b"])
        #expect(notices.allSatisfy { $0.notify == .background })
        #expect(ports.count == 2)
        // The background stopping tells the frame and the page.
        let stopped = ports.remove { $0 == .background }
        #expect(Set(stopped.map(\.notify)) == [.frame(tab: 5, document: "doc-c"), .page(1)])
        #expect(!ports.hasPorts(at: .background))
    }

    @Test("A script that connects in a loop stops at the limit")
    func limit() {
        var ports = ExtensionPorts()
        var opened = 0
        for index in 0..<ExtensionPorts.maxOpen where ports.open("p\(index)", from: frame, to: .background) {
            opened += 1
        }
        #expect(opened == ExtensionPorts.maxOpen)
        let past = ports.open("one-more", from: frame, to: .background)
        #expect(!past)
    }

    @Test("The port messages read as what the shim posts")
    func messages() {
        let connect = ExtensionMessage(body: [
            "op": "connect", "frame": "f", "port": "f-1", "name": "tab", "tabId": 4, "frameId": 0,
        ])
        #expect(connect?.kind == .connect(port: "f-1", name: "tab", tabId: 4, frameId: 0))
        let message = ExtensionMessage(body: ["op": "portMessage", "frame": "f", "port": "f-1", "text": "{}"])
        #expect(message?.kind == .portMessage(port: "f-1", text: "{}"))
        let closed = ExtensionMessage(body: ["op": "portDisconnect", "frame": "f", "port": "f-1", "noListener": true])
        #expect(closed?.kind == .portDisconnect(port: "f-1", noListener: true))
        #expect(ExtensionMessage(body: ["op": "connect", "frame": "f", "port": ""]) == nil)
        let rules = ExtensionMessage(body: [
            "op": "dnr", "frame": "f", "action": "updateDynamic", "rules": "[]", "removeIds": [1, 2],
        ])
        #expect(
            rules?.kind == .netRules(action: "updateDynamic", rules: "[]", removeIds: [1, 2], enable: [], disable: []))
    }
}

/// declarativeNetRequest rules become one WebKit content rule list per extension. WebKit decides by
/// order and Chrome by priority, so a wrong order lets an ad through that the extension blocks, or
/// blocks what it allows; a filter translated loosely blocks other sites.
@Suite struct DeclarativeNetRequestTests {
    private func rules(_ json: String) throws -> (
        list: [[String: Any]], conversion: DeclarativeNetRequest.Conversion
    ) {
        let parsed = try #require(DeclarativeNetRequest.rules(in: Data(json.utf8)))
        let conversion = DeclarativeNetRequest.convert(parsed)
        let list =
            try conversion.json.map {
                try #require(JSONSerialization.jsonObject(with: Data($0.utf8)) as? [[String: Any]])
            } ?? []
        return (list, conversion)
    }

    private func matches(_ regex: String, _ url: String) -> Bool {
        url.range(of: regex, options: [.regularExpression, .caseInsensitive]) != nil
    }

    @Test("|| anchors a site and its subdomains, never a name that only ends the same")
    func domainAnchor() throws {
        let regex = try #require(DeclarativeNetRequest.urlFilterRegex("||ads.example.com^"))
        #expect(matches(regex, "https://ads.example.com/banner.js"))
        #expect(matches(regex, "http://cdn.ads.example.com:8080/x"))
        #expect(!matches(regex, "https://badads.example.com/"))
        #expect(!matches(regex, "https://ads.example.com.evil.test/"))
        #expect(!matches(regex, "https://example.org/?u=ads.example.com"))
        // The site as a user name: an allow rule for it must not let evil.test through.
        #expect(!matches(regex, "http://ads.example.com:x@evil.test/"))
    }

    @Test("| anchors an end, * is anything, a trailing ^ is a separator or the end of the address")
    func filterSyntax() throws {
        let start = try #require(DeclarativeNetRequest.urlFilterRegex("|https://x.test/a"))
        #expect(matches(start, "https://x.test/a/b"))
        #expect(!matches(start, "http://y.test/?https://x.test/a"))
        let end = try #require(DeclarativeNetRequest.urlFilterRegex("/ad.js|"))
        #expect(matches(end, "https://x.test/ad.js"))
        #expect(!matches(end, "https://x.test/ad.js?v=1"))
        let star = try #require(DeclarativeNetRequest.urlFilterRegex("/banner/*.gif"))
        #expect(matches(star, "https://x.test/banner/big.gif"))
        #expect(!matches(star, "https://x.test/banner.gif"))
        let separator = try #require(DeclarativeNetRequest.urlFilterRegex("track^"))
        #expect(matches(separator, "https://x.test/track"))
        #expect(matches(separator, "https://x.test/track?id=1"))
        #expect(!matches(separator, "https://x.test/tracker"))
        #expect(DeclarativeNetRequest.urlFilterRegex("ünïcode") == nil)
    }

    @Test("A block rule covers every load but the page itself, as Chrome's default resource types do")
    func defaultTypes() throws {
        let (list, conversion) = try rules(
            #"[{"id": 1, "action": {"type": "block"}, "condition": {"urlFilter": "ad"}}]"#)
        #expect(conversion.converted == 1)
        let triggers = list.map { $0["trigger"] as? [String: Any] ?? [:] }
        let subresources = try #require(triggers.first { ($0["resource-type"] as? [String]) != ["document"] })
        #expect((subresources["resource-type"] as? [String])?.contains("script") == true)
        #expect((subresources["resource-type"] as? [String])?.contains("document") == false)
        let frames = try #require(triggers.first { ($0["resource-type"] as? [String]) == ["document"] })
        #expect(frames["load-context"] as? [String] == ["child-frame"])
        #expect(list.allSatisfy { ($0["action"] as? [String: Any])?["type"] as? String == "block" })
    }

    @Test("Higher priority goes last; at one priority allow beats block, as WebKit lets the later rule win")
    func order() throws {
        let json = #"""
            [{"id": 1, "priority": 2, "action": {"type": "block"}, "condition": {"urlFilter": "a", "resourceTypes": ["script"]}},
             {"id": 2, "priority": 1, "action": {"type": "allow"}, "condition": {"urlFilter": "b", "resourceTypes": ["script"]}},
             {"id": 3, "priority": 2, "action": {"type": "allow"}, "condition": {"urlFilter": "c", "resourceTypes": ["script"]}},
             {"id": 4, "priority": 2, "action": {"type": "upgradeScheme"}, "condition": {"urlFilter": "d", "resourceTypes": ["script"]}}]
            """#
        let (list, _) = try rules(json)
        let order = list.map { ($0["trigger"] as? [String: Any])?["url-filter"] as? String ?? "" }
        #expect(order == ["b", "d", "a", "c"])
        let actions = list.map { ($0["action"] as? [String: Any])?["type"] as? String ?? "" }
        #expect(actions == ["ignore-previous-rules", "make-https", "block", "ignore-previous-rules"])
    }

    @Test("Domains: initiators become if-domain, excluded initiators unless-domain, request domains anchor the address")
    func domains() throws {
        let json = #"""
            [{"id": 1, "action": {"type": "block"}, "condition": {"initiatorDomains": ["Site.test"], "resourceTypes": ["image"]}},
             {"id": 2, "action": {"type": "block"}, "condition": {"excludedInitiatorDomains": ["ok.test"], "resourceTypes": ["image"]}},
             {"id": 3, "action": {"type": "block"}, "condition": {"requestDomains": ["ads.test"], "urlFilter": "pix", "resourceTypes": ["image"]}}]
            """#
        let (list, _) = try rules(json)
        let triggers = list.map { $0["trigger"] as? [String: Any] ?? [:] }
        #expect(triggers[0]["if-domain"] as? [String] == ["*site.test"])
        #expect(triggers[1]["unless-domain"] as? [String] == ["*ok.test"])
        let address = try #require(triggers[2]["url-filter"] as? String)
        #expect(matches(address, "https://cdn.ads.test/a/pix.gif"))
        #expect(!matches(address, "https://other.test/pix.gif"))
    }

    @Test("An excluded request domain follows its rule with an exception for that domain")
    func exclusion() throws {
        let json = #"""
            [{"id": 1, "action": {"type": "block"}, "condition": {"urlFilter": "ad", "excludedRequestDomains": ["good.test"], "resourceTypes": ["script"]}}]
            """#
        let (list, _) = try rules(json)
        #expect(list.count == 2)
        #expect((list[1]["action"] as? [String: Any])?["type"] as? String == "ignore-previous-rules")
        let address = try #require((list[1]["trigger"] as? [String: Any])?["url-filter"] as? String)
        #expect(matches(address, "https://good.test/ad.js"))
        #expect(matches(address, "https://good.test:8443/ad.js"))
        #expect(!matches(address, "http://good.test:x@evil.test/ad.js"), "good.test is a user name there")
    }

    @Test("Frame types split by load context: the top page alone is document in the top frame")
    func frames() throws {
        let json = #"""
            [{"id": 1, "action": {"type": "block"}, "condition": {"urlFilter": "x", "resourceTypes": ["main_frame"]}},
             {"id": 2, "action": {"type": "allowAllRequests"}, "condition": {"requestDomains": ["safe.test"], "resourceTypes": ["main_frame"]}}]
            """#
        let (list, _) = try rules(json)
        let first = try #require(list.first?["trigger"] as? [String: Any])
        #expect(first["resource-type"] as? [String] == ["document"])
        #expect(first["load-context"] as? [String] == ["top-frame"])
        let allow = try #require(list.last)
        #expect((allow["trigger"] as? [String: Any])?["if-domain"] as? [String] == ["*safe.test"])
        #expect((allow["action"] as? [String: Any])?["type"] as? String == "ignore-previous-rules")
    }

    @Test(
        "Redirects and header rules are skipped with a reason: WebKit compiles them in such a list but never applies them"
    )
    func redirects() throws {
        let json = #"""
            [{"id": 1, "action": {"type": "redirect", "redirect": {"extensionPath": "/empty.js"}}, "condition": {"urlFilter": "a.js"}},
             {"id": 2, "action": {"type": "modifyHeaders", "requestHeaders": [{"header": "X", "operation": "set", "value": "1"}]}},
             {"id": 3, "action": {"type": "block"}, "condition": {"urlFilter": "b"}}]
            """#
        let (_, conversion) = try rules(json)
        #expect(conversion.converted == 1)
        #expect(
            conversion.skipped == [
                .init(id: 1, reason: "redirect is not applied by WebKit here"),
                .init(id: 2, reason: "modifyHeaders is not applied by WebKit here"),
            ])
    }

    @Test("What WebKit cannot express is skipped with a reason, and the rest still converts")
    func unsupported() throws {
        let json = #"""
            [{"id": 1, "action": {"type": "block"}, "condition": {"urlFilter": "a", "requestMethods": ["post"]}},
             {"id": 2, "action": {"type": "block"}, "condition": {"urlFilter": "a", "tabIds": [3]}},
             {"id": 3, "action": {"type": "block"}, "condition": {"regexFilter": "^https://(a|b)\\.test/"}},
             {"id": 4, "action": {"type": "block"}, "condition": {"regexFilter": "^https://[ab]+\\.test/x?$"}},
             {"id": 5, "action": {"type": "jump"}},
             {"action": {"type": "block"}}]
            """#
        let (_, conversion) = try rules(json)
        #expect(conversion.converted == 1)
        #expect(
            conversion.skipped.map(\.reason) == [
                "requestMethods is not supported", "tabIds is not supported",
                "regexFilter: alternation (|) is not supported", "unknown action jump", "no valid id",
            ])
    }

    @Test("The regex check refuses what WebKit's url-filter cannot run")
    func regexCheck() {
        #expect(DeclarativeNetRequest.regexProblem(#"^https?://[^/]+\.test/ads?/.*\.js$"#) == nil)
        #expect(DeclarativeNetRequest.regexProblem(#"\d+"#) != nil)
        #expect(DeclarativeNetRequest.regexProblem("a{2}") != nil)
        #expect(DeclarativeNetRequest.regexProblem("(?:a)") != nil)
        #expect(DeclarativeNetRequest.regexProblem("a$b") != nil)
        #expect(DeclarativeNetRequest.regexProblem("[a|b]") == nil)
        #expect(DeclarativeNetRequest.regexProblem("[ab") != nil)
    }

    @Test("Dynamic rules: removals first, then additions; a duplicate id or too many refuses the whole update")
    func dynamic() throws {
        let existing: [[String: Any]] = [
            ["id": 1, "action": ["type": "block"]], ["id": 2, "action": ["type": "block"]],
        ]
        let updated = try DeclarativeNetRequest.update(
            existing, add: [["id": 2, "action": ["type": "allow"]]], removeIds: [2]
        ).get()
        #expect(updated.compactMap { ($0["id"] as? NSNumber)?.intValue } == [1, 2])
        let duplicate = DeclarativeNetRequest.update(
            existing, add: [["id": 1, "action": ["type": "block"]]], removeIds: [])
        guard case .failure(let error) = duplicate else {
            Issue.record("a duplicate id was accepted")
            return
        }
        #expect(error.message == "Rule with id 1 does not have a unique ID.")
        let many = (1...DeclarativeNetRequest.maxDynamicRules + 1).map {
            ["id": $0, "action": ["type": "block"]] as [String: Any]
        }
        #expect((try? DeclarativeNetRequest.update([], add: many, removeIds: []).get()) == nil)
    }

    @Test("Rulesets on: the manifest's, changed by updateEnabledRulesets")
    func rulesets() {
        let sets = [
            DeclarativeNetRequest.Ruleset(id: "a", path: "a.json", enabled: true),
            DeclarativeNetRequest.Ruleset(id: "b", path: "b.json", enabled: false),
        ]
        #expect(DeclarativeNetRequest.enabledRulesets(sets, enabled: [], disabled: []) == ["a"])
        #expect(DeclarativeNetRequest.enabledRulesets(sets, enabled: ["b"], disabled: ["a"]) == ["b"])
    }

    @Test("The manifest names the rulesets, the popup and the options page")
    func manifest() throws {
        let json = #"""
            {"manifest_version": 3, "name": "N", "version": "1", "action": {"default_popup": "/popup.html"},
             "options_ui": {"page": "options.html"}, "permissions": ["declarativeNetRequest", "declarativeNetRequestFeedback"],
             "declarative_net_request": {"rule_resources": [{"id": "r1", "enabled": true, "path": "rules/r1.json"}, {"id": "r2", "path": "r2.json"}]}}
            """#
        let manifest = try ExtensionManifest.parse(Data(json.utf8)).get()
        #expect(manifest.popupPage == "popup.html")
        #expect(manifest.optionsPage == "options.html")
        #expect(
            manifest.rulesets == [
                .init(id: "r1", path: "rules/r1.json", enabled: true), .init(id: "r2", path: "r2.json", enabled: false),
            ])
        let support = Dictionary(uniqueKeysWithValues: manifest.permissionSupport.map { ($0.permission, $0.support) })
        #expect(support == ["declarativeNetRequest": .works, "declarativeNetRequestFeedback": .missing])
        #expect(ExtensionManifest.missingNamespaces(in: "chrome.declarativeNetRequest.updateDynamicRules({})").isEmpty)
        let v2 = try ExtensionManifest.parse(
            Data(
                #"{"manifest_version": 2, "name": "N", "version": "1", "browser_action": {"default_popup": "p.html"}, "options_page": "o.html"}"#
                    .utf8)
        ).get()
        #expect(v2.popupPage == "p.html")
        #expect(v2.optionsPage == "o.html")
    }
}

/// declarativeNetRequest past WebKit's rule limit: the exceptions must survive, or the blocks kept
/// break the sites the extension means to let through.
@Suite struct NetworkRuleLimitTests {
    @Test("Past the WebKit rule limit, a late allow rule is kept and a block that would pass the limit is skipped")
    func exceptionsKept() throws {
        let domains = (0..<(DeclarativeNetRequest.maxWebKitRules / 2)).map { "d\($0).test" }
        let rules: [[String: Any]] = [
            [
                "id": 1, "action": ["type": "block"],
                "condition": ["requestDomains": domains, "resourceTypes": ["script"]],
            ],
            [
                "id": 2, "action": ["type": "block"],
                "condition": ["requestDomains": domains, "resourceTypes": ["script"]],
            ],
            ["id": 3, "action": ["type": "block"], "condition": ["urlFilter": "late", "resourceTypes": ["script"]]],
            ["id": 4, "action": ["type": "allow"], "condition": ["urlFilter": "keep", "resourceTypes": ["script"]]],
        ]
        let conversion = DeclarativeNetRequest.convert(rules)
        // WebKit refuses a whole list past its limit, so no rule may push it over; the small block
        // after the big one still fits.
        #expect(conversion.skipped.map(\.id) == [2])
        #expect(conversion.skipped.first?.reason == "too many rules")
        #expect(conversion.converted == 3)
        let list = try #require(
            conversion.json.flatMap { try JSONSerialization.jsonObject(with: Data($0.utf8)) as? [Any] })
        #expect(list.count <= DeclarativeNetRequest.maxWebKitRules)
    }
}

/// Ports and the background-only APIs in the chrome.* layer, run in JavaScriptCore with a stand-in for
/// the app's handler.
@Suite struct ExtensionPortShimTests {
    private final class Posted: @unchecked Sendable {
        var messages: [[String: Any]] = []
    }

    private func shim(background: Bool, page: Bool = false) throws -> (JSContext, Posted) {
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
                    isBackground: background, isFirefoxBuild: false, isPrivateTab: false, isExtensionPage: page)))
        return (context, posted)
    }

    @Test("connect posts the port's id and name; messages arrive on its onMessage and leave with its id")
    func opener() throws {
        let (context, posted) = try shim(background: false)
        context.evaluateScript(
            """
            var port = chrome.runtime.connect({ name: 'tab' });
            window.got = [];
            port.onMessage.addListener(function (m, p) { window.got.push(m.n + ':' + (p === port)); });
            port.postMessage({ n: 1 });
            """)
        let connect = try #require(posted.messages.first { $0["op"] as? String == "connect" })
        let id = try #require(connect["port"] as? String)
        #expect(connect["name"] as? String == "tab")
        let sent = try #require(posted.messages.first { $0["op"] as? String == "portMessage" })
        #expect(sent["port"] as? String == id)
        #expect(sent["text"] as? String == #"{"n":1}"#)
        context.evaluateScript(
            ExtensionRuntime.deliver("r", kind: "portMessage", id: 0, payload: ["port": id, "text": #"{"n":2}"#]))
        #expect(context.evaluateScript("window.got.join()").toString() == "2:true")
    }

    @Test(
        "A port closed from the other side fires onDisconnect, with lastError for a missing receiver, and refuses posts"
    )
    func disconnected() throws {
        let (context, posted) = try shim(background: false)
        context.evaluateScript(
            """
            var port = chrome.runtime.connect();
            port.onDisconnect.addListener(function () { window.err = chrome.runtime.lastError && chrome.runtime.lastError.message; });
            """)
        let id = try #require(posted.messages.first { $0["op"] as? String == "connect" }?["port"] as? String)
        context.evaluateScript(
            ExtensionRuntime.deliver(
                "r", kind: "portDisconnect", id: 0,
                payload: ["port": id, "error": "Could not establish connection. Receiving end does not exist."]))
        #expect(
            context.objectForKeyedSubscript("err").toString()
                == "Could not establish connection. Receiving end does not exist.")
        #expect(context.evaluateScript("chrome.runtime.lastError === undefined").toBool())
        #expect(
            context.evaluateScript("try { port.postMessage(1); 'sent' } catch (e) { e.message }").toString()
                == "Attempting to use a disconnected port object")
    }

    @Test("The background gets onConnect with a port that answers on the same id; with no listener the port is refused")
    func receiver() throws {
        let (context, posted) = try shim(background: true)
        context.evaluateScript(
            ExtensionRuntime.deliver(
                "r", kind: "connect", id: 0, payload: ["port": "f-1", "name": "x", "sender": ["frameId": 0]]))
        #expect(
            posted.messages.contains { $0["op"] as? String == "portDisconnect" && $0["noListener"] as? Bool == true })
        context.evaluateScript(
            """
            chrome.runtime.onConnect.addListener(function (port) {
              window.name = port.name + '/' + port.sender.frameId;
              port.onMessage.addListener(function (m) { port.postMessage({ echo: m }); port.disconnect(); });
            });
            """)
        context.evaluateScript(
            ExtensionRuntime.deliver(
                "r", kind: "connect", id: 0, payload: ["port": "f-2", "name": "x", "sender": ["frameId": 0]]))
        context.evaluateScript(
            ExtensionRuntime.deliver("r", kind: "portMessage", id: 0, payload: ["port": "f-2", "text": "5"]))
        #expect(context.objectForKeyedSubscript("name").toString() == "x/0")
        let answers = posted.messages.filter { $0["port"] as? String == "f-2" }.map { "\($0["op"]!)" }
        #expect(answers == ["portMessage", "portDisconnect"])
    }

    @Test("A list getter of a namespace that does nothing answers an empty list, which Dark Reader's popup maps over")
    func emptyLists() throws {
        let (page, _) = try shim(background: false, page: true)
        page.evaluateScript(
            "chrome.fontSettings.getFontList(function (list) { window.fonts = list.map(function (f) { return f.fontId; }).length; });"
        )
        page.evaluateScript("timers.forEach(function (f) { f(); });")
        #expect(page.objectForKeyedSubscript("fonts").toInt32() == 0)
    }

    @Test("The background and extension pages get tabs.connect and declarativeNetRequest; content scripts do not")
    func privileged() throws {
        let (background, posted) = try shim(background: true)
        background.evaluateScript("chrome.tabs.connect(4, { name: 'n', frameId: 2 });")
        let connect = try #require(posted.messages.first { $0["op"] as? String == "connect" })
        #expect(connect["tabId"] as? Int == 4)
        #expect(connect["frameId"] as? Int == 2)
        background.evaluateScript(
            "chrome.declarativeNetRequest.updateDynamicRules({ addRules: [{ id: 1 }], removeRuleIds: [3] });")
        let update = try #require(posted.messages.first { $0["op"] as? String == "dnr" })
        #expect(update["action"] as? String == "updateDynamic")
        #expect(update["rules"] as? String == #"[{"id":1}]"#)
        let (page, _) = try shim(background: false, page: true)
        #expect(
            page.evaluateScript("typeof chrome.tabs.query + typeof chrome.declarativeNetRequest.getDynamicRules")
                .toString() == "functionfunction")
        let (content, _) = try shim(background: false)
        #expect(
            content.evaluateScript(
                "try { chrome.declarativeNetRequest.getDynamicRules(); 'no' } catch (e) { e.message }"
            ).toString()
                == "declarativeNetRequest.getDynamicRules is not supported by this browser")
        content.evaluateScript(
            "chrome.runtime.openOptionsPage(function () { window.err = chrome.runtime.lastError.message; });")
        content.evaluateScript("timers.forEach(function (f) { f(); });")
        // The promise settles in a microtask; JavaScriptCore runs those before evaluateScript returns.
        #expect(
            content.objectForKeyedSubscript("err").toString()
                == "runtime.openOptionsPage is not supported in content scripts")
    }
}
