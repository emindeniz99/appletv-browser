// Throwaway measuring probe for docs/audits/2026-12-03-review-since-1116.md, finding M1. Not part
// of the app. A command-line program for the Mac: it opens a WKWebView on pages it serves itself
// (the `probe:` scheme, no network) and asks one question:
//
//   Can a page read what the browser's page-world scripts capture at document start, by preparing
//   a frame's window before that frame's first document loads?
//
// The web view gets, as the app's web views do:
// - the video shim, built here from the app's own sources exactly as `PageScripts.videoShim`
//   builds it (the two functions are read out of PageFunctions.swift at run time), in the page's
//   world of every frame at document start, with a channel made at random;
// - a script like a page-world userscript's binding (`UserscriptRuntime.binding`), which looks up
//   a handler whose name holds a random token;
// - in WebKit's client world, the listener `PageScripts.mediaState` sets for the media session
//   chain's tell (`heard`): it stops an event of type channel + 'session.play' on the window and
//   posts to a handler only that world has. In the app that message counts as a Play/Pause press.
//
// The page makes three frames of its own origin:
// - prepared: an iframe whose `src` answers after 300 ms. Before that answer the page replaces
//   `Event` and the `messageHandlers` getter in the frame's window (still the first, empty
//   document's), and sets a mark on it.
// - control: the same frame, untouched.
// - blank-first: an iframe with no `src` (WebKit loads about:blank into it at once), prepared the
//   same way, and only then sent to the same address.
//
// After each load the page calls the shim's `webkitDisplayingFullscreen` getter on a video of that
// frame and reports what its replacements saw. With a type it read, it then sends the tell itself
// (`session.play`) on that frame's window. The probe prints whether the mark survived the load,
// whether the page read the channel and the handler's name, and whether the client world took the
// page's own event for the shim's.
//
// Run: run.sh (from anywhere). It needs only the Mac's own WebKit and Swift.
import Foundation
import WebKit

let arguments = CommandLine.arguments
guard arguments.count == 2, let functions = try? String(contentsOfFile: arguments[1], encoding: .utf8) else {
    print("usage: Probe <path to PageFunctions.swift>")
    exit(2)
}

/// The text of `public static let <name> = """ … """` in PageFunctions.swift. Neither function
/// read here holds a backslash, so the literal is the JavaScript as it is.
func literal(_ name: String) -> String {
    guard let start = functions.range(of: "public static let \(name) = \"\"\"\n"),
        let end = functions.range(of: "\n        \"\"\"", range: start.upperBound..<functions.endIndex)
    else {
        print("PageFunctions.\(name) not found")
        exit(2)
    }
    let text = String(functions[start.upperBound..<end.lowerBound])
    precondition(!text.contains("\\"), "\(name) holds an escape this probe does not read")
    return text
}

func random() -> String { UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased() }

let channel = random()
let token = random()
let handlerName = "__wbUS_\(token)_probe"
// PageScripts.videoShim, line for line.
let shim = """
    (function(){
      var apply = Reflect.apply, dispatch = EventTarget.prototype.dispatchEvent, E = Event;
      var channel = "\(channel)";
      function tell(target, kind) {
        return !apply(dispatch, target, [new E(channel + kind, {cancelable: true, composed: true})]);
      }
      (\(literal("fullscreenRequests")))(window.HTMLVideoElement && HTMLVideoElement.prototype,
        window.Element && Element.prototype, window.Document && Document.prototype, tell);
      (\(literal("mediaSessionChain")))(window.MediaSession && MediaSession.prototype, window, tell);
    })();
    """
// UserscriptRuntime.binding, with a random name as the app makes one.
let binding =
    "let __wbUSHook\(random()) = { __proto__: null, r: null, h: (function () { try {"
    + " var hs = window.webkit && window.webkit.messageHandlers;"
    + " return (hs && hs[\"\(handlerName)\"]) || null; } catch (e) { return null; } })() };\n"

// `heard` in PageScripts.mediaState, with the probe's handler in place of `tell`.
let listener = """
    (function(){
      var handler = window.webkit.messageHandlers.heard, channel = "\(channel)";
      window.addEventListener(channel + 'session.play', function(e) {
        e.stopImmediatePropagation();
        handler.postMessage(String(location.href));
      }, true);
    })();
    """

let page = """
    <!doctype html><meta charset="utf-8"><title>probe</title><body><script>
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
          // With the type read, the page sends the media session chain's tell itself.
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

final class Pages: NSObject, WKURLSchemeHandler {
    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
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
    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {}
}

final class Report: NSObject, WKScriptMessageHandler {
    /// The frames whose client world heard a tell, by address.
    var heard: [String] = []

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        if message.name == "heard", let address = message.body as? String {
            heard.append(address)
            return
        }
        guard message.name == "report", let text = message.body as? String,
            let rows = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [[String: Any]]
        else { return }
        var leaked = false
        for row in rows {
            let types = row["types"] as? [String] ?? []
            let names = row["names"] as? [String] ?? []
            let readChannel = types.contains { $0.hasPrefix(channel) }
            let readHandler = names.contains(handlerName)
            let forged = heard.contains { $0.hasSuffix("?\(rows.firstIndex { ($0["name"] as? String) == (row["name"] as? String) }! + 1)") }
            leaked = leaked || readChannel || readHandler
            print(
                "\(row["name"] ?? "?"): first document \(row["firstDocument"] ?? "?"),"
                    + " shim there at once: \(row["shimThereAtOnce"] ?? "?"),"
                    + " mark survived the load: \(row["markSurvived"] ?? "?"),"
                    + " page read the channel: \(readChannel), page read the handler's name: \(readHandler),"
                    + " client world took the page's forged tell: \(forged)"
                    + ((row["callError"] ?? row["handlersError"]).map { " (\($0))" } ?? ""))
        }
        print(leaked ? "RESULT: a prepared window gives the page the launch's names" : "RESULT: nothing read")
        exit(leaked ? 1 : 0)
    }
}

let configuration = WKWebViewConfiguration()
configuration.setURLSchemeHandler(Pages(), forURLScheme: "probe")
let controller = configuration.userContentController
let report = Report()
// The report handler is the probe's own; `handlerName` stands for a page-world userscript's.
controller.add(report, contentWorld: .page, name: "report")
controller.add(report, contentWorld: .page, name: handlerName)
controller.addUserScript(WKUserScript(source: shim, injectionTime: .atDocumentStart, forMainFrameOnly: false))
controller.addUserScript(WKUserScript(source: binding, injectionTime: .atDocumentStart, forMainFrameOnly: false))
controller.add(report, contentWorld: .defaultClient, name: "heard")
controller.addUserScript(
    WKUserScript(source: listener, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .defaultClient))
let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 800, height: 600), configuration: configuration)
let version = ProcessInfo.processInfo.operatingSystemVersionString
print("macOS \(version), WebKit \(Bundle(for: WKWebView.self).infoDictionary?["CFBundleVersion"] ?? "?")")
webView.load(URLRequest(url: URL(string: "probe://site/")!))
DispatchQueue.main.asyncAfter(deadline: .now() + 20) {
    print("RESULT: no report in 20 s")
    exit(3)
}
RunLoop.main.run()
