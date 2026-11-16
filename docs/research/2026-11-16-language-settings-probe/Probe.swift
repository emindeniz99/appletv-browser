// Throwaway measuring probe for docs/research/2026-11-16-language-settings.md. Not part of the app.
// A one-file tvOS app with English and Turkish strings that loads WebKit at run time, as the
// browser does, opens -url in a WKWebView and logs what the page's server received (the test
// server's /languages/state) with the app's own menu string. Launch arguments pick the candidate:
//   -spi tr-TR,en-GB      WKContextConfigurationSetOverrideLanguages before the first web view
//   -spiLater en-GB       the same call 6 s later, then a second web view loads the page again
//   -late tr-TR,en-GB     AppleLanguages in the argument domain after the menu string is read
//   -header 'tr-TR,tr;q=0.9'  main-frame navigations re-issued with that Accept-Language
//   -script tr-TR,en-GB   a document-start script in every frame that sets navigator.language(s)
//   -uiLocale tr          a SwiftUI Text("menu") under .environment(\.locale, tr) (own lookup, live)
//   -private 1            the web view uses a non-persistent data store (a private tab)
//   -inventory 1          every WebKit selector and C symbol with "anguage" in its name
//   -AppleLanguages '(tr)' the system's own argument (the coupling: menus and sites together)
// Build: build.sh <simulator-udid>.
import Darwin
import ObjectiveC
import SwiftUI
import UIKit

let t0 = Date()
func log(_ s: String) {
    print(String(format: "[%6.2f] ", Date().timeIntervalSince(t0)) + s)
    fflush(stdout)
}

func arg(_ name: String) -> String? { UserDefaults.standard.string(forKey: name) }
func list(_ name: String) -> [String]? {
    arg(name).map { $0.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) } }
}

@objc protocol PWebView {
    @objc(initWithFrame:configuration:) init(frame: CGRect, configuration: AnyObject)
    @objc(loadRequest:) func load(_ request: URLRequest) -> AnyObject?
    @objc var navigationDelegate: AnyObject? { get set }
}
@objc protocol PUserScript {
    @objc(initWithSource:injectionTime:forMainFrameOnly:) init(source: String, injectionTime: Int, forMainFrameOnly: Bool)
}
@objc protocol PController {
    @objc(addUserScript:) func addUserScript(_ script: AnyObject)
}

let webKit = dlopen("/System/Library/Frameworks/WebKit.framework/WebKit", RTLD_NOW)

func adopt<T>(_ name: String, _ proto: Protocol, as: T.Type) -> T {
    let cls: AnyClass = NSClassFromString(name)!
    class_addProtocol(cls, proto)
    return cls as! T
}

/// The C SPI Playwright uses: one process-wide list that WebKit hands each helper process it
/// launches from then on, ahead of the app's AppleLanguages.
func setOverrideLanguages(_ languages: [String]) {
    typealias StringCreate = @convention(c) (UnsafePointer<CChar>) -> UnsafeRawPointer?
    typealias ArrayCreate = @convention(c) (UnsafePointer<UnsafeRawPointer?>?, Int) -> UnsafeRawPointer?
    typealias SetOverride = @convention(c) (UnsafeRawPointer?, UnsafeRawPointer?) -> Void
    guard let s = dlsym(webKit, "WKStringCreateWithUTF8CString"), let a = dlsym(webKit, "WKArrayCreate"),
        let o = dlsym(webKit, "WKContextConfigurationSetOverrideLanguages")
    else { return log("spi: a symbol is missing") }
    let strings = languages.map { unsafeBitCast(s, to: StringCreate.self)($0) }
    let array = strings.withUnsafeBufferPointer { unsafeBitCast(a, to: ArrayCreate.self)($0.baseAddress, $0.count) }
    unsafeBitCast(o, to: SetOverride.self)(nil, array)
    log("spi: override languages set to \(languages)")
}

func inventory() {
    var count: UInt32 = 0
    guard let image = class_getImageName(NSClassFromString("WKWebView")),
        let names = objc_copyClassNamesForImage(image, &count)
    else { return log("inventory: no WebKit image") }
    for i in 0..<Int(count) {
        let name = String(cString: names[i])
        guard let cls = NSClassFromString(name) else { continue }
        for (target, prefix) in [(cls, "-"), (object_getClass(cls)!, "+")] {
            var n: UInt32 = 0
            guard let methods = class_copyMethodList(target, &n) else { continue }
            for j in 0..<Int(n) {
                let sel = NSStringFromSelector(method_getName(methods[j]))
                if sel.range(of: "anguage", options: .caseInsensitive) != nil { log("inventory: \(prefix)[\(name) \(sel)]") }
            }
            free(methods)
        }
    }
    for symbol in [
        "WKContextConfigurationSetOverrideLanguages", "WKContextConfigurationCopyOverrideLanguages",
        "WKArrayCreate", "WKStringCreateWithUTF8CString", "WKContextSetOverrideLanguages",
    ] {
        log("inventory: symbol \(symbol) \(dlsym(webKit, symbol) == nil ? "missing" : "present")")
    }
}

final class Delegate: NSObject {
    let header: String?
    init(header: String?) { self.header = header }

