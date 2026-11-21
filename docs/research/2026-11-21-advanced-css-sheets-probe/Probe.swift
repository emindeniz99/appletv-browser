// Throwaway measuring probe for docs/bugs/2026-11-16-page-sees-advanced-css.md. Not part of the app.
// A one-file tvOS app that loads WebKit at run time, as the browser does, and puts the block
// lists' CSS into a WKWebView as WebKit user style sheets (`_WKUserStyleSheet`) in the ways the
// fix compared, against the test server's /advanced-css pages. Every result is one log line.
// -server http://127.0.0.1:<port> picks the test server; -exp picks the experiment:
//   parse    malformed rules joined in one sheet, and each rule in a sheet of its own
//   level    the author level against the user level: the page's inline !important, a page rule
//            with an id, and the rule guard's way of measuring a hidden element
//   cost     N rules (10, 100, 1000, 5000) as one sheet and as N sheets: time to add, time until
//            the page has them, and the time to remove all and add again (a change)
//   patterns path patterns, a query, and what pushState does to a path pattern and a host pattern
//            once another sheet changes
//   nav      two hosts' sheets on one view: a cross-site commit, back (back-forward cache), and
//            the sheets replaced while the page waits in the back-forward cache
//   remove   one sheet taken out alone (`_removeUserStyleSheet:`) among others with no address
//            (baseURL nil): patterned ones (no web view, as the app's site rules, Dark Pages and
//            the lists' CSS) and ones made for the web view (as an extension's insertCSS)
//   loads    whether a rule can make the page load something: @import, image-set() with a string,
//            url( written with an escape
// Build: build.sh <simulator-udid>; run: run.sh <simulator-udid> <experiment> <seconds>.
import Darwin
import ObjectiveC
import UIKit

let t0 = Date()
func log(_ s: String) {
    print(String(format: "[%7.3f] ", Date().timeIntervalSince(t0)) + s)
    fflush(stdout)
}

func arg(_ name: String) -> String? { UserDefaults.standard.string(forKey: name) }

@objc protocol PWebView {
    @objc(initWithFrame:configuration:) init(frame: CGRect, configuration: AnyObject)
    @objc(loadRequest:) func load(_ request: URLRequest) -> AnyObject?
    @objc(goBack) func goBack() -> AnyObject?
    @objc(isLoading) var isLoading: Bool { get }
    @objc(URL) var url: URL? { get }
    @objc(evaluateJavaScript:completionHandler:)
    func evaluateJavaScript(_ script: String, completionHandler: ((Any?, (any Error)?) -> Void)?)
}
@objc protocol PStyleSheet {
    // swift-format-ignore
    @objc(initWithSource:forWKWebView:forMainFrameOnly:includeMatchPatternStrings:excludeMatchPatternStrings:baseURL:level:contentWorld:)
    init(
        source: String, webView: AnyObject?, forMainFrameOnly: Bool, includeMatchPatternStrings: [String]?,
        excludeMatchPatternStrings: [String]?, baseURL: URL?, level: Int, contentWorld: AnyObject?)
}
@objc protocol PController {
    @objc(_addUserStyleSheet:) func addUserStyleSheet(_ sheet: AnyObject)
    @objc(_removeAllUserStyleSheets) func removeAllUserStyleSheets()
    @objc(_removeUserStyleSheet:) optional func removeUserStyleSheet(_ sheet: AnyObject)
}

let webKit = dlopen("/System/Library/Frameworks/WebKit.framework/WebKit", RTLD_NOW)

func adopt<T>(_ name: String, _ proto: Protocol, as: T.Type) -> T {
    let cls: AnyClass = NSClassFromString(name)!
    class_addProtocol(cls, proto)
    return cls as! T
}

@MainActor
final class Probe {
    let server = arg("server") ?? "http://127.0.0.1:8391"
    var otherServer: String { server.replacingOccurrences(of: "127.0.0.1", with: "localhost") }
    let view: UIView
    var webView: PWebView!
    var controller: PController!
    let sheetType = adopt("_WKUserStyleSheet", PStyleSheet.self, as: PStyleSheet.Type.self)

