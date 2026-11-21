// Throwaway measuring probe for docs/bugs/2026-11-16-extension-css-in-adopted-sheets.md. Not
// part of the app. A one-file tvOS app that loads WebKit at run time, as the browser does, opens
// server.py's /top in a WKWebView and tries WebKit's user style sheets (`_WKUserStyleSheet`, private)
// the ways an extension's insertCSS could use them: scoped to the web view (`forWKWebView:`) or
// not, the top frame or every frame, match patterns, `_removeUserStyleSheet:` and
// `_removeAllUserStyleSheets`, and what a navigation, a reload, a back-forward restore and a
// cross-site load do to a sheet. After each step it logs what every document reports (server.py's
// state()): #t's colour and background, and whether the page found a probe rule anywhere.
// Build: build.sh <simulator-udid>. Run: run.sh <simulator-udid> [port].
import Darwin
import ObjectiveC
import UIKit

let t0 = Date()
func log(_ s: String) {
    print(String(format: "[%6.2f] ", Date().timeIntervalSince(t0)) + s)
    fflush(stdout)
}

@objc protocol PWebView {
    @objc(initWithFrame:configuration:) init(frame: CGRect, configuration: AnyObject)
    @objc(loadRequest:) func load(_ request: URLRequest) -> AnyObject?
    @objc(goBack) func goBack() -> AnyObject?
    @objc(reload) func reload() -> AnyObject?
    @objc(evaluateJavaScript:completionHandler:)
    func evaluateJavaScript(_ source: String, completionHandler: ((Any?, (any Error)?) -> Void)?)
    @objc var navigationDelegate: AnyObject? { get set }
}

@objc protocol PSheet {
    // swift-format-ignore
    @objc(initWithSource:forWKWebView:forMainFrameOnly:includeMatchPatternStrings:excludeMatchPatternStrings:baseURL:level:contentWorld:)
    init(
        source: String, webView: AnyObject?, forMainFrameOnly: Bool, includeMatchPatternStrings: [String]?,
        excludeMatchPatternStrings: [String]?, baseURL: URL?, level: Int, contentWorld: AnyObject?)
}

@objc protocol PController {
    @objc(_addUserStyleSheet:) func add(_ sheet: AnyObject)
    @objc(_removeUserStyleSheet:) func remove(_ sheet: AnyObject)
    @objc(_removeAllUserStyleSheets) func removeAll()
    @objc(_userStyleSheets) var sheets: [AnyObject] { get }
}

let webKit = dlopen("/System/Library/Frameworks/WebKit.framework/WebKit", RTLD_NOW)

func adopt<T>(_ name: String, _ proto: Protocol, as: T.Type) -> T {
    let cls: AnyClass = NSClassFromString(name)!
    class_addProtocol(cls, proto)
    return cls as! T
}

final class Delegate: NSObject {
    var finished: CheckedContinuation<Void, Never>?
    var onCommit: (() -> Void)?

    @objc(webView:didCommitNavigation:)
    func committed(_ webView: AnyObject, navigation: AnyObject?) {
        log("  (commit)")
        onCommit?()
        onCommit = nil
    }

    @objc(webView:didFinishNavigation:)
    func finishedLoad(_ webView: AnyObject, navigation: AnyObject?) {
        finished?.resume()
        finished = nil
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
    var webView: PWebView!
    var controller: PController!
    var sheetType: PSheet.Type!
    let delegate = Delegate()
    var base = "http://127.0.0.1:8790"
    var other = "http://localhost:8790"

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        log("WebKit loaded: \(webKit != nil)")
        if let port = UserDefaults.standard.string(forKey: "port") {
            base = "http://127.0.0.1:\(port)"
            other = "http://localhost:\(port)"
        }
        let controllerClass: AnyClass = NSClassFromString("WKUserContentController")!
        for selector in [
            "_addUserStyleSheet:", "_removeUserStyleSheet:", "_removeAllUserStyleSheets", "_userStyleSheets",
            "_removeAllUserStyleSheetsAssociatedWithContentWorld:",
        ] {
            log("WKUserContentController \(selector): \(class_respondsToSelector(controllerClass, NSSelectorFromString(selector)))")
        }
        let window = UIWindow(windowScene: scene as! UIWindowScene)
        let root = UIViewController()
        window.rootViewController = root
        window.makeKeyAndVisible()
        self.window = window
        let configuration = (NSClassFromString("WKWebViewConfiguration") as! NSObject.Type).init()
        let controllerObject = configuration.value(forKey: "userContentController") as AnyObject
        class_addProtocol(object_getClass(controllerObject)!, PController.self)
        controller = (controllerObject as! PController)
        sheetType = adopt("_WKUserStyleSheet", PSheet.self, as: PSheet.Type.self)
        let webViewType = adopt("WKWebView", PWebView.self, as: PWebView.Type.self)
        webView = webViewType.init(frame: CGRect(x: 60, y: 60, width: 1800, height: 960), configuration: configuration)
        webView.navigationDelegate = delegate
        root.view.addSubview(webView as! UIView)
        Task { @MainActor in await self.run() }
    }

