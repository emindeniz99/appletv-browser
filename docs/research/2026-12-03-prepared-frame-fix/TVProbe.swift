// Throwaway measuring probe for docs/bugs/2026-12-03-prepared-frame-reads-launch-names.md. Not part
// of the app. A one-file tvOS app that loads WebKit at run time, as the browser does, and serves
// its pages itself (the `probe:` scheme, no network). It asks three questions of the tvOS
// simulator's WebKit:
//
// 1. frames: does a page reach what the browser's page-world script takes at document start by
//    preparing a frame's window before that frame's first document loads? The same three frames
//    as ../2026-12-03-prepared-window-probe (macOS): prepared (a same-origin `src` that answers
//    after 300 ms; the page replaces `Event` and the `messageHandlers` getter in the first empty
//    document's window and sets a mark), control (the same, untouched) and blank-first (no `src`,
//    prepared, then sent to the address). The page-world script is main's video shim, read out of
//    PageFunctions.swift at run time (`fullscreenRequests`, which tells 'native' when the page asks
//    `webkitDisplayingFullscreen`), with a channel made here; beside it a binding like a page-world
//    userscript's, which looks up a handler by a name holding a random token. A client-world
//    listener stops `<channel>session.play` on each window and counts it, as main's `mediaState`
//    does and takes for the user's press.
// 2. event: a page-world listener (as a shim that runs the page's own media session handler for
//    the browser's world would) catches an event the client world dispatches on the window, of a
//    type the page cannot name, and calls a page function at once, or after a microtask. Does the
//    page function read the event's type from `window.event`?
// 3. features: which of WebKit's preference keys a WKWebView can set (`_features`,
//    `_experimentalFeatures`, `_internalDebugFeatures` of WKPreferences) name the initial empty
//    document or user scripts? WebCore's `ShouldInjectUserScriptsInInitialEmptyDocument` is the
//    switch that would give the first empty document the user scripts.
//
// Build: build.sh <simulator-udid>. Run: run.sh <simulator-udid>.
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
    @objc(evaluateJavaScript:inFrame:inContentWorld:completionHandler:)
    func evaluateJavaScript(
        _ source: String, inFrame: AnyObject?, inContentWorld: AnyObject,
        completionHandler: ((Any?, (any Error)?) -> Void)?)
}

@objc protocol PWorld {
    @objc(pageWorld) static var pageWorld: AnyObject { get }
    @objc(defaultClientWorld) static var defaultClientWorld: AnyObject { get }
}

@objc protocol PScript {
    @objc(initWithSource:injectionTime:forMainFrameOnly:inContentWorld:)
    init(source: String, injectionTime: Int, forMainFrameOnly: Bool, inContentWorld: AnyObject)
}

@objc protocol PController {
    @objc(addUserScript:) func addUserScript(_ script: AnyObject)
    @objc(addScriptMessageHandler:contentWorld:name:)
    func add(_ handler: AnyObject, contentWorld: AnyObject, name: String)
}

@objc protocol PConfiguration {
    @objc var userContentController: AnyObject { get }
    @objc(setURLSchemeHandler:forURLScheme:) func setURLSchemeHandler(_ handler: AnyObject?, forURLScheme: String)
}

@objc protocol PTask {
    @objc var request: URLRequest { get }
    @objc(didReceiveResponse:) func didReceive(_ response: URLResponse)
    @objc(didReceiveData:) func didReceive(_ data: Data)
    @objc(didFinish) func didFinish()
}

@objc protocol PMessage {
    @objc var name: String { get }
    @objc var body: Any { get }
}

let webKit = dlopen("/System/Library/Frameworks/WebKit.framework/WebKit", RTLD_NOW)

func adopt<T>(_ name: String, _ proto: Protocol, as: T.Type) -> T {
    let cls: AnyClass = NSClassFromString(name)!
    class_addProtocol(cls, proto)
    return cls as! T
}

func random() -> String { UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased() }

let channel = random()
let handlerName = "__wbUS_\(random())_probe"

