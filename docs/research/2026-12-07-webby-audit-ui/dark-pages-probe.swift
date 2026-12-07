// Probe: what getComputedStyle(body).backgroundColor serialises to in this Mac's WebKit, and what
// Dark Pages' lum() and ownDark() (DarkPagesStyle.swift, copied below) decide for it.
//
//   swiftc -o /tmp/dark-pages-probe docs/research/2026-12-07-webby-audit-ui/dark-pages-probe.swift
//   /tmp/dark-pages-probe
//
// Results of 2026-12-07 are in ../2026-12-07-webby-audit-ui.md (finding M2).
import AppKit
import WebKit

let cases: [(String, String)] = [
    ("white rgb", "body{background:#fff}"),
    ("light gray hsl", "body{background:hsl(0 0% 96%)}"),
    ("light oklch", "body{background:oklch(98.5% 0.002 247.8)}"),
    ("light lab", "body{background:lab(98 0 0)}"),
    ("white display-p3", "body{background:color(display-p3 1 1 1)}"),
    ("dark rgb", "body{background:#111}"),
    ("dark oklch", "body{background:oklch(20% 0.01 250)}"),
    ("dark on wrapper div", "#app{position:fixed;inset:0;background:#111}"),
]

let lumJS = """
(function(){
  function lum(c) {
    var m = (c || '').match(/[\\d.]+/g);
    if (!m || m.length < 3 || (m.length > 3 && parseFloat(m[3]) === 0)) { return null; }
    return (0.299 * m[0] + 0.587 * m[1] + 0.114 * m[2]) / 255;
  }
  var root = document.documentElement;
  var c = getComputedStyle(document.body).backgroundColor;
  var bg = lum(c);
  if (bg === null) { bg = lum(getComputedStyle(root).backgroundColor); }
  return JSON.stringify({computed: c, lum: bg, decision: (bg !== null && bg < 0.4) ? 'own (left light/as is)' : 'on (darkened)'});
})()
"""

final class Probe: NSObject, WKNavigationDelegate {
    let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    var index = 0
    func next() {
        guard index < cases.count else { exit(0) }
        let (_, css) = cases[index]
        web.navigationDelegate = self
        web.loadHTMLString("<html><head><style>\(css)</style></head><body><div id=app>x</div></body></html>", baseURL: nil)
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        webView.evaluateJavaScript(lumJS) { result, error in
            print("\(cases[self.index].0): \(result ?? error ?? "nil")")
            self.index += 1
            self.next()
        }
    }
}

let app = NSApplication.shared
let probe = Probe()
probe.next()
app.run()
