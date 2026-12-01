// Throwaway measuring probe for docs/bugs/2026-11-21-video-bridge-names-identify-browser.md. Not
// part of the app. A one-file tvOS app that loads WebKit at run time, as the browser does, and
// opens server.py's /m in a WKWebView once per setup:
//
// - native: no script and no handler of the probe's (what WebKit itself shows a page);
// - page: a page-world shim (it replaces webkitEnterFullscreen with a method that dispatches an
//   event of a random type at the video), a page-world script message handler, and a client-world
//   script that listens for that type, stops it and cancels it;
// - client: the same without the page-world handler, a handler in the client world instead;
// - patch: client, with Function.prototype.toString replaced to show the shim as native;
// - pipoff: native, with the configuration's allowsPictureInPictureMediaPlayback off;
// - shadow: client, but the shim's event is a composed CustomEvent with a string detail, and a
//   second listener runs in a world that may read closed shadow roots; the page calls
//   webkitEnterFullscreen on videos inside an open and a closed shadow root;
// - fullscreen: client, with element full screen on; the page's world asks for full screen on the
//   video's box (as the app's own script would, so with a user gesture), leaves it, asks again from
//   a timer 1.5 s later (no gesture), then asks in the same-origin frame; the client world notes
//   each change and error event in every frame.
//
// After each load it logs what the page's own first script recorded (server.py, window.__R) and
// what the client-world script saw (window.__C there).
// Build: build.sh <simulator-udid>. Run: run.sh <simulator-udid> [seconds] [-only <setup>].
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
        _ source: String, inFrame: AnyObject?, inContentWorld: AnyObject, completionHandler: ((Any?, (any Error)?) -> Void)?)
    @objc var navigationDelegate: AnyObject? { get set }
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

let webKit = dlopen("/System/Library/Frameworks/WebKit.framework/WebKit", RTLD_NOW)

func adopt<T>(_ name: String, _ proto: Protocol, as: T.Type) -> T {
    let cls: AnyClass = NSClassFromString(name)!
    class_addProtocol(cls, proto)
    return cls as! T
}

final class Delegate: NSObject {
    var finished: CheckedContinuation<Void, Never>?

    @objc(webView:didFinishNavigation:)
    func finishedLoad(_ webView: AnyObject, navigation: AnyObject?) {
        finished?.resume()
        finished = nil
    }
}

final class Handler: NSObject {
    @objc(userContentController:didReceiveScriptMessage:)
    func received(_ controller: AnyObject, message: AnyObject) {}
}