/// The text of `public static let <name> = """ … """` in PageFunctions.swift.
func literal(_ name: String, in functions: String) -> String? {
    guard let start = functions.range(of: "public static let \(name) = \"\"\"\n"),
        let end = functions.range(of: "\n        \"\"\"", range: start.upperBound..<functions.endIndex)
    else { return nil }
    let text = String(functions[start.upperBound..<end.lowerBound])
    return text.contains("\\") ? nil : text
}

/// Main's video shim, with only its full-screen half: the media session half is what the fix
/// changes, and 'native' is enough to show the page reading the channel.
func shim(_ fullscreenRequests: String) -> String {
    """
    (function(){
      var apply = Reflect.apply, dispatch = EventTarget.prototype.dispatchEvent, E = Event;
      var channel = "\(channel)";
      function tell(target, kind) {
        return !apply(dispatch, target, [new E(channel + kind, {cancelable: true, composed: true})]);
      }
      (\(fullscreenRequests))(window.HTMLVideoElement && HTMLVideoElement.prototype,
        window.Element && Element.prototype, window.Document && Document.prototype, tell);
    })();
    """
}

/// `UserscriptRuntime.binding`, with a random name as the app makes one.
let binding =
    "let __wbUSHook\(random()) = { __proto__: null, r: null, h: (function () { try {"
    + " var hs = window.webkit && window.webkit.messageHandlers;"
    + " return (hs && hs[\"\(handlerName)\"]) || null; } catch (e) { return null; } })() };\n"

/// `heard` in main's `PageScripts.mediaState`: the client world takes this event for the page's
/// own media session handler having run, which the app counts as the user's press.
let listener = """
    (function(){
      var handler = window.webkit.messageHandlers.heard, channel = "\(channel)";
      window.addEventListener(channel + 'session.play', function(e) {
        e.stopImmediatePropagation();
        handler.postMessage(String(location.href));
      }, true);
    })();
    """

/// For question 2: a page-world listener for `<channel>run.now` and `<channel>run.later`, as a shim
/// would add at document start, calling the page's function `__pageHandler` at once or after a
/// microtask. The page's function notes `window.event`'s type.
let runner = """
    (function(){
      if (window.top !== window) { return; }
      var apply = Reflect.apply, add = EventTarget.prototype.addEventListener, queue = window.queueMicrotask;
      var stop = Event.prototype.stopImmediatePropagation, channel = "\(channel)";
      apply(add, window, [channel + 'run.now', function(e) { apply(stop, e, []); window.__pageHandler('now'); }, true]);
      apply(add, window, [channel + 'run.later', function(e) {
        apply(stop, e, []);
        apply(queue, window, [function() { window.__pageHandler('later'); }]);
      }, true]);
    })();
    """

