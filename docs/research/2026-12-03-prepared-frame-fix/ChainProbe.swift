// Throwaway measuring probe for docs/bugs/2026-12-03-prepared-frame-reads-launch-names.md. Not part
// of the app. A command-line program for the Mac: a WKWebView on a page it serves itself (the
// `probe:` scheme), with the media session chain as the fix runs it, to say what a site with its
// own media session handlers sees and how much later its handler runs.
//
// - The page's world gets the shim's half: `PageFunctions.mediaSessionChain`, read out of
//   PageFunctions.swift at run time, called as `PageScripts.videoShim` calls it (`tell`, `listen`
//   and `later` as there).
// - The client world gets `mediaState`'s half: it sets its own `play` handler at document start,
//   hears 'session.set.play', and its handler sends 'session.run.play' on the window when the page
//   has one. On the Mac nothing sends a MediaRemote command, so the probe calls the function it
//   set, as WebKit would on a press (`__press`), 300 times.
// - The page sets its own `play` handler, which notes the time, `this`, its argument and
//   `window.event`; once it throws, to see where the error goes.
//
// It prints whether each press ran the page's handler within the clock's step (1 ms in WebKit), the
// time per press of 20 000 presses in one task with the page's handler and without one, and what
// the page's handler saw.
//
// Run: chain-run.sh (from anywhere). It needs only the Mac's own WebKit and Swift.
import Foundation
import WebKit

let arguments = CommandLine.arguments
guard arguments.count == 2, let functions = try? String(contentsOfFile: arguments[1], encoding: .utf8) else {
    print("usage: ChainProbe <path to PageFunctions.swift>")
    exit(2)
}

func literal(_ name: String) -> String {
    guard let start = functions.range(of: "public static let \(name) = \"\"\"\n"),
        let end = functions.range(of: "\n        \"\"\"", range: start.upperBound..<functions.endIndex)
    else {
        print("PageFunctions.\(name) not found")
        exit(2)
    }
    return String(functions[start.upperBound..<end.lowerBound])
}

let channel = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()

// PageScripts.videoShim's media session half, line for line.
let shim = """
    (function(){
      var apply = Reflect.apply, target = EventTarget.prototype, dispatch = target.dispatchEvent;
      var add = target.addEventListener, E = Event, stop = E.prototype.stopImmediatePropagation;
      var queue = window.queueMicrotask;
      var channel = "\(channel)";
      function tell(target, kind) {
        return !apply(dispatch, target, [new E(channel + kind, {cancelable: true, composed: true})]);
      }
      function listen(kind, then) {
        apply(add, window, [channel + kind, function(e) { apply(stop, e, []); then(); }, true]);
      }
      function later(then) { apply(queue, window, [then]); }
      (\(literal("mediaSessionChain")))(window.MediaSession && MediaSession.prototype, window, tell, listen, later);
    })();
    """

// PageScripts.mediaState's play handler and the two events it hears, with the start time noted.
let client = """
    (function(){
      var session = navigator.mediaSession, channel = "\(channel)", page = false;
      window.__started = [];
      function heard(kind, then) {
        window.addEventListener(channel + kind, function(e) { e.stopImmediatePropagation(); then(); }, true);
      }
      function browsers() {
        window.__started.push(performance.now());
        if (page) { window.dispatchEvent(new Event(channel + 'session.run.play')); }
      }
      session.setActionHandler('play', browsers);
      window.__press = browsers;
      // `n` presses in one task, and the time per press once every microtask they queued has run
      // (performance.now() is coarse, 1 ms in WebKit, so one press cannot be timed alone).
      window.__bench = function(n) {
        var t0 = performance.now();
        for (var i = 0; i < n; i++) { browsers(); }
        queueMicrotask(function() { window.__perPress = (performance.now() - t0) / n * 1000; });
      };
      heard('session.set.play', function() { page = true; });
      heard('session.unset.play', function() { page = false; });
    })();
    """

