// Throwaway measuring probe for docs/bugs/2026-12-23-dark-pages-longest-frame-on-a-heavy-page.md.
// Not part of the app. A one-file tvOS app that loads WebKit at run time, as the browser does,
// turns its colour filter on and loads the same heavy page (the test server's /heavy, without its
// long script) once for each way of finding out whether a page is dark by itself:
//   off   Dark Pages off: no mark, no test
//   old   the mark comes off, the body, the root and the wrapper are read, the mark goes back; at
//         DOMContentLoaded and again when the load finishes (main before the fix)
//   body  the body is read with the mark on; the mark comes off only when the body paints nothing
//   mark  nothing comes off: the browser's own white is one step off #fff, so it is told from the
//         page's (the fix)
//   late  as `old`, but first run after the page's first frame instead of at DOMContentLoaded
//   hint  as `mark`, but at DOMContentLoaded the mark comes off before the read when the page calls
//         itself dark (`<meta name="color-scheme" content="dark">`, or the word dark in an
//         attribute of the root or the body)
//   look  as `mark`, and the body is read once more as soon as the parser made it
// Pages: white (body #fff), clear (nothing painted), dark (body #111), said (dark, and says so).
// One log line per load: ms from the end of the page's script to its own DOMContentLoaded listener,
// the longest frame and when it ended, all frames over 50 ms added up, and the changes of the mark.
// -rows <n> (5000), -runs <n> (5). Build: build.sh <simulator-udid>; run: run.sh <simulator-udid> <seconds> [args].
import Darwin
import ObjectiveC
import UIKit

func log(_ s: String) {
    print(s)
    fflush(stdout)
}

func number(_ name: String, _ fallback: Int) -> Int {
    let value = UserDefaults.standard.integer(forKey: name)
    return value > 0 ? value : fallback
}

@objc protocol PWebView {
    @objc(initWithFrame:configuration:) init(frame: CGRect, configuration: AnyObject)
    @objc(loadHTMLString:baseURL:) func loadHTMLString(_ html: String, baseURL: URL?) -> AnyObject?
    @objc(setNavigationDelegate:) func setNavigationDelegate(_ delegate: AnyObject?)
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
    @objc(addUserScript:) func addUserScript(_ script: AnyObject)
}
@objc protocol PUserScript {
    @objc(initWithSource:injectionTime:forMainFrameOnly:)
    init(source: String, injectionTime: Int, forMainFrameOnly: Bool)
}
@objc protocol PConfiguration {
    @objc(_setColorFilterEnabled:) func setColorFilterEnabled(_ enabled: Bool)
}

let webKit = dlopen("/System/Library/Frameworks/WebKit.framework/WebKit", RTLD_NOW)

func adopt<T>(_ name: String, _ proto: Protocol, as: T.Type) -> T {
    let cls: AnyClass = NSClassFromString(name)!
    class_addProtocol(cls, proto)
    return cls as! T
}

let filterCSS =
    ":root[data-wb-dark=\"on\"]:not(:has(> div[data-wb-reader])) { -apple-color-filter: apple-invert-lightness() contrast(1.25) !important; }"
func defaultsCSS(_ white: String) -> String {
    """
    @layer {
    :where(:root[data-wb-dark="on"]:not(:has(> div[data-wb-reader]))) { background-color: \(white); color: #000; }
    :where(:root[data-wb-dark="on"]:not(:has(> div[data-wb-reader]))) :where(:any-link) { color: #0000ee; }
    }
    """
}

/// The browser's test, in each way; `early` at document start, else the look after the load.
func script(_ way: String, early: Bool) -> String {
    """
    (function(way, early) {
      if (way === 'off') { return; }
      var root = document.documentElement, attr = 'data-wb-dark';
      function lum(c) {
        var m = c.match(/[\\d.]+/g);
        return m.length > 3 && +m[3] === 0 ? null : (0.299 * m[0] + 0.587 * m[1] + 0.114 * m[2]) / 255;
      }
      function ground(e) {
        var c = getComputedStyle(e).backgroundColor;
        return way !== 'old' && way !== 'body' && way !== 'late' && c === 'rgb(255, 255, 254)' ? null : lum(c);
      }
      function wrapper() {
        var stack = document.elementsFromPoint(innerWidth / 2, innerHeight / 2);
        for (var i = stack.length - 1; i >= 0; i--) {
          var e = stack[i];
          if (e === root || e === document.body) { continue; }
          var box = e.getBoundingClientRect();
          if (box.width < innerWidth * 0.75 || box.height < innerHeight * 0.75) { continue; }
          var bg = ground(e);
          if (bg !== null) { return bg; }
        }
        return null;
      }
      function saysDark() {
        var scheme = document.querySelector('meta[name="color-scheme"]');
        if (scheme && /^\\s*(only\\s+)?dark\\s*(only\\s*)?$/i.test(scheme.content)) { return true; }
        return [root, document.body].some(function(e) {
          return Array.from(e.attributes).some(function(a) { return /(^|[\\s_-])dark($|[\\s_-])/i.test(a.value); });
        });
      }
      function decide() {
        if (way === 'old' || way === 'late' || (way === 'hint' && early && saysDark())) { root.removeAttribute(attr); }
        var bg = ground(document.body);
        if (bg === null) {
          if (way === 'body') { root.removeAttribute(attr); }
          bg = ground(root);
        }
        if (bg === null) { bg = wrapper(); }
        var mark = bg !== null && bg < 0.4 ? 'own' : 'on';
        if (root.getAttribute(attr) !== mark) { root.setAttribute(attr, mark); }
      }
      if (!early) { decide(); return; }
      root.setAttribute(attr, 'on');
      if (way === 'look') {
        var watch = new MutationObserver(function() {
          if (!document.body) { return; }
          watch.disconnect();
          var bg = ground(document.body);
          if (bg !== null && bg < 0.4) { root.setAttribute(attr, 'own'); }
        });
        watch.observe(root, {childList: true});
      }
      document.addEventListener('DOMContentLoaded', function() {
        if (way === 'late') { requestAnimationFrame(function() { setTimeout(decide, 0); }); } else { decide(); }
      }, {once: true});
    })('\(way)', \(early));
    """
}

