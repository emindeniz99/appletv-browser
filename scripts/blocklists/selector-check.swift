// Which CSS selectors WebKit rejects, asked of WebKit itself: an offscreen WKWebView on the Mac
// runs `document.querySelector` on each, which throws for a selector its parser cannot read.
// WebKit's content blocker drops a `css-display-none` rule whose selector list does not parse
// ("Skip rules with invalid selectors", WebCore's ContentExtensionParser.cpp), and the converter
// joins up to 250 selectors of the same sites into one such rule, so one bad selector hides none
// of the others. compare.mts uses this to count them (docs/testing.md).
//
//   xcrun swiftc -O -o <dir>/selector-check scripts/blocklists/selector-check.swift
//   <dir>/selector-check <selectors.json> <invalid.json>
//
// The input is a JSON array of strings; the output a JSON array of the indices WebKit rejected.
// The content blocker parses in quirks mode and querySelector in the page's mode; the page here
// has no doctype, so it is in quirks mode too.

import Cocoa
import WebKit

setvbuf(stdout, nil, _IOLBF, 0)
let arguments = CommandLine.arguments
guard arguments.count == 3 else {
    FileHandle.standardError.write(Data("usage: selector-check <selectors.json> <invalid.json>\n".utf8))
    exit(2)
}
let selectors = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: arguments[1])))
let output = URL(fileURLWithPath: arguments[2])

final class Loader: NSObject, WKNavigationDelegate {
    var done: (() -> Void)?
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { done?() }
}

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let configuration = WKWebViewConfiguration()
configuration.websiteDataStore = .nonPersistent()
let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: configuration)
let loader = Loader()
webView.navigationDelegate = loader
loader.done = {
    let script = """
        const bad = [];
        selectors.forEach((s, i) => { try { document.querySelector(s); } catch (e) { bad.push(i); } });
        return bad;
        """
    webView.callAsyncJavaScript(script, arguments: ["selectors": selectors], in: nil, in: .page) { result in
        switch result {
        case .success(let value):
            do {
                try JSONSerialization.data(withJSONObject: value as? [Any] ?? []).write(to: output)
                exit(0)
            } catch {
                FileHandle.standardError.write(Data("selector-check: \(error)\n".utf8))
                exit(1)
            }
        case .failure(let error):
            FileHandle.standardError.write(Data("selector-check: \(error)\n".utf8))
            exit(1)
        }
    }
}
webView.loadHTMLString("<html><body></body></html>", baseURL: nil)
app.run()