let page = """
    <!doctype html><meta charset="utf-8"><title>chain</title><body><script>
    window.__ran = []; window.__seen = null; window.__errors = [];
    window.addEventListener('error', function(e) { __errors.push(String(e.message)); });
    var throwOnce = false;
    navigator.mediaSession.setActionHandler('play', function(details) {
      __ran.push(performance.now());
      if (!__seen) {
        __seen = {self: this === undefined ? 'undefined' : String(this), details: JSON.stringify(details),
                  event: window.event === undefined ? 'undefined' : String(window.event && window.event.type)};
      }
      if (throwOnce) { throwOnce = false; throw new Error('the page handler threw'); }
    });
    </script>
    """

final class Pages: NSObject, WKURLSchemeHandler {
    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        let body = Data(page.utf8)
        task.didReceive(
            HTTPURLResponse(
                url: task.request.url!, statusCode: 200, httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "text/html; charset=utf-8"])!)
        task.didReceive(body)
        task.didFinish()
    }
    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {}
}

final class Loaded: NSObject, WKNavigationDelegate {
    var done: (() -> Void)?
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { done?() }
}

let configuration = WKWebViewConfiguration()
let pages = Pages()
configuration.setURLSchemeHandler(pages, forURLScheme: "probe")
let controller = configuration.userContentController
controller.addUserScript(WKUserScript(source: shim, injectionTime: .atDocumentStart, forMainFrameOnly: false))
controller.addUserScript(
    WKUserScript(source: client, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .defaultClient))
let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 800, height: 600), configuration: configuration)
let loaded = Loaded()
webView.navigationDelegate = loaded

@MainActor
func evaluate(_ source: String, in world: WKContentWorld) async -> Any? {
    try? await webView.evaluateJavaScript(source, in: nil, contentWorld: world)
}

loaded.done = {
    Task { @MainActor in
        print("macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
        for _ in 0..<300 { _ = await evaluate("__press(); 0", in: .defaultClient) }
        _ = await evaluate("throwOnce = true; 0", in: .page)
        _ = await evaluate("__press(); 0", in: .defaultClient)
        let started = await evaluate("JSON.stringify(__started)", in: .defaultClient) as? String ?? "[]"
        let ran = await evaluate("JSON.stringify(__ran)", in: .page) as? String ?? "[]"
        let a = (try? JSONDecoder().decode([Double].self, from: Data(started.utf8))) ?? []
        let b = (try? JSONDecoder().decode([Double].self, from: Data(ran.utf8))) ?? []
        let delays = zip(a, b).map { $1 - $0 }
        print(
            "\(a.count) presses, each in its own task: the page's handler ran \(b.count) times, "
                + "\(delays.filter { $0 > 1 }.count) of them more than 1 ms (the clock's step) after the browser's")
        // The same presses timed in bulk, with the page's handler and without one.
        _ = await evaluate("__bench(20000); 0", in: .defaultClient)
        let with = await evaluate("__perPress", in: .defaultClient) as? Double ?? -1
        _ = await evaluate("navigator.mediaSession.setActionHandler('play', null); 0", in: .page)
        _ = await evaluate("__bench(20000); 0", in: .defaultClient)
        let without = await evaluate("__perPress", in: .defaultClient) as? Double ?? -1
        print(
            String(format: "per press, in microseconds: %.2f with the page's handler, %.2f without one", with, without))
        print("the page's handler saw: " + (await evaluate("JSON.stringify(__seen)", in: .page) as? String ?? "?"))
        print("errors the page heard: " + (await evaluate("JSON.stringify(__errors)", in: .page) as? String ?? "?"))
        exit(0)
    }
}
webView.load(URLRequest(url: URL(string: "probe://site/")!))
DispatchQueue.main.asyncAfter(deadline: .now() + 30) {
    print("no result in 30 s")
    exit(3)
}
RunLoop.main.run()
