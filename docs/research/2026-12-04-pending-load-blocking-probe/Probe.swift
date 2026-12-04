// Throwaway measuring probe for docs/bugs/2026-12-04-pending-load-reaches-old-page.md. Not part of
// the app. A one-file tvOS app that loads WebKit at run time, as the browser does, compiles one
// content rule list that blocks /pending-blocking/target, and opens the test server's
// /pending-blocking page, which starts a slow load of the server's other name and, while it waits,
// asks the blocked address by an image, a fetch and a new frame. Blocking is on for 127.0.0.1 and
// off for localhost. Every result is a log line; the requests that got through are in the test
// server's /pending-blocking/state.
//
// -server http://127.0.0.1:<port> picks the test server; -mode picks how blocking follows a site:
//   attach   as the app before the fix: the list is added or removed as each main-frame
//            navigation is decided (the engine's `blockingPage`)
//   policy   the list stays on the web view, and each main-frame navigation's
//            WKWebpagePreferences says whether lists apply to it
//            (`_setContentRuleListsEnabled:exceptions:`, WKWebpagePreferencesPrivate.h)
// -exp picks the pages:
//   old      a page of 127.0.0.1 (on) starts a load of localhost (off)
//   reverse  a page of localhost (off) starts a load of 127.0.0.1 (on)
//   main     a page of 127.0.0.1 (on) loads the blocked address of localhost (off) as a document
//   back     old, then Back to the first page, which asks again from the back-forward cache
//   cost     what a list costs a page whose site has blocking off: 30,000 rules compiled, then
//            /pending-blocking/many (500 images) on localhost loaded 7 times, each load's time
//            to its load event; `attach` leaves the list off the view for that site, `policy`
//            keeps it on and turns it off for the document
//   coston   the same on 127.0.0.1, where blocking is on, as the baseline with the list in use
//   early    the first page starts the slow load while an image still holds its own load event:
//            does WebKit report the first page's finish while the second waits, and what is the
//            web view's URL then (BrowserTab.webViewDidFinishLoad reads it)
//   js       old, with JavaScript off for localhost: a subframe navigation takes JavaScript from
//            the page being loaded (`attach`, as the app before the fix) or from the committed page
//            (`policy`); the first page's new frame reports done=a-frame only with JavaScript on
//   urls     old, logging WKWebView's URL, its `_committedURL` and its title while the load waits,
//            after it commits, and after a pushState in the new page
//   ext      a page of localhost (off), ?to=none, with a second list ("an extension's") given as
//            an exception: the first list blocks from=a-fetch, the second from=a; the exception
//            should still block while the first is off
// Build: build.sh <simulator-udid>; run: run.sh <simulator-udid> <mode>-<exp> <seconds> <server>
// (the experiment name is split on "-").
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
    @objc(URL) var url: URL? { get }
    @objc(evaluateJavaScript:completionHandler:)
    func evaluateJavaScript(_ script: String, completionHandler: ((Any?, (any Error)?) -> Void)?)
}
@objc protocol PController {
    @objc(addContentRuleList:) func add(_ list: AnyObject)
    @objc(removeContentRuleList:) func remove(_ list: AnyObject)
}
@objc protocol PStore {
    @objc(defaultStore) static func defaultStore() -> PStore
    @objc(compileContentRuleListForIdentifier:encodedContentRuleList:completionHandler:)
    func compile(_ identifier: String, encoded: String, completion: @escaping (AnyObject?, NSError?) -> Void)
}
@objc protocol PPreferences {
    @objc(_setContentRuleListsEnabled:exceptions:) func setRuleListsEnabled(_ enabled: Bool, exceptions: NSSet)
}

let webKit = dlopen("/System/Library/Frameworks/WebKit.framework/WebKit", RTLD_NOW)

func adopt<T>(_ name: String, _ proto: Protocol, as: T.Type) -> T {
    let cls: AnyClass = NSClassFromString(name)!
    class_addProtocol(cls, proto)
    return cls as! T
}

let rules = #"[{"trigger":{"url-filter":"pending-blocking/target"},"action":{"type":"block"}}]"#

/// Blocking is off for this host.
func isOff(_ url: URL?) -> Bool { url?.host == "localhost" }

@MainActor
final class Navigation: NSObject {
    let mode: String
    weak var probe: Probe?
    var exp: String { probe?.exp ?? "" }
    var pendingMain: URL?
    var committedMain: URL?
    init(mode: String) { self.mode = mode }

