// Opens a page in an offscreen WKWebView, the WebKit and Network framework that Safari on a phone
// uses, so the loader's WebTransport and WebSocket paths can be driven from the Mac without
// touching anyone's Safari (scripts/remote/e2e-secure.mts; from the prototype of 2026-11-08,
// docs/research/2026-11-08-webtransport-remote.md).
//
//   swiftc -O -o <dir>/wk-page scripts/remote/wk-page.swift
//   <dir>/wk-page <url> [--standalone] [--script <file>]
//
// `--standalone` makes the page believe it runs from the Home Screen (`navigator.standalone`), as
// the Home Screen copy of the loader does. `--script` runs a file's JavaScript before the page's own
// scripts: e2e-secure.mts puts a fake TV (fake-tv.mts) in place of WebTransport with it.
//
// Then each line on stdin is the body of an async JavaScript function, run in the page; each
// answer is one JSON line on stdout: {"value": …} or {"error": "…"}. The page's storage lives only
// as long as the process. End of input quits.

import Cocoa
import WebKit

final class Delegate: NSObject, WKNavigationDelegate {
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        print(#"{"event":"navigation failed"}"#)
    }

    func webView(
        _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error
    ) {
        print(#"{"event":"navigation failed"}"#)
    }
}

setvbuf(stdout, nil, _IOLBF, 0)
guard CommandLine.arguments.count > 1, let url = URL(string: CommandLine.arguments[1]) else {
    FileHandle.standardError.write(Data("usage: wk-page <url> [--standalone] [--script <file>]\n".utf8))
    exit(2)
}

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let configuration = WKWebViewConfiguration()
configuration.websiteDataStore = .nonPersistent()
// The window is never shown, so WebKit calls the page hidden, and the loader does not connect from
// a hidden page. Tell the page it is visible instead of putting a window on the Mac's screen.
configuration.userContentController.addUserScript(
    WKUserScript(
        source: """
            Object.defineProperty(document, 'hidden', { get: () => false });
            Object.defineProperty(document, 'visibilityState', { get: () => 'visible' });
            """
                + (CommandLine.arguments.contains("--standalone")
                    ? "Object.defineProperty(navigator, 'standalone', { get: () => true });" : ""),
        injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .page))
if let flag = CommandLine.arguments.firstIndex(of: "--script"), flag + 1 < CommandLine.arguments.count,
    let source = try? String(contentsOfFile: CommandLine.arguments[flag + 1], encoding: .utf8)
{
    configuration.userContentController.addUserScript(
        WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .page))
}
let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 400, height: 800), configuration: configuration)
let delegate = Delegate()
webView.navigationDelegate = delegate
let window = NSWindow(contentRect: webView.frame, styleMask: [.borderless], backing: .buffered, defer: false)
window.contentView = webView
webView.load(URLRequest(url: url))

func answer(_ object: [String: Any]) {
    let data = (try? JSONSerialization.data(withJSONObject: object, options: [.fragmentsAllowed])) ?? Data("{}".utf8)
    print(String(decoding: data, as: UTF8.self))
}

Thread.detachNewThread {
    while let line = readLine() {
        let semaphore = DispatchSemaphore(value: 0)
        DispatchQueue.main.async {
            webView.callAsyncJavaScript(line, arguments: [:], in: nil, in: .page) { result in
                switch result {
                case .success(let value):
                    answer(["value": value is NSNull ? NSNull() : value])
                case .failure(let error):
                    answer(["error": "\(error)"])
                }
                semaphore.signal()
            }
        }
        semaphore.wait()
    }
    exit(0)
}
app.run()