    // MARK: Steps

    func pause(_ seconds: Double = 1.2) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)) }

    func open(_ url: String) async {
        await withCheckedContinuation { continuation in
            delegate.finished = continuation
            _ = webView.load(URLRequest(url: URL(string: url)!))
        }
        await pause()
    }

    func back() async {
        // A page restored from the back-forward cache may not finish a navigation; wait instead.
        _ = webView.goBack()
        await pause(2)
    }

    func state(_ name: String) async {
        let text: String = await withCheckedContinuation { continuation in
            webView.evaluateJavaScript("state()") { value, error in
                continuation.resume(returning: (value as? String) ?? "error: \(String(describing: error))")
            }
        }
        log("\(name): \(text)")
    }

    func script(_ source: String) async {
        await withCheckedContinuation { continuation in
            webView.evaluateJavaScript(source) { _, _ in continuation.resume() }
        }
    }

    var counter = 0
    /// A sheet; `scoped` binds it to the web view (`forWKWebView:`); `url` nil gives it no base URL.
    func sheet(
        _ css: String, scoped: Bool, mainFrameOnly: Bool = true, include: [String]? = nil, exclude: [String]? = nil,
        uniqueURL: Bool = true, level: Int = 0
    ) -> AnyObject {
        counter += 1
        let url = uniqueURL ? URL(string: "wbprobe://sheet/\(counter).css") : nil
        return sheetType.init(
            source: css, webView: scoped ? (webView as AnyObject) : nil, forMainFrameOnly: mainFrameOnly,
            includeMatchPatternStrings: include, excludeMatchPatternStrings: exclude, baseURL: url, level: level,
            contentWorld: nil) as AnyObject
    }

    let color = ".wbprobe1, #t { color: rgb(1, 2, 3) !important; }"
    let background = ".wbprobe2, .f { background-color: rgb(4, 5, 6) !important; }"

    func run() async {
        await open(base + "/top")
        await state("0 baseline")

        log("== 1. Scoped to the web view, top frame, user level")
        let s1 = sheet(color, scoped: true)
        controller.add(s1)
        await pause()
        await state("1 scoped top-frame sheet added")

        log("== 2. Scoped, every frame, include *://127.0.0.1/*")
        let s2 = sheet(background, scoped: true, mainFrameOnly: false, include: ["*://127.0.0.1/*"])
        controller.add(s2)
        await pause()
        await state("2 scoped all-frames sheet added")

        log("== 3. A frame added after the sheet")
        await script("addFrame()")
        await pause(2)
        await state("3 late frame")

        log("== 4. _removeUserStyleSheet: of sheet 1")
        controller.remove(s1)
        await pause()
        await state("4 sheet 1 removed")
        log("   controller holds \(controller.sheets.count) sheets")

        log("== 5. _removeAllUserStyleSheets with sheet 2 in the documents")
        controller.removeAll()
        await pause()
        await state("5 after removeAll")
        log("   controller holds \(controller.sheets.count) sheets")

        log("== 6. The same sheet 2 added again, then removed")
        controller.add(s2)
        await pause()
        await state("6a sheet 2 added again")
        controller.remove(s2)
        await pause()
        await state("6b sheet 2 removed")

        log("== 7. Two scoped sheets without a base URL, the second removed")
        controller.removeAll()
        await open(base + "/top?seven=1")
        let a = sheet(color, scoped: true, uniqueURL: false)
        let b = sheet(".wbprobe3, #t { background-color: rgb(7, 8, 9) !important; }", scoped: true, uniqueURL: false)
        controller.add(a)
        controller.add(b)
        await pause()
        await state("7a both added (no URL)")
        controller.remove(b)
        await pause()
        await state("7b second removed (no URL)")
        controller.removeAll()
        await open(base + "/top?seven=2")
        let a2 = sheet(color, scoped: true)
        let b2 = sheet(".wbprobe3, #t { background-color: rgb(7, 8, 9) !important; }", scoped: true)
        controller.add(a2)
        controller.add(b2)
        await pause()
        await state("7c both added (unique URLs)")
        controller.remove(b2)
        await pause()
        await state("7d second removed (unique URLs)")

        log("== 8. Lifetime, same site: kept, then a new document, then back")
        controller.removeAll()
        await open(base + "/top?eight=a")
        let s8 = sheet(color, scoped: true)
        controller.add(s8)
        await pause()
        await state("8a added on A")
        await open(base + "/top?eight=b")
        await state("8b B loaded (same site)")
        await back()
        await state("8c back to A")

        log("== 9. As 8, the sheet removed when B commits")
        controller.removeAll()
        await open(base + "/top?nine=a")
        let s9 = sheet(color, scoped: true)
        controller.add(s9)
        await pause()
        await state("9a added on A")
        delegate.onCommit = { [controller] in controller!.remove(s9) }
        await open(base + "/top?nine=b")
        await state("9b B loaded, sheet removed at its commit")
        await back()
        await state("9c back to A")

        log("== 10. Reload")
        controller.removeAll()
        await open(base + "/top?ten=1")
        controller.add(sheet(color, scoped: true))
        await pause()
        await state("10a added")
        await withCheckedContinuation { continuation in
            delegate.finished = continuation
            _ = webView.reload()
        }
        await pause()
        await state("10b reloaded")

        log("== 11. Cross-site: A on 127.0.0.1, B on localhost, back")
        controller.removeAll()
        await open(base + "/top?eleven=a")
        let s11 = sheet(color, scoped: true)
        controller.add(s11)
        await pause()
        await state("11a added on A")
        await open(other + "/top?eleven=b")
        await state("11b B loaded (other site)")
        await back()
        await state("11c back to A")

        log("== 12. As 11, the sheet removed when B commits")
        controller.removeAll()
        await open(base + "/top?twelve=a")
        let s12 = sheet(color, scoped: true)
        controller.add(s12)
        await pause()
        await state("12a added on A")
        delegate.onCommit = { [controller] in controller!.remove(s12) }
        await open(other + "/top?twelve=b")
        await state("12b B loaded, sheet removed at its commit")
        await back()
        await state("12c back to A")

        log("== 13. Added while another load is under way")
        controller.removeAll()
        await open(base + "/top?thirteen=a")
        let finishing: Task<Void, Never> = Task { @MainActor in await self.open(self.base + "/slow?thirteen=b") }
        await pause(0.8)
        controller.add(sheet(color, scoped: true))
        await pause(0.8)
        await state("13a added while /slow loads (old page)")
        await finishing.value
        await state("13b /slow loaded")

        log("== 14. Not scoped: WebKit's match patterns")
        controller.removeAll()
        await open(base + "/top?skip=1")
        controller.add(
            sheet(color, scoped: false, include: ["*://127.0.0.1/top*"], exclude: ["*://127.0.0.1/top?skip=1*"]))
        await pause()
        await state("14a include /top*, exclude /top?skip=1* on /top?skip=1")
        controller.removeAll()
        controller.add(sheet(color, scoped: false, include: ["*://127.0.0.1/top"]))
        await pause()
        await state("14b include /top (no star) on /top?skip=1")
        controller.removeAll()
        controller.add(sheet(color, scoped: false, include: ["<all_urls>"]))
        await pause()
        await state("14c include <all_urls>")
        controller.removeAll()
        controller.add(sheet(color, scoped: false, include: ["*://*/*"]))
        await pause()
        await state("14d include *://*/*")
        controller.removeAll()
        controller.add(sheet(color, scoped: false, include: ["http://127.0.0.1:8790/*"]))
        await pause()
        await state("14e include with a port")

        log("== 15. A scoped sheet through the site rules' cycle: removeAll, then every sheet added again")
        controller.removeAll()
        await open(base + "/top?fifteen=1")
        let s15 = sheet(color, scoped: true)
        controller.add(s15)
        await pause()
        await state("15a scoped sheet")
        controller.removeAll()
        controller.add(sheet(background, scoped: false, include: ["*://127.0.0.1/*"]))
        controller.add(s15)
        await pause()
        await state("15b removeAll, a site sheet and the scoped one again")
        controller.remove(s15)
        await pause()
        await state("15c scoped one removed")
        log("done")
    }
}