func html(_ page: String, rows: Int) -> String {
    let ground =
        switch page {
        case "white": "background:#fff;color:#111"
        case "clear": ""
        default: "background:#111;color:#eee"
        }
    let metas = page == "said" ? "<meta name=color-scheme content=dark>" : ""
    return """
        <!doctype html><html\(page == "said" ? " class=dark" : "")><head><meta charset=utf-8>\(metas)
        <style>body{font:28px -apple-system,sans-serif;margin:60px 90px;\(ground)}</style></head>
        <body><h1>Heavy</h1><div id=list></div><script>
        var list = document.getElementById('list'), frag = document.createDocumentFragment();
        for (var i = 0; i < \(rows); i++) { var d = document.createElement('div'); d.textContent = 'Row ' + i; frag.appendChild(d); }
        list.appendChild(frag);
        var end = performance.now(), parsed = 0, longest = 0, longestAt = 0, slow = 0, last = end, changes = 0;
        new MutationObserver(function(r) { changes += r.length; }).observe(document.documentElement, {attributes: true});
        document.addEventListener('DOMContentLoaded', function() { parsed = performance.now() - end; });
        function tick(now) { var t = now - last; if (t > longest) { longest = t; longestAt = now - end; }
          if (t > 50) { slow += t; } last = now; requestAnimationFrame(tick); }
        requestAnimationFrame(tick);
        </script></body></html>
        """
}

@MainActor
final class Probe: NSObject {
    let window: UIView
    var webView: PWebView?
    var way = "off"
    let rows = number("rows", 5000)
    let runs = number("runs", 5)

    init(window: UIView) { self.window = window }

    @objc(webView:didFinishNavigation:) func finished(_ webView: AnyObject, _ navigation: AnyObject?) {
        self.webView?.evaluateJavaScript(script(way, early: false), completionHandler: nil)
    }

    func load(_ way: String, _ page: String) async -> String {
        self.way = way
        (webView as? UIView)?.removeFromSuperview()
        let configuration = (NSClassFromString("WKWebViewConfiguration") as! NSObject.Type).init()
        class_addProtocol(object_getClass(configuration)!, PConfiguration.self)
        (configuration as! PConfiguration).setColorFilterEnabled(true)
        let controller = configuration.value(forKey: "userContentController") as AnyObject
        class_addProtocol(object_getClass(controller)!, PController.self)
        let sheets = adopt("_WKUserStyleSheet", PStyleSheet.self, as: PStyleSheet.Type.self)
        let white = ["mark", "hint", "look"].contains(way) ? "#fffffe" : "#fff"
        for (css, level) in [(filterCSS, 0), (defaultsCSS(white), 1)] {
            (controller as! PController).addUserStyleSheet(
                sheets.init(
                    source: css, webView: nil, forMainFrameOnly: true, includeMatchPatternStrings: ["*://*/*"],
                    excludeMatchPatternStrings: nil, baseURL: nil, level: level, contentWorld: nil) as AnyObject)
        }
        let scripts = adopt("WKUserScript", PUserScript.self, as: PUserScript.Type.self)
        (controller as! PController).addUserScript(
            scripts.init(source: script(way, early: true), injectionTime: 0, forMainFrameOnly: true) as AnyObject)
        let views = adopt("WKWebView", PWebView.self, as: PWebView.Type.self)
        let view = views.init(frame: window.bounds, configuration: configuration)
        window.addSubview(view as! UIView)
        view.setNavigationDelegate(self)
        webView = view
        _ = view.loadHTMLString(html(page, rows: rows), baseURL: URL(string: "http://probe.example/"))
        try? await Task.sleep(nanoseconds: 3_000_000_000 + UInt64(rows) * 200_000)
        return await withCheckedContinuation { done in
            view.evaluateJavaScript(
                """
                [Math.round(parsed), Math.round(longest), Math.round(longestAt), Math.round(slow), changes,
                 document.documentElement.getAttribute('data-wb-dark') || 'none'].join('\\t')
                """
            ) { value, error in done.resume(returning: value as? String ?? "error \(String(describing: error))") }
        }
    }

    func run() async {
        guard webKit != nil else { return log("no WebKit") }  // read here: a global opens it lazily
        log("page\tway\trun\tparsed\tlongest\tat\tover50\tchanges\tmark")
        _ = await load("off", "white")  // the first web view also starts WebKit's processes
        for run in 1...runs {
            for page in ["white", "clear", "dark", "said"] {
                for way in ["off", "old", "body", "mark", "late", "hint", "look"] {
                    log("\(page)\t\(way)\t\(run)\t\(await load(way, page))")
                }
            }
        }
        log("done")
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
        let window = UIWindow(windowScene: scene as! UIWindowScene)
        let root = UIViewController()
        window.rootViewController = root
        window.makeKeyAndVisible()
        self.window = window
        let probe = Probe(window: root.view)
        self.probe = probe
        Task { await probe.run() }
    }
}