    @objc(webView:decidePolicyForNavigationAction:preferences:decisionHandler:)
    func decide(
        _ webView: AnyObject, action: NSObject, preferences: NSObject,
        decisionHandler: @escaping (Int, AnyObject) -> Void
    ) {
        let request = action.value(forKey: "request") as? URLRequest
        let frame = action.value(forKey: "targetFrame") as? NSObject
        let isMain = (frame?.value(forKey: "mainFrame") as? Bool) ?? false
        let url = request?.url
        if probe?.quiet != true { log("decide \(isMain ? "main" : "frame") \(url?.absoluteString ?? "-") off=\(isOff(url))") }
        if exp == "js" {
            // localhost's JavaScript is off. A subframe follows the page being loaded (`attach`) or
            // the committed one (`policy`).
            let page = isMain ? url : (mode == "attach" ? pendingMain : committedMain)
            preferences.setValue(page?.host != "localhost", forKey: "allowsContentJavaScript")
            if !isMain { log("frame JavaScript from \(page?.host ?? "-"): \(page?.host != "localhost")") }
        }
        if isMain { pendingMain = url }
        if isMain {
            switch mode {
            case "attach":
                if isOff(url) { probe?.detach() } else { probe?.attach() }
            case "policy":
                class_addProtocol(object_getClass(preferences)!, PPreferences.self)
                let exceptions: NSSet = probe?.exp == "ext" ? NSSet(object: "pending-probe-extension") : NSSet()
                (preferences as AnyObject as! PPreferences).setRuleListsEnabled(!isOff(url), exceptions: exceptions)
            default: break
            }
        }
        decisionHandler(1, preferences)
    }

    @objc(webView:didStartProvisionalNavigation:) func started(_ webView: AnyObject, navigation: AnyObject?) {
        if probe?.quiet == true { return }
        log("provisional \((webView as? PWebView)?.url?.absoluteString ?? "-")")
    }
    @objc(webView:didCommitNavigation:) func committed(_ webView: AnyObject, navigation: AnyObject?) {
        committedMain = (webView as? PWebView)?.url
        if probe?.quiet == true { return }
        log("commit \((webView as? PWebView)?.url?.absoluteString ?? "-")")
    }
    @objc(webView:didFailNavigation:withError:) func failed(_ webView: AnyObject, navigation: AnyObject?, error: NSError) {
        log("fail \(error.code) \((webView as? PWebView)?.url?.absoluteString ?? "-")")
    }
    @objc(webView:didFailProvisionalNavigation:withError:) func failedProvisional(_ webView: AnyObject, navigation: AnyObject?, error: NSError) {
        log("fail provisional \(error.code) \((webView as? PWebView)?.url?.absoluteString ?? "-")")
    }
    @objc(webView:didFinishNavigation:) func finished(_ webView: AnyObject, navigation: AnyObject?) {
        if probe?.quiet != true { log("finish \((webView as? PWebView)?.url?.absoluteString ?? "-")") }
        probe?.finished?()
        probe?.finished = nil
    }
}

@MainActor
final class Probe {
    let server = arg("server") ?? "http://127.0.0.1:8391"
    var other: String { server.replacingOccurrences(of: "127.0.0.1", with: "localhost") }
    let mode: String
    let exp: String
    let navigation: Navigation
    var webView: PWebView!
    var controller: PController!
    var list: AnyObject?
    var attached = false
    var quiet = false
    var finished: (() -> Void)?

    init(view: UIView) {
        let parts = (arg("exp") ?? "attach-old").split(separator: "-").map(String.init)
        mode = parts.first ?? "attach"
        exp = parts.count > 1 ? parts[1] : "old"
        navigation = Navigation(mode: mode)
        let configuration = (NSClassFromString("WKWebViewConfiguration") as! NSObject.Type).init()
        let controller = configuration.value(forKey: "userContentController") as AnyObject
        class_addProtocol(object_getClass(controller)!, PController.self)
        self.controller = controller as? PController
        let webViewType = adopt("WKWebView", PWebView.self, as: PWebView.Type.self)
        webView = webViewType.init(frame: CGRect(x: 60, y: 60, width: 1800, height: 960), configuration: configuration)
        (webView as! NSObject).setValue(navigation, forKey: "navigationDelegate")
        view.addSubview(webView as! UIView)
        navigation.probe = self
    }

    func attach() {
        guard let list, !attached else { return }
        controller.add(list)
        attached = true
        log("list attached")
    }

    func detach() {
        guard let list, attached else { return }
        controller.remove(list)
        attached = false
        log("list removed")
    }