    init(view: UIView) {
        self.view = view
        makeWebView()
    }

    func makeWebView() {
        (webView as? UIView)?.removeFromSuperview()
        let configuration = (NSClassFromString("WKWebViewConfiguration") as! NSObject.Type).init()
        let controller = configuration.value(forKey: "userContentController") as AnyObject
        class_addProtocol(object_getClass(controller)!, PController.self)
        self.controller = controller as? PController
        let webViewType = adopt("WKWebView", PWebView.self, as: PWebView.Type.self)
        webView = webViewType.init(frame: CGRect(x: 60, y: 60, width: 1800, height: 960), configuration: configuration)
        view.addSubview(webView as! UIView)
    }

    func sheet(_ source: String, _ patterns: [String], level: Int = 1) -> AnyObject {
        sheetType.init(
            source: source, webView: nil, forMainFrameOnly: true, includeMatchPatternStrings: patterns,
            excludeMatchPatternStrings: nil, baseURL: nil, level: level, contentWorld: nil) as AnyObject
    }

    /// A sheet made for this web view (`forWKWebView:`), as an extension's `insertCSS` is.
    func boundSheet(_ source: String, baseURL: URL?) -> AnyObject {
        sheetType.init(
            source: source, webView: webView as AnyObject, forMainFrameOnly: true, includeMatchPatternStrings: nil,
            excludeMatchPatternStrings: nil, baseURL: baseURL, level: 1, contentWorld: nil) as AnyObject
    }

    func remove() async {
        let page = server + "/advanced-css/a"
        let names = ["site", "ok1", "ok2", "ok3", "ok4"]
        func hide(_ name: String) -> String { ".wb-adv-\(name) { display: none !important; }" }
        let host = ["*://127.0.0.1/*"]
        // Three patterned sheets, no address: the middle one goes alone.
        await open(page)
        let a = sheet(hide("site"), host), b = sheet(hide("ok1"), host), c = sheet(hide("ok2"), host)
        for s in [a, b, c] { controller.addUserStyleSheet(s) }
        await sleep(0.3)
        log("remove patterned, before: \(await looks(names))")
        controller.removeUserStyleSheet?(b)
        await sleep(0.3)
        log("remove patterned ok1 alone: \(await looks(names))")
        controller.removeAllUserStyleSheets()
        // Patterned and web-view sheets, all without an address.
        makeWebView()
        await open(page)
        let pa = sheet(hide("site"), host), pc = sheet(hide("ok2"), host)
        controller.addUserStyleSheet(pa)
        controller.addUserStyleSheet(pc)
        let d = boundSheet(hide("ok3"), baseURL: nil), e = boundSheet(hide("ok4"), baseURL: nil)
        controller.addUserStyleSheet(d)
        controller.addUserStyleSheet(e)
        await sleep(0.3)
        log("remove mixed, before: \(await looks(names))")
        controller.removeUserStyleSheet?(pa)
        await sleep(0.3)
        log("remove mixed, patterned site alone: \(await looks(names))")
        controller.removeUserStyleSheet?(d)
        await sleep(0.3)
        log("remove mixed, web-view ok3 alone: \(await looks(names))")
        controller.removeAllUserStyleSheets()
        // Web-view sheets with addresses of their own, beside a patterned one.
        makeWebView()
        await open(page)
        let p = sheet(hide("site"), host)
        let f = boundSheet(hide("ok3"), baseURL: URL(string: "wbext://probe/a.css#wb-css-1"))
        let g = boundSheet(hide("ok4"), baseURL: URL(string: "wbext://probe/a.css#wb-css-2"))
        for s in [p, f, g] { controller.addUserStyleSheet(s) }
        await sleep(0.3)
        log("remove addressed, before: \(await looks(names))")
        controller.removeUserStyleSheet?(f)
        await sleep(0.3)
        log("remove addressed, web-view ok3 alone: \(await looks(names))")
        controller.removeUserStyleSheet?(p)
        await sleep(0.3)
        log("remove addressed, patterned site alone: \(await looks(names))")
        controller.removeAllUserStyleSheets()
    }

