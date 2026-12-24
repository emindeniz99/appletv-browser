// A bare web view for docs/research/2026-12-23-large-page-cost.md: a one-file tvOS app that opens
// one address in a full-screen WKWebView with nothing of the browser's in it. Not part of the app.
//   -open <address>
//   -scale <n>    WebKit's view scale, 1.75 as the browser's own zoom starts at
//   -lists <a,b>  first compiles the content rule lists lists/<a>.json, lists/<b>.json of its bundle
//                 (or finds them compiled) and attaches them, so one list's cost can be read alone
import ObjectiveC
import UIKit

@objc protocol PWebView {
    @objc(initWithFrame:configuration:) init(frame: CGRect, configuration: AnyObject)
    @objc(loadRequest:) func load(_ request: URLRequest) -> AnyObject?
    @objc(scrollView) var scrollView: UIScrollView { get }
    @objc(_setViewScale:) func setViewScale(_ scale: CGFloat)
}
@objc protocol PStore {
    @objc(defaultStore) static func defaultStore() -> AnyObject
    @objc(lookUpContentRuleListForIdentifier:completionHandler:)
    func lookUp(_ identifier: String, completionHandler: @escaping (AnyObject?, (any Error)?) -> Void)
    @objc(compileContentRuleListForIdentifier:encodedContentRuleList:completionHandler:)
    func compile(_ identifier: String, json: String, completionHandler: @escaping (AnyObject?, (any Error)?) -> Void)
}
@objc protocol PController {
    @objc(addContentRuleList:) func add(_ list: AnyObject)
}

func adopt<T>(_ name: String, _ proto: Protocol, as: T.Type) -> T {
    let cls: AnyClass = NSClassFromString(name)!
    class_addProtocol(cls, proto)
    return cls as! T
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

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard dlopen("/System/Library/Frameworks/WebKit.framework/WebKit", RTLD_NOW) != nil else { fatalError("WebKit") }
        let window = UIWindow(windowScene: scene as! UIWindowScene)
        window.rootViewController = UIViewController()
        window.makeKeyAndVisible()
        self.window = window
        let defaults = UserDefaults.standard
        let names = (defaults.string(forKey: "lists") ?? "").split(separator: ",").map(String.init)
        let address = URL(string: defaults.string(forKey: "open")!)!
        Task { @MainActor in
            let configuration = (NSClassFromString("WKWebViewConfiguration") as! NSObject.Type).init()
            let controller = configuration.value(forKey: "userContentController") as AnyObject
            class_addProtocol(object_getClass(controller)!, PController.self)
            for name in names { (controller as! PController).add(await Self.list(name)) }
            let view = adopt("WKWebView", PWebView.self, as: PWebView.Type.self)
                .init(frame: window.bounds, configuration: configuration)
            window.rootViewController!.view.addSubview(view as! UIView)
            view.scrollView.contentInsetAdjustmentBehavior = .never
            let scale = defaults.double(forKey: "scale")
            view.setViewScale(scale > 0 ? scale : 1.75)
            _ = view.load(URLRequest(url: address, cachePolicy: .reloadIgnoringLocalCacheData))
        }
    }

    static func list(_ name: String) async -> AnyObject {
        let type = adopt("WKContentRuleListStore", PStore.self, as: PStore.Type.self)
        let object = type.defaultStore()
        let store = object as! PStore
        let found: AnyObject? = await withCheckedContinuation { done in
            store.lookUp(name) { list, _ in done.resume(returning: list) }
        }
        if let found { return found }
        let file = Bundle.main.url(forResource: name, withExtension: "json", subdirectory: "lists")!
        let json = try! String(contentsOf: file, encoding: .utf8)
        return await withCheckedContinuation { done in
            store.compile(name, json: json) { list, error in
                print("compiled \(name): \(error.map { "\($0)" } ?? "ok")")
                done.resume(returning: list!)
            }
        }
    }
}