    /// The probe's rule, and for the cost runs 30,000 rules that match nothing the page asks.
    var encodedRules: String {
        guard exp.hasPrefix("cost") else { return rules }
        let filler = (0..<30_000).map { #"{"trigger":{"url-filter":"ad\#($0)x\\.tracker\\.example/"},"action":{"type":"block"}}"# }
        return "[" + filler.joined(separator: ",") + "," + String(rules.dropFirst())
    }

    func compile() async {
        let store = adopt("WKContentRuleListStore", PStore.self, as: PStore.Type.self).defaultStore()
        list = await withCheckedContinuation { done in
            store.compile("pending-probe-\(exp)", encoded: encodedRules) { list, error in
                if let error { log("compile failed: \(error)") }
                done.resume(returning: list)
            }
        }
        log("compiled: \(list != nil)")
    }

    func sleep(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }

    func cost() async {
        let base = exp == "coston" ? server : other
        quiet = true
        var times: [Double] = []
        for round in 0..<7 {
            await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                finished = { done.resume() }
                _ = webView.load(URLRequest(url: URL(string: base + "/pending-blocking/many?n=500&r=\(round)")!))
            }
            let ms = await withCheckedContinuation { (done: CheckedContinuation<Double, Never>) in
                webView.evaluateJavaScript(
                    "(function(){var n=performance.getEntriesByType('navigation')[0];return n.loadEventEnd-n.startTime;})()"
                ) { value, _ in done.resume(returning: (value as? Double) ?? -1) }
            }
            if round > 0 { times.append(ms) }
            log("cost \(mode) \(exp) load \(round): \(String(format: "%.1f", ms)) ms")
        }
        let sorted = times.sorted()
        log("cost \(mode) \(exp): median \(String(format: "%.1f", sorted[sorted.count / 2])) ms over \(sorted.count) loads of 500 images, attached=\(attached)")
    }

    func ext() async {
        let store = adopt("WKContentRuleListStore", PStore.self, as: PStore.Type.self).defaultStore()
        func make(_ id: String, _ filter: String) async -> AnyObject? {
            await withCheckedContinuation { done in
                store.compile(id, encoded: #"[{"trigger":{"url-filter":"\#(filter)"},"action":{"type":"block"}}]"#) {
                    list, error in
                    if let error { log("compile failed: \(error)") }
                    done.resume(returning: list)
                }
            }
        }
        guard let lists = await make("pending-probe-lists", "pending-blocking/target\\\\?from=a-fetch"),
            let extensionList = await make("pending-probe-extension", "pending-blocking/target\\\\?from=a$")
        else { return }
        controller.add(lists)
        controller.add(extensionList)
        log("two lists attached")
        _ = webView.load(URLRequest(url: URL(string: other + "/pending-blocking?to=none")!))
        await sleep(5)
    }

    func run() async {
        if exp == "ext" {
            await ext()
            return
        }
        let started = Date()
        await compile()
        log("compile took \(String(format: "%.1f", Date().timeIntervalSince(started))) s")
        if exp.hasPrefix("cost") {
            if mode == "policy" { attach() }
            await cost()
            return
        }
        // `attach` adds the list as the first navigation is decided; `policy` keeps it on.
        if mode == "policy" { attach() }
        let start =
            switch exp {
            case "reverse": other + "/pending-blocking?s=6"
            case "main": server + "/pending-blocking?to=main"
            case "early": server + "/pending-blocking?s=6&early=1"
            default: server + "/pending-blocking?s=6"
            }
        log("open \(start)")
        _ = webView.load(URLRequest(url: URL(string: start)!))
        if exp == "urls" {
            func urls(_ when: String) {
                let view = webView as! NSObject
                let committed = view.perform(NSSelectorFromString("_committedURL"))?.takeUnretainedValue() as? URL
                log("urls \(when): URL=\(webView.url?.absoluteString ?? "-") _committedURL=\(committed?.absoluteString ?? "-") title=\(view.value(forKey: "title") as? String ?? "-")")
            }
            await sleep(3)
            urls("while the load waits")
            await sleep(6)
            urls("after the commit")
            webView.evaluateJavaScript("history.pushState(null, '', '/pending-blocking/pushed'); 1") { _, _ in }
            await sleep(1)
            urls("after pushState")
            return
        }
        await sleep(12)
        if exp == "back" {
            log("back")
            _ = webView.goBack()
            await sleep(5)
        }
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
        Task { @MainActor in
            await probe.run()
            log("done")
        }
    }
}