    func eval(_ script: String) async -> String {
        await withCheckedContinuation { continuation in
            webView.evaluateJavaScript(script) { result, error in
                continuation.resume(returning: error.map { "error: \($0)" } ?? "\(result ?? "nil")")
            }
        }
    }

    func sleep(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }

    /// Loads `url` and waits until it is loaded and its document is the one asked for.
    func open(_ url: String) async {
        _ = webView.load(URLRequest(url: URL(string: url)!))
        await settle(on: url)
    }

    func settle(on url: String) async {
        for _ in 0..<200 {
            await sleep(0.05)
            if !webView.isLoading, webView.url?.absoluteString == url, await eval("document.readyState") == "complete" {
                return
            }
        }
        log("  (timed out waiting for \(url); at \(webView.url?.absoluteString ?? "-"))")
    }

    /// The computed display of each probe of /advanced-css, as one line.
    func looks(_ names: [String]) async -> String {
        let list = names.map { "'\($0)'" }.joined(separator: ",")
        return await eval(
            "[\(list)].map(function(n){var e=document.getElementById(n);return n+'='+(e?getComputedStyle(e).display:'-');}).join(' ')"
        )
    }

    static let allProbes = ["site", "other", "path", "ok1", "ok2", "ok3", "ok4", "open", "paren", "comment", "forced"]

    // MARK: Experiments