let page = """
    <!doctype html><meta charset="utf-8"><title>probe</title><body><script>
    window.__events = [];
    window.__pageHandler = function(how) {
      __events.push(how + ': ' + (window.event ? 'window.event.type=' + window.event.type : 'no window.event'));
    };
    function frame(name, src, prepare, blankFirst) {
      return new Promise(function(resolve) {
        var f = document.createElement('iframe'), types = [], names = [], out = {name: name};
        if (!blankFirst) { f.src = src; }
        document.body.appendChild(f);
        var w = f.contentWindow;
        out.firstDocument = String(w.location.href);
        out.shimThereAtOnce = !/\\[native code\\]/.test(Function.prototype.toString.call(
          Object.getOwnPropertyDescriptor(w.HTMLVideoElement.prototype, 'webkitDisplayingFullscreen').get));
        if (prepare) {
          w.__mark = 1;
          var Real = w.Event;
          var Fake = function(type, init) { types.push(String(type)); return new Real(type, init); };
          Fake.prototype = Real.prototype;
          w.Event = Fake;
          try {
            var space = w.webkit, proto = Object.getPrototypeOf(space);
            var real = Object.getOwnPropertyDescriptor(proto, 'messageHandlers').get;
            Object.defineProperty(proto, 'messageHandlers', {configurable: true, get: function() {
              var handlers = real.call(this);
              return new Proxy(handlers, {get: function(t, key) { names.push(String(key)); return t[key]; }});
            }});
          } catch (err) { out.handlersError = String(err); }
        }
        f.addEventListener('load', function() {
          var cw = f.contentWindow;
          if (String(cw.location.href).indexOf('child') < 0) { return; }
          out.markSurvived = cw.__mark === 1;
          try {
            var video = cw.document.createElement('video');
            cw.document.body.appendChild(video);
            Object.getOwnPropertyDescriptor(cw.HTMLVideoElement.prototype, 'webkitDisplayingFullscreen').get.call(video);
          } catch (err) { out.callError = String(err); }
          out.types = types; out.names = names;
          if (types.length) {
            var forged = types[0].replace(/native$/, 'session.play');
            out.forgedCameBack = cw.dispatchEvent(new Event(forged, {cancelable: true}));
          }
          setTimeout(function() { resolve(out); }, 100);
        });
        if (blankFirst) { f.src = src; }
      });
    }
    (async function() {
      var results = [];
      results.push(await frame('prepared', 'probe://site/child?1', true, false));
      results.push(await frame('control', 'probe://site/child?2', false, false));
      results.push(await frame('blank-first', 'probe://site/child?3', true, true));
      window.webkit.messageHandlers.report.postMessage(JSON.stringify(results));
    })();
    </script>
    """
let child = "<!doctype html><meta charset=\"utf-8\"><title>child</title><body>child"

final class Pages: NSObject {
    @objc(webView:startURLSchemeTask:)
    func start(_ webView: AnyObject, task: AnyObject) {
        let task = unsafeBitCast(task, to: PTask.self)
        let url = task.request.url!
        let isChild = url.path == "/child"
        let body = Data((isChild ? child : page).utf8)
        let answer = {
            let response = HTTPURLResponse(
                url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "text/html; charset=utf-8", "Content-Length": String(body.count)])!
            task.didReceive(response)
            task.didReceive(body)
            task.didFinish()
        }
        // The frame's answer comes late, so the page has its first, empty document to prepare.
        if isChild { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: answer) } else { answer() }
    }

    @objc(webView:stopURLSchemeTask:)
    func stop(_ webView: AnyObject, task: AnyObject) {}
}

final class Report: NSObject {
    var heard: [String] = []
    var done: CheckedContinuation<Void, Never>?

    @objc(userContentController:didReceiveScriptMessage:)
    func received(_ controller: AnyObject, message: AnyObject) {
        let message = unsafeBitCast(message, to: PMessage.self)
        if message.name == "heard", let address = message.body as? String {
            heard.append(address)
            return
        }
        guard message.name == "report", let text = message.body as? String,
            let rows = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [[String: Any]]
        else { return }
        for (index, row) in rows.enumerated() {
            let types = row["types"] as? [String] ?? []
            let names = row["names"] as? [String] ?? []
            let forged = heard.contains { $0.hasSuffix("?\(index + 1)") }
            func field(_ key: String) -> String { row[key].map { "\($0)" } ?? "?" }
            var line = "frames \(field("name")): first document \(field("firstDocument")),"
            line += " shim there at once: \(field("shimThereAtOnce")),"
            line += " mark survived the load: \(field("markSurvived")),"
            line += " page read the channel: \(types.contains { $0.hasPrefix(channel) }),"
            line += " page read the handler's name: \(names.contains(handlerName)),"
            line += " client world took the page's forged tell: \(forged)"
            if let error = row["callError"] ?? row["handlersError"] { line += " (\(error))" }
            log(line)
        }
        done?.resume()
        done = nil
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
    let pages = Pages()
    let report = Report()

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        log("WebKit loaded: \(webKit != nil), tvOS \(UIDevice.current.systemVersion)")
        let window = UIWindow(windowScene: scene as! UIWindowScene)
        window.rootViewController = UIViewController()
        window.makeKeyAndVisible()
        self.window = window
        Task { @MainActor in await self.run() }
    }

