// Which document rules reach a window another site opens, in this Mac's WebKit
// (docs/bugs/2027-01-02-popup-rules-block-frames.md). A page on 127.0.0.1 opens localhost in a
// window and in a frame, under one rule at a time. Needs the test server:
//
//   xcrun swiftc -O -o <dir>/windows docs/research/2027-01-02-popup-rules/windows.swift
//   <dir>/windows 8000   # scripts/test-server.py --port 8000
import AppKit
import WebKit

let port = CommandLine.arguments[1]
let target = "http://localhost:\(port)/popup-rules/popup"

@MainActor final class Opener: NSObject, WKUIDelegate {
    var window: WKWebView?
    func webView(
        _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
        for action: WKNavigationAction, windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        window = WKWebView(frame: webView.frame, configuration: configuration)
        return window
    }
}

@MainActor func reach(_ name: String, _ extra: String, path: String = "popup", folder: URL) async throws {
    let json = """
        [{"trigger": {"url-filter": "/popup-rules/\(path)", "resource-type": ["document"]\(extra)}, "action": {"type": "block"}}]
        """
    let list = try await WKContentRuleListStore(url: folder)!
        .compileContentRuleList(forIdentifier: "list", encodedContentRuleList: json)
    let configuration = WKWebViewConfiguration()
    configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
    configuration.userContentController.add(list!)
    let opener = Opener()
    let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 400, height: 300), configuration: configuration)
    view.uiDelegate = opener
    view.load(URLRequest(url: URL(string: "http://127.0.0.1:\(port)/popup-rules/plain")!))
    repeat { try await Task.sleep(for: .milliseconds(100)) } while view.isLoading
    let frame = try await view.callAsyncJavaScript(
        """
        window.open(target);
        return await new Promise(done => {
            addEventListener('message', e => { if (e.data.kind == 'popup') done('loads'); });
            const f = document.createElement('iframe'); f.src = target; document.body.append(f);
            setTimeout(() => done('blocked'), 4000);
        });
        """, arguments: ["target": target], contentWorld: .page)
    try await Task.sleep(for: .seconds(2))
    let title = opener.window?.title ?? ""
    print("\(name): frame \(frame ?? "?"), window \(opener.window == nil ? "never opened" : title.isEmpty ? "blocked" : "loads")")
}

NSApplication.shared.setActivationPolicy(.prohibited)
Task { @MainActor in
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let top = #", "load-context": ["top-frame"]"#
    do {
        // The control: a rule for another address must let both load.
        try await reach("a rule for another address", "", path: "other", folder: folder)
        for (name, extra) in [
            ("||x^$popup", ""), ("||x^$popup,third-party", #", "load-type": ["third-party"]"#),
            ("||x^$popup,domain=opener", #", "if-domain": ["127.0.0.1"]"#),
        ] {
            try await reach("\(name), before", extra, folder: folder)
            try await reach("\(name), top-frame", extra + top, folder: folder)
        }
    } catch {
        print("failed: \(error)")
    }
    try? FileManager.default.removeItem(at: folder)
    exit(0)
}
NSApplication.shared.run()
