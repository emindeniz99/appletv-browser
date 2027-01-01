// The smallest app that shows it, for docs/research/2027-01-01-fixed-elements-webkit-report/report.md:
// one WKWebView, one page with a bar fixed to the top, and setContentOffset without an animation.
// iOS uses public API only. tvOS has the same WebKit but no public header for it, so there the web
// view is reached by name. Not part of the app.
//   -start none    nothing before the scroll (the control)
//   -start caret   the page's script puts a caret in its text: getSelection().collapse()
//   -start range   the page's script selects a word of its text
//   -start touch   waits for a person's touch in the page (iOS)
//   -start click   WebKit's own click at a point, private API (tvOS, as our browser clicks)
//   -animated 1    the same scrolls with an animation
//   -steps <a,b>   the offsets to scroll to, 600,1200,600 if left out
//   -runs <n>      pages to try, 10 if left out
import UIKit

#if os(iOS)
    import WebKit
    typealias PageView = WKWebView

    @MainActor func makePage(_ frame: CGRect) -> PageView {
        WKWebView(frame: frame, configuration: WKWebViewConfiguration())
    }
#else
    @objc protocol PageView {
        @objc(initWithFrame:) init(frame: CGRect)
        @objc(loadHTMLString:baseURL:) func loadHTMLString(_ html: String, baseURL: URL?) -> AnyObject?
        @objc(scrollView) var scrollView: UIScrollView { get }
        @objc(evaluateJavaScript:completionHandler:)
        func evaluateJavaScript(_ script: String, completionHandler: ((Any?, (any Error)?) -> Void)?)
        @objc(_performInteraction:completionHandler:)
        func performInteraction(_ interaction: AnyObject, completionHandler: @escaping (AnyObject?) -> Void)
    }
    @objc protocol Interaction {
        @objc(initWithAction:) init(action: Int)
        @objc(setLocation:) func setLocation(_ location: CGPoint)
    }

    func adopt<T>(_ name: String, _ proto: Protocol, as: T.Type) -> T {
        let type: AnyClass = NSClassFromString(name)!
        class_addProtocol(type, proto)
        return type as! T
    }

    @MainActor func makePage(_ frame: CGRect) -> PageView {
        dlopen("/System/Library/Frameworks/WebKit.framework/WebKit", RTLD_NOW)
        return adopt("WKWebView", PageView.self, as: PageView.Type.self).init(frame: frame)
    }
#endif

let html = """
    <!doctype html><meta name="viewport" content="width=device-width, initial-scale=1">
    <style>body { margin: 0; font: 20px sans-serif }
    #bar { position: fixed; top: 0; left: 0; right: 0; height: 120px; background: #fc6 }
    #text { padding: 200px 20px 0; height: 6000px }</style>
    <div id="bar">A bar fixed to the top</div>
    <div id="text">Some words to touch in the page, more than one line of them on a telephone.</div>
    <script>
    var touched = false;
    addEventListener('touchend', function() { touched = true });
    addEventListener('click', function() { touched = true });
    function look() {
      var hit = document.elementFromPoint(60, 60);
      return [scrollY, Math.round(visualViewport.offsetTop), Math.round(bar.getBoundingClientRect().top),
        hit ? hit.id : 'nothing', getSelection().type].join(' ');
    }
    </script>
    """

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
        let window = UIWindow(windowScene: scene as! UIWindowScene)
        window.rootViewController = UIViewController()
        window.makeKeyAndVisible()
        self.window = window
        let start = UserDefaults.standard.string(forKey: "start") ?? "none"
        let animated = UserDefaults.standard.bool(forKey: "animated")
        let runs = max(UserDefaults.standard.integer(forKey: "runs"), 0)
        let offsets = (UserDefaults.standard.string(forKey: "steps") ?? "600,1200,600").split(separator: ",")
        Task { @MainActor in
            var wrong = 0
            var steps = 0
            for run in 1...(runs == 0 ? 10 : runs) {
                let page = makePage(window.bounds)
                window.rootViewController!.view.addSubview(page as AnyObject as! UIView)
                page.scrollView.contentInsetAdjustmentBehavior = .never
                _ = page.loadHTMLString(html, baseURL: nil)
                while await ask(page, "typeof look") != "function" { await wait(0.1) }
                await wait(0.7)
                await begin(start, page)
                await wait(0.7)
                for y in offsets.compactMap({ Int($0) }) {
                    page.scrollView.setContentOffset(CGPoint(x: 0, y: y), animated: animated)
                    await wait(1)
                    let seen = await ask(page, "look()")
                    let right = seen.hasPrefix("\(y) 0 0 bar ")
                    steps += 1
                    if !right { wrong += 1 }
                    print("run \(run) to \(y): \(right ? "right" : "WRONG") \(seen)")
                }
                (page as AnyObject as! UIView).removeFromSuperview()
            }
            print("start \(start), animated \(animated): \(wrong) of \(steps) scrolls wrong")
            exit(0)
        }
    }

    func begin(_ start: String, _ page: PageView) async {
        let text = "document.getElementById('text').firstChild"
        switch start {
        case "caret": _ = await ask(page, "getSelection().collapse(\(text), 3); ''")
        case "range": _ = await ask(page, "getSelection().setBaseAndExtent(\(text), 0, \(text), 4); ''")
        case "touch":
            print("touch the page")
            while await ask(page, "'' + touched") != "true" { await wait(0.1) }
        #if os(tvOS)
            case "click":
                let interaction = adopt("_WKTextExtractionInteraction", Interaction.self, as: Interaction.Type.self)
                    .init(action: 0)
                interaction.setLocation(CGPoint(x: 100, y: 212))
                await withCheckedContinuation { done in
                    page.performInteraction(interaction as AnyObject) { _ in done.resume() }
                }
        #endif
        default: break
        }
    }

    func ask(_ page: PageView, _ script: String) async -> String {
        await withCheckedContinuation { done in
            page.evaluateJavaScript(script) { value, _ in done.resume(returning: value as? String ?? "") }
        }
    }

    func wait(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
}