    func parse() async {
        let rules = [
            ".wb-adv-ok1 { display: none !important; }",
            ".wb-adv-open { display: none !important; .wb-adv-x { }",
            ".wb-adv-ok2 { display: none !important; }",
            ".wb-adv-paren:not(.x { display: none !important; }",
            ".wb-adv-ok3 { display: none !important; }",
            ".wb-adv-comment /* { display: none !important; }",
            ".wb-adv-ok4 { display: none !important; }",
        ]
        let page = server + "/advanced-css/a"
        let patterns = ["*://127.0.0.1/*"]
        let names = ["ok1", "open", "ok2", "paren", "ok3", "comment", "ok4"]
        await open(page)
        controller.addUserStyleSheet(sheet(rules.joined(separator: "\n"), patterns))
        await sleep(0.3)
        log("parse joined in one sheet: \(await looks(names))")
        controller.removeAllUserStyleSheets()
        for rule in rules { controller.addUserStyleSheet(sheet(rule, patterns)) }
        await sleep(0.3)
        log("parse one sheet per rule: \(await looks(names))")
        controller.removeAllUserStyleSheets()
        // Other ways a rule can leave something open or end early.
        let more: [(String, String)] = [
            ("string", #".wb-adv-ok1[title="x] { display: none !important; }"#),
            ("stray close", ".wb-adv-open } .wb-adv-paren { display: none !important; }"),
            ("bracket", ".wb-adv-ok1[title { display: none !important; }"),
            ("escape", #".wb-adv-ok1\{ { display: none !important; }"#),
        ]
        for (name, bad) in more {
            controller.removeAllUserStyleSheets()
            controller.addUserStyleSheet(sheet(bad + "\n.wb-adv-ok4 { display: none !important; }", patterns))
            await sleep(0.3)
            log("parse \(name) then ok4, one sheet: \(await looks(["ok1", "open", "paren", "ok4"]))")
        }
        controller.removeAllUserStyleSheets()
    }

    func level() async {
        let page = server + "/advanced-css/a"
        await open(page)
        // The page's own rule with an id, more specific than the lists' class selector.
        _ = await eval(
            "var s=document.createElement('style');s.textContent='#ok1{display:block !important}';document.head.appendChild(s);1")
        for (name, level) in [("author", 1), ("user", 0)] {
            controller.removeAllUserStyleSheets()
            controller.addUserStyleSheet(
                sheet(
                    ".wb-adv-forced, .wb-adv-ok1, .wb-adv-ok2 { display: none !important; }", ["*://127.0.0.1/*"],
                    level: level))
            await sleep(0.3)
            // The rule guard's measurement: an inline display: block !important for one layout.
            let guardSees = await eval(
                "var e=document.getElementById('ok2');e.style.setProperty('display','block','important');"
                    + "var h=e.getBoundingClientRect().height;e.style.removeProperty('display');h")
            log(
                "level \(name): \(await looks(["forced", "ok1", "ok2"])) (forced: inline !important; ok1: the page's "
                    + "#ok1 !important; ok2: none) guard measures ok2 at \(guardSees) px")
        }
        controller.removeAllUserStyleSheets()
    }

    func cost() async {
        let page = server + "/advanced-css/a"
        await open(page)
        _ = await eval("1")
        for count in [10, 100, 1000, 5000] {
            let rules = (0..<count).map { ".wb-cost-\($0) { display: none !important; }" }
            _ = await eval(
                "var d=document.createElement('div');d.id='cost';d.className='wb-cost-\(count - 1)';d.textContent='c';document.body.appendChild(d);1"
            )
            for (name, sheets) in [("one sheet", [rules.joined(separator: "\n")]), ("a sheet per rule", rules)] {
                controller.removeAllUserStyleSheets()
                await sleep(0.2)
                let objects = sheets.map { sheet($0, ["*://127.0.0.1/*"]) }
                let start = Date()
                for object in objects { controller.addUserStyleSheet(object) }
                let added = Date().timeIntervalSince(start)
                var applied = -1.0
                for _ in 0..<400 {
                    if await eval("getComputedStyle(document.getElementById('cost')).display") == "none" {
                        applied = Date().timeIntervalSince(start)
                        break
                    }
                    await sleep(0.005)
                }
                // A change: every sheet goes and comes back, as BrowserWebView.applyStyleSheets does.
                let again = Date()
                controller.removeAllUserStyleSheets()
                for object in sheets.map({ sheet($0, ["*://127.0.0.1/*"]) }) { controller.addUserStyleSheet(object) }
                let readded = Date().timeIntervalSince(again)
                var reapplied = -1.0
                for _ in 0..<400 {
                    if await eval("document.body.offsetHeight; getComputedStyle(document.getElementById('cost')).display")
                        == "none"
                    {
                        reapplied = Date().timeIntervalSince(again)
                        break
                    }
                    await sleep(0.005)
                }
                log(
                    String(
                        format: "cost %5d rules, %@: added in %.1f ms, applied after %.1f ms; removed and added again in %.1f ms, applied after %.1f ms",
                        count, name, added * 1000, applied * 1000, readded * 1000, reapplied * 1000))
            }
            _ = await eval("document.getElementById('cost').remove();1")
        }
        controller.removeAllUserStyleSheets()
    }

    func patterns() async {
        let rule = ".wb-adv-path { display: none !important; }"
        let cases = [
            "*://127.0.0.1/advanced-css/a", "*://127.0.0.1/advanced-css/a*", "*://127.0.0.1/advanced-css/*",
            "*://127.0.0.1/*",
        ]
        for url in [server + "/advanced-css/a", server + "/advanced-css/a?x=1", server + "/advanced-css/b"] {
            await open(url)
            var line: [String] = []
            for pattern in cases {
                controller.removeAllUserStyleSheets()
                controller.addUserStyleSheet(sheet(rule, [pattern]))
                await sleep(0.25)
                line.append("\(pattern) → \(await eval("getComputedStyle(document.getElementById('path')).display"))")
            }
            log("patterns on \(url.replacingOccurrences(of: server, with: "")): " + line.joined(separator: ", "))
        }
        // pushState to another path, then any change of the view's sheets (here: one for another host).
        for pattern in ["*://127.0.0.1/advanced-css/a", "*://127.0.0.1/*"] {
            await open(server + "/advanced-css/a")
            controller.removeAllUserStyleSheets()
            let kept = sheet(rule, [pattern])
            controller.addUserStyleSheet(kept)
            await sleep(0.25)
            let before = await eval("getComputedStyle(document.getElementById('path')).display")
            _ = await eval("history.pushState(null,'','/advanced-css/b');1")
            await sleep(0.25)
            let pushed = await eval("getComputedStyle(document.getElementById('path')).display")
            controller.removeAllUserStyleSheets()
            controller.addUserStyleSheet(kept)
            controller.addUserStyleSheet(sheet(".x{}", ["*://localhost/*"]))
            await sleep(0.25)
            let changed = await eval("document.body.offsetHeight; getComputedStyle(document.getElementById('path')).display")
            log("pushState with \(pattern): \(before) before, \(pushed) after pushState, \(changed) after a change of the sheets")
        }
        controller.removeAllUserStyleSheets()
    }

    func nav() async {
        let a = server + "/advanced-css/a"
        let b = otherServer + "/advanced-css/b"
        func sheets() {
            controller.removeAllUserStyleSheets()
            controller.addUserStyleSheet(sheet(".wb-adv-site { display: none !important; }", ["*://127.0.0.1/*"]))
            controller.addUserStyleSheet(sheet(".wb-adv-other { display: none !important; }", ["*://localhost/*"]))
        }
        for variant in ["kept", "replaced while away", "dropped while away, back with a new one"] {
            makeWebView()
            sheets()
            await open(a)
            _ = await eval(
                "window.__mark=1;addEventListener('pageshow',function(e){window.__persisted=e.persisted;});1")
            log("nav [\(variant)] a: \(await looks(["site", "other"]))")
            await open(b)
            log("nav [\(variant)] b (cross-site): \(await looks(["site", "other"]))")
            if variant == "replaced while away" { sheets() }
            if variant.hasPrefix("dropped") {
                controller.removeAllUserStyleSheets()
                controller.addUserStyleSheet(sheet(".wb-adv-other { display: none !important; }", ["*://localhost/*"]))
                await sleep(0.3)
            }
            _ = webView.goBack()
            if variant.hasPrefix("dropped") { sheets() }
            await settle(on: a)
            await sleep(0.3)
            let cached = await eval("window.__mark === 1 ? 'from the back-forward cache' : 'loaded again'")
            log("nav [\(variant)] back on a (\(cached), persisted \(await eval("String(window.__persisted)"))): \(await looks(["site", "other"]))")
        }
        controller.removeAllUserStyleSheets()
    }

    func loads() async {
        let page = server + "/advanced-css/a"
        await open(page)
        let beacon = server + "/beacon?probe-"
        let sources = [
            "@import \"\(beacon)import\";\n.wb-adv-ok1 { display: none !important; }",
            ".wb-adv-ok2 { background-image: image-set(\"\(beacon)image-set\" 1x) !important; }",
            ".wb-adv-ok3 { background-image: -webkit-image-set(\"\(beacon)webkit-image-set\" 1x) !important; }",
            // `url(` written with an escape: the converter looks for the text "url(".
            ".wb-adv-ok4 { background-image: u\\72l(\"\(beacon)escaped-url\") !important; }",
        ]
        for source in sources {
            controller.removeAllUserStyleSheets()
            controller.addUserStyleSheet(sheet(source, ["*://127.0.0.1/*"]))
            await sleep(1)
            log("loads: \(source.prefix(40))… applied: \(await looks(["ok1", "ok2", "ok3", "ok4"]))")
        }
        log("loads: see the test server's log for /beacon?probe- lines")
        controller.removeAllUserStyleSheets()
    }
}

@main
final class App: UIResponder, UIApplicationDelegate {
    func application(
        _ application: UIApplication, configurationForConnecting session: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = Scene.self
        return configuration
    }
}

final class Scene: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    var probe: Probe?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        log("WebKit loaded: \(webKit != nil)")
        let window = UIWindow(windowScene: scene as! UIWindowScene)
        let root = UIViewController()
        window.rootViewController = root
        window.makeKeyAndVisible()
        self.window = window
        let probe = Probe(view: root.view)
        self.probe = probe
        log(
            "controller answers _removeUserStyleSheet: \((probe.controller as AnyObject).responds(to: NSSelectorFromString("_removeUserStyleSheet:")))"
        )
        Task { @MainActor in
            switch arg("exp") ?? "" {
            case "parse": await probe.parse()
            case "level": await probe.level()
            case "cost": await probe.cost()
            case "patterns": await probe.patterns()
            case "nav": await probe.nav()
            case "loads": await probe.loads()
            case "remove": await probe.remove()
            default: log("no -exp")
            }
            log("done")
        }
    }
}