    @objc(webView:decidePolicyForNavigationAction:decisionHandler:)
    func decide(_ webView: AnyObject, action: NSObject, handler: @escaping @convention(block) (Int) -> Void) {
        let request = action.value(forKey: "request") as! URLRequest
        let main = (action.value(forKeyPath: "targetFrame.mainFrame") as? Bool) ?? true
        log("navigation \(main ? "main" : "sub") \(request.url?.absoluteString ?? "") Accept-Language=\(request.value(forHTTPHeaderField: "Accept-Language") ?? "-")")
        guard let header, main, request.httpMethod ?? "GET" == "GET",
            request.value(forHTTPHeaderField: "Accept-Language") != header
        else { return handler(1) }
        handler(0)
        var copy = request
        copy.setValue(header, forHTTPHeaderField: "Accept-Language")
        _ = (webView as! PWebView).load(copy)
    }

    @objc(webView:didFinishNavigation:)
    func finished(_ webView: AnyObject, navigation: AnyObject?) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { report("after load") }
    }
}

func report(_ when: String) {
    guard let url = URL(string: arg("url") ?? ""), let state = URL(string: "/languages/state", relativeTo: url)
    else { return }
    URLSession.shared.dataTask(with: state) { data, _, _ in
        log("server saw (\(when)): \(String(decoding: data ?? Data(), as: UTF8.self))")
    }.resume()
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
    var delegates: [Delegate] = []

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        log("WebKit loaded: \(webKit != nil)")  // globals are lazy: load it before any class lookup
        let menu = NSLocalizedString("menu", comment: "")
        let global = CFPreferencesCopyValue(
            "AppleLanguages" as CFString, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        log("menu string: \(menu)")
        log("Bundle.main.preferredLocalizations: \(Bundle.main.preferredLocalizations)")
        log("Locale.preferredLanguages: \(Locale.preferredLanguages)")
        log("global AppleLanguages (the TV's): CFPreferencesCopyValue \(String(describing: global))")
        log("  CFPreferencesCopyAppValue(any app): \(String(describing: CFPreferencesCopyAppValue("AppleLanguages" as CFString, kCFPreferencesAnyApplication) as? [String]))")
        log("  persistentDomain(globalDomain): \(String(describing: UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["AppleLanguages"]))")
        log("  app domain: \(String(describing: UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier!)?["AppleLanguages"]))")
        if arg("inventory") == "1" { inventory() }
        if let languages = list("late") {
            var args = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
            args["AppleLanguages"] = languages
            UserDefaults.standard.setVolatileDomain(args, forName: UserDefaults.argumentDomain)
            log("late: AppleLanguages set to \(languages); menu string now: \(NSLocalizedString("menu", comment: "")); Locale.preferredLanguages now: \(Locale.preferredLanguages)")
        }
        if let languages = list("spi") { setOverrideLanguages(languages) }

        let window = UIWindow(windowScene: scene as! UIWindowScene)
        let root = UIViewController()
        let label = UILabel(frame: CGRect(x: 60, y: 30, width: 1800, height: 60))
        label.text = "Menu string: \(menu)"
        label.font = .systemFont(ofSize: 40)
        root.view.addSubview(label)
        if let identifier = arg("uiLocale") {
            let host = UIHostingController(
                rootView: Text("menu").font(.system(size: 40)).environment(\.locale, Locale(identifier: identifier)))
            host.view.frame = CGRect(x: 1000, y: 30, width: 800, height: 60)
            root.addChild(host)
            root.view.addSubview(host.view)
        }
        window.rootViewController = root
        window.makeKeyAndVisible()
        self.window = window
        openPage(in: root.view, y: 100, suffix: "")
        if let later = list("spiLater") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
                setOverrideLanguages(later)
                self.openPage(in: root.view, y: 600, suffix: "?second=1")
            }
        }
    }

    func openPage(in view: UIView, y: CGFloat, suffix: String) {
        guard let url = URL(string: (arg("url") ?? "") + suffix) else { return log("no -url") }
        let configuration = (NSClassFromString("WKWebViewConfiguration") as! NSObject.Type).init()
        if arg("private") == "1" {
            let store: AnyClass = NSClassFromString("WKWebsiteDataStore")!
            let nonPersistent = (store as AnyObject).perform(NSSelectorFromString("nonPersistentDataStore"))!
            configuration.setValue(nonPersistent.takeUnretainedValue(), forKey: "websiteDataStore")
            log("private: a non-persistent data store")
        }
        if let languages = list("script") {
            let json = String(decoding: try! JSONSerialization.data(withJSONObject: languages), as: UTF8.self)
            let source = """
                (function() { var list = Object.freeze(\(json));
                Object.defineProperty(Navigator.prototype, 'languages', { get: function() { return list; }, configurable: true });
                Object.defineProperty(Navigator.prototype, 'language', { get: function() { return list[0]; }, configurable: true });
                })();
                """
            let scriptType = adopt("WKUserScript", PUserScript.self, as: PUserScript.Type.self)
            let script = scriptType.init(source: source, injectionTime: 0, forMainFrameOnly: false)
            let controller = configuration.value(forKey: "userContentController") as AnyObject
            class_addProtocol(object_getClass(controller)!, PController.self)
            (controller as! PController).addUserScript(script as AnyObject)
        }
        let webViewType = adopt("WKWebView", PWebView.self, as: PWebView.Type.self)
        let webView = webViewType.init(frame: CGRect(x: 60, y: y, width: 1800, height: 480), configuration: configuration)
        let delegate = Delegate(header: arg("header"))
        delegates.append(delegate)
        webView.navigationDelegate = delegate
        view.addSubview(webView as! UIView)
        _ = webView.load(URLRequest(url: url))
        log("loading \(url)")
    }
}