/// The page-world shim: webkitEnterFullscreen dispatches `<token>v` at the video, cancelable, and
/// keeps whether it came back cancelled. With `patch`, Function.prototype.toString shows the shim
/// and itself as native code.
func shim(token: String, patch: Bool, composed: Bool = false) -> String {
    let patchSource =
        patch
        ? #"""
          var native = Function.prototype.toString, fakes = new WeakMap();
          var patched = {toString() { var s = fakes.get(this); return s !== undefined ? s : apply(native, this, arguments); }}.toString;
          fakes.set(patched, 'function toString() {\n    [native code]\n}');
          fakes.set(methods.webkitEnterFullscreen, 'function webkitEnterFullscreen() {\n    [native code]\n}');
          Object.defineProperty(Function.prototype, 'toString', {value: patched, writable: true, enumerable: false, configurable: true});
          """# : ""
    return """
        (function(){
          try { sessionStorage.setItem('order', (sessionStorage.getItem('order') || '') + 'P' + (window.top === window ? 't ' : 'f ')); } catch (e) {}
          var T = '\(token)', apply = Reflect.apply, dispatch = EventTarget.prototype.dispatchEvent, E = Event;
          var vp = window.HTMLVideoElement && HTMLVideoElement.prototype;
          if (!vp) { return; }
          var rec = [];
          var methods = {webkitEnterFullscreen() {
            var done = apply(dispatch, this, [\(composed ? "new CustomEvent(T + 'v', {cancelable: true, composed: true, detail: 'D:' + this.id})" : "new E(T + 'v', {cancelable: true})")]);
            rec.push(done ? 'not cancelled' : 'cancelled');
          }};
          vp.webkitEnterFullscreen = methods.webkitEnterFullscreen;
          Object.defineProperty(window, '__probeShim', {value: rec});
          window.__pmark = 1;
          \(patchSource)
        })();
        """
}

/// A listener that only records what it sees of the shim's event, for the shadow setup: the
/// target, the first node of the composed path, the detail, and whether the host's shadow root
/// is readable from this world.
func recorder(token: String, world: String) -> String {
    """
    (function(){
      var C = window.__S = window.__S || [];
      window.addEventListener('\(token)v', function (e) {
        var t = e.target, p = e.composedPath(), first = p[0];
        C.push('\(world): target=' + (t.id || t.nodeName) + ' path0=' + (first && (first.id || first.nodeName)) + ' len=' + p.length
          + ' detail=' + e.detail + ' shadowRoot=' + (t.shadowRoot ? 'readable' : 'null'));
      }, true);
    })();
    """
}

/// The client-world listener: stops and cancels `<token>v`, and keeps what it saw of the target.
/// After the load it lists every frame's client-world mark, as read from the main frame. It also
/// notes every full-screen change and error event in its frame, with the time since the page asked
/// (`window.__asked`, set by the probe's own request below) and what full screen holds then.
func listener(token: String) -> String {
    """
    (function(){
      try { sessionStorage.setItem('order', (sessionStorage.getItem('order') || '') + 'C' + (window.top === window ? 't ' : 'f ')); } catch (e) {}
      window.__cmark = location.pathname || location.href;
      var C = window.__C = {seen: [], fs: []};
      ['fullscreenchange', 'webkitfullscreenchange', 'fullscreenerror', 'webkitfullscreenerror'].forEach(function (type) {
        document.addEventListener(type, function (e) {
          var t = e.target, el = document.fullscreenElement || document.webkitFullscreenElement;
          C.fs.push(location.pathname + ' ' + type + ' target=' + (t.id || t.nodeName) + ' element=' + (el ? el.id || el.nodeName : 'none')
            + ' ms=' + (window.top.__asked ? Date.now() - window.top.__asked : -1));
        }, true);
      });
      window.addEventListener('\(token)v', function (e) {
        e.stopImmediatePropagation(); e.preventDefault();
        var t = e.target;
        C.seen.push((t && t.tagName) + ' same=' + (t === document.getElementById('v')) + ' muted=' + (t && t.muted));
      }, true);
      window.addEventListener('load', function () {
        setTimeout(function () {
          var out = [];
          for (var i = 0; i < frames.length; i++) { try { out.push(String(frames[i].__cmark)); } catch (e) { out.push('err ' + e.message); } }
          C.frames = out;
          C.webkit = typeof window.webkit;
        }, 1500);
      });
    })();
    """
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
    var root: UIViewController!
    var base = "http://127.0.0.1:8791"
    let delegate = Delegate()
    let handler = Handler()

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        log("WebKit loaded: \(webKit != nil)")
        if let port = UserDefaults.standard.string(forKey: "port") { base = "http://127.0.0.1:\(port)" }
        let window = UIWindow(windowScene: scene as! UIWindowScene)
        root = UIViewController()
        window.rootViewController = root
        window.makeKeyAndVisible()
        self.window = window
        Task { @MainActor in await self.run() }
    }

    func pause(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)) }

    func evaluate(_ webView: PWebView, _ source: String, world: AnyObject) async -> String {
        await withCheckedContinuation { continuation in
            webView.evaluateJavaScript(source, inFrame: nil, inContentWorld: world) { value, error in
                continuation.resume(returning: (value as? String) ?? "error: \(String(describing: error))")
            }
        }
    }

    func run() async {
        let worlds = adopt("WKContentWorld", PWorld.self, as: PWorld.Type.self)
        let scriptType = adopt("WKUserScript", PScript.self, as: PScript.Type.self)
        let webViewType = adopt("WKWebView", PWebView.self, as: PWebView.Type.self)
        let only = UserDefaults.standard.string(forKey: "only")
        for setup in ["native", "page", "client", "patch", "pipoff", "shadow", "fullscreen"] where only == nil || only == setup {
            let token = "t" + UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12).lowercased()
            let configuration = (NSClassFromString("WKWebViewConfiguration") as! NSObject.Type).init()
            configuration.setValue(true, forKey: "allowsInlineMediaPlayback")
            configuration.setValue(0, forKey: "mediaTypesRequiringUserActionForPlayback")
            if setup == "pipoff" {
                let has = configuration.responds(to: NSSelectorFromString("setAllowsPictureInPictureMediaPlayback:"))
                log("\(setup): configuration takes allowsPictureInPictureMediaPlayback: \(has)")
                if has { configuration.setValue(false, forKey: "allowsPictureInPictureMediaPlayback") }
            }
            if setup == "fullscreen" {
                let preferences = configuration.value(forKey: "preferences") as! NSObject
                preferences.setValue(true, forKey: "elementFullscreenEnabled")
            }
            let controllerObject = configuration.value(forKey: "userContentController") as AnyObject
            class_addProtocol(object_getClass(controllerObject)!, PController.self)
            let controller = controllerObject as! PController
            if setup == "shadow" {
                controller.addUserScript(
                    scriptType.init(
                        source: shim(token: token, patch: false, composed: true), injectionTime: 0,
                        forMainFrameOnly: false, inContentWorld: worlds.pageWorld))
                controller.addUserScript(
                    scriptType.init(
                        source: recorder(token: token, world: "client"), injectionTime: 0, forMainFrameOnly: false,
                        inContentWorld: worlds.defaultClientWorld))
                if let closed = closedAccessWorld() {
                    controller.addUserScript(
                        scriptType.init(
                            source: recorder(token: token, world: "closed-access"), injectionTime: 0,
                            forMainFrameOnly: false, inContentWorld: closed))
                } else {
                    log("shadow: no world with closed shadow root access")
                }
            }
            if ["page", "client", "patch", "fullscreen"].contains(setup) {
                controller.addUserScript(
                    scriptType.init(
                        source: shim(token: token, patch: setup == "patch"), injectionTime: 0, forMainFrameOnly: false,
                        inContentWorld: worlds.pageWorld))
                controller.addUserScript(
                    scriptType.init(
                        source: listener(token: token), injectionTime: 0, forMainFrameOnly: false,
                        inContentWorld: worlds.defaultClientWorld))
                if setup == "page" {
                    controller.add(handler, contentWorld: worlds.pageWorld, name: "probe")
                } else {
                    controller.add(handler, contentWorld: worlds.defaultClientWorld, name: "probe")
                }
            }
            let webView = webViewType.init(
                frame: CGRect(x: 60, y: 60, width: 1800, height: 960), configuration: configuration)
            webView.navigationDelegate = delegate
            root.view.addSubview(webView as! UIView)
            await withCheckedContinuation { continuation in
                delegate.finished = continuation
                _ = webView.load(URLRequest(url: URL(string: "\(base)/m?cfg=\(setup)&t=\(token)")!))
            }
            await pause(4)
            if setup == "fullscreen" { await fullScreenSteps(webView, worlds: worlds) }
            if setup == "shadow" {
                _ = await evaluate(
                    webView,
                    "var oh = document.createElement('div'); oh.id = 'openHost'; document.body.appendChild(oh);"
                        + " var or = oh.attachShadow({mode: 'open'}); or.innerHTML = '<video id=ov></video>';"
                        + " var ch = document.createElement('div'); ch.id = 'closedHost'; document.body.appendChild(ch);"
                        + " var cr = ch.attachShadow({mode: 'closed'}); cr.innerHTML = '<video id=cv2></video>';"
                        + " or.getElementById('ov').webkitEnterFullscreen(); cr.getElementById('cv2').webkitEnterFullscreen();"
                        + " document.getElementById('v').webkitEnterFullscreen(); ''", world: worlds.pageWorld)
                log("shadow client: " + (await evaluate(webView, "JSON.stringify(window.__S)", world: worlds.defaultClientWorld)))
                if let closed = closedAccessWorld() {
                    log("shadow closed-access: " + (await evaluate(webView, "JSON.stringify(window.__S)", world: closed)))
                }
            }
            log("\(setup) page: " + (await evaluate(webView, "JSON.stringify(window.__R)", world: worlds.pageWorld)))
            log(
                "\(setup) client: "
                    + (await evaluate(webView, "JSON.stringify(window.__C || null)", world: worlds.defaultClientWorld)))
            (webView as! UIView).removeFromSuperview()
        }
        log("done")
    }

    var closedWorld: AnyObject?
    /// A world made with `allowAccessingClosedShadowRoots` (tvOS 27), as the browser's pointer world.
    func closedAccessWorld() -> AnyObject? {
        if let closedWorld { return closedWorld }
        guard let configurationClass = NSClassFromString("WKContentWorldConfiguration") as? NSObject.Type,
            let worldClass = NSClassFromString("WKContentWorld") as? NSObject.Type
        else { return nil }
        let configuration = configurationClass.init()
        configuration.setValue(true, forKey: "allowAccessingClosedShadowRoots")
        let selector = NSSelectorFromString("worldWithConfiguration:")
        guard worldClass.responds(to: selector) else { return nil }
        closedWorld = worldClass.perform(selector, with: configuration)?.takeUnretainedValue()
        return closedWorld
    }

    func fullScreenSteps(_ webView: PWebView, worlds: PWorld.Type) async {
        let page = worlds.pageWorld, client = worlds.defaultClientWorld
        let box = "document.getElementById('box')"
        _ = await evaluate(webView, "window.__asked = Date.now(); ''", world: client)
        _ = await evaluate(
            webView,
            "\(box).requestFullscreen().then(function () { __R.fsAsked = 'resolved'; }, function (e) { __R.fsAsked = e.name; }); ''",
            world: page)
        await pause(2.5)
        _ = await evaluate(webView, "document.exitFullscreen(); ''", world: page)
        await pause(2)
        _ = await evaluate(webView, "window.__asked = Date.now() + 1500; ''", world: client)
        _ = await evaluate(
            webView,
            "setTimeout(function () { \(box).requestFullscreen().then(function () { __R.fsTimer = 'resolved'; },"
                + " function (e) { __R.fsTimer = e.name + ': ' + e.message; }); }, 1500); ''", world: page)
        await pause(4)
        _ = await evaluate(webView, "if (document.fullscreenElement) { document.exitFullscreen(); } ''", world: page)
        await pause(2)
        _ = await evaluate(webView, "window.__asked = Date.now(); ''", world: client)
        _ = await evaluate(
            webView,
            "document.querySelector('iframe[src=\"/child\"]').contentDocument.getElementById('cbox').requestFullscreen()"
                + ".then(function () { __R.fsFrame = 'resolved'; }, function (e) { __R.fsFrame = e.name; }); ''",
            world: page)
        await pause(2.5)
        _ = await evaluate(webView, "if (document.fullscreenElement) { document.exitFullscreen(); } ''", world: page)
        await pause(2)
        log(
            "fullscreen events: "
                + (await evaluate(
                    webView,
                    "JSON.stringify({top: window.__C.fs, child: document.querySelector('iframe[src=\"/child\"]').contentWindow.__C.fs})",
                    world: client)))
    }
}