    func evaluate(_ webView: PWebView, _ source: String, world: AnyObject) async -> String {
        await withCheckedContinuation { continuation in
            webView.evaluateJavaScript(source, inFrame: nil, inContentWorld: world) { value, error in
                continuation.resume(returning: (value as? String) ?? "error: \(String(describing: error))")
            }
        }
    }

    func features() {
        guard let preferences = NSClassFromString("WKPreferences") else { return log("features: no WKPreferences") }
        for list in ["_features", "_experimentalFeatures", "_internalDebugFeatures"] {
            let selector = NSSelectorFromString(list)
            guard (preferences as AnyObject).responds(to: selector),
                let items = (preferences as AnyObject).perform(selector)?.takeUnretainedValue() as? [NSObject]
            else {
                log("features \(list): not answered")
                continue
            }
            let keys = items.compactMap { $0.value(forKey: "key") as? String }
            let matching = keys.filter {
                $0.range(of: "empty|userscript|initial", options: [.regularExpression, .caseInsensitive]) != nil
            }
            log("features \(list): \(keys.count) keys; naming the initial empty document or user scripts: \(matching)")
        }
    }

    func run() async {
        features()
        guard let path = UserDefaults.standard.string(forKey: "functions"),
            let functions = try? String(contentsOfFile: path, encoding: .utf8),
            let fullscreen = literal("fullscreenRequests", in: functions)
        else { return log("no PageFunctions.swift (-functions <path>); done") }
        let worlds = adopt("WKContentWorld", PWorld.self, as: PWorld.Type.self)
        let scriptType = adopt("WKUserScript", PScript.self, as: PScript.Type.self)
        let webViewType = adopt("WKWebView", PWebView.self, as: PWebView.Type.self)
        _ = adopt("WKUserContentController", PController.self, as: AnyClass.self)
        _ = adopt("WKWebViewConfiguration", PConfiguration.self, as: AnyClass.self)
        if let handlerProtocol = objc_getProtocol("WKURLSchemeHandler") {
            class_addProtocol(Pages.self, handlerProtocol)
        }
        if let messageProtocol = objc_getProtocol("WKScriptMessageHandler") {
            class_addProtocol(Report.self, messageProtocol)
        }
        let configuration = (NSClassFromString("WKWebViewConfiguration") as! NSObject.Type).init()
        let access = configuration as! PConfiguration
        access.setURLSchemeHandler(pages, forURLScheme: "probe")
        let controller = access.userContentController as! PController
        controller.add(report, contentWorld: worlds.pageWorld, name: "report")
        controller.add(report, contentWorld: worlds.pageWorld, name: handlerName)
        controller.add(report, contentWorld: worlds.defaultClientWorld, name: "heard")
        for (source, world) in [
            (shim(fullscreen), worlds.pageWorld), (binding, worlds.pageWorld), (runner, worlds.pageWorld),
            (listener, worlds.defaultClientWorld),
        ] {
            controller.addUserScript(
                scriptType.init(source: source, injectionTime: 0, forMainFrameOnly: false, inContentWorld: world))
        }
        let webView = webViewType.init(frame: CGRect(x: 0, y: 0, width: 960, height: 540), configuration: configuration)
        window?.rootViewController?.view.addSubview(webView as! UIView)
        await withCheckedContinuation { continuation in
            report.done = continuation
            _ = webView.load(URLRequest(url: URL(string: "probe://site/")!))
        }
        _ = await evaluate(
            webView,
            "window.dispatchEvent(new Event('\(channel)run.now')); window.dispatchEvent(new Event('\(channel)run.later')); ''",
            world: worlds.defaultClientWorld)
        try? await Task.sleep(nanoseconds: 300_000_000)
        log("event: " + (await evaluate(webView, "JSON.stringify(window.__events)", world: worlds.pageWorld)))
        log("done")
    }
}
