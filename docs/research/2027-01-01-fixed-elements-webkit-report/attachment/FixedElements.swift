// One WKWebView, one page with a bar fixed to the top, and
// -[UIScrollView setContentOffset:animated:] without an animation. Public API only.
// Build and install with build.sh, then:
//   xcrun simctl launch --console-pty <simulator-udid> dev.example.fixedelements -start range
//   -start none    nothing before the scrolls (the control)
//   -start range   the page's script selects a word of its text
//   -start caret   the page's script puts a caret in its text
//   -start touch   waits for a touch in the page; long-press a word
//   -animated 1    the same scrolls with an animation
//   -steps <a,b>   the offsets to scroll to, 600,1200,600 if left out
//   -runs <n>      pages to try, 10 if left out
// Each line it prints: scrollY, visualViewport.offsetTop, the bar's getBoundingClientRect().top,
// the id of document.elementFromPoint(60, 60) and the selection's type. Right is "<y> 0 0 bar".
import UIKit
import WebKit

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
                let page = WKWebView(frame: window.bounds, configuration: WKWebViewConfiguration())
                window.rootViewController!.view.addSubview(page)
                page.scrollView.contentInsetAdjustmentBehavior = .never
                page.loadHTMLString(html, baseURL: nil)
                while await ask(page, "typeof look") != "function" { await wait(0.1) }
                await wait(0.7)
                await begin(start, page)
                await wait(0.7)
                for y in offsets.compactMap({ Int($0) }) {
                    page.scrollView.setContentOffset(CGPoint(x: 0, y: y), animated: animated)
                    // Wait until the page has the scroll, so that a busy machine is not counted.
                    var waited = 0.0
                    while await ask(page, "'' + scrollY") != "\(y)", waited < 10 {
                        await wait(0.1)
                        waited += 0.1
                    }
                    await wait(1)
                    let seen = await ask(page, "look()")
                    let right = seen.hasPrefix("\(y) 0 0 bar ")
                    steps += 1
                    if !right { wrong += 1 }
                    print("run \(run) to \(y): \(right ? "right" : "WRONG") \(seen)")
                }
                page.removeFromSuperview()
            }
            print("start \(start), animated \(animated): \(wrong) of \(steps) scrolls wrong")
            exit(0)
        }
    }

    func begin(_ start: String, _ page: WKWebView) async {
        let text = "document.getElementById('text').firstChild"
        switch start {
        case "caret": _ = await ask(page, "getSelection().collapse(\(text), 3); ''")
        case "range": _ = await ask(page, "getSelection().setBaseAndExtent(\(text), 0, \(text), 4); ''")
        case "touch":
            print("long-press a word in the page")
            while await ask(page, "'' + touched") != "true" { await wait(0.1) }
        default: break
        }
    }

    func ask(_ page: WKWebView, _ script: String) async -> String {
        await withCheckedContinuation { done in
            page.evaluateJavaScript(script) { value, _ in done.resume(returning: value as? String ?? "") }
        }
    }

    func wait(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
}
