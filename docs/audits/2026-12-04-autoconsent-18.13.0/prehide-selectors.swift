// Which prehide selectors of autoconsent's generic rules WebKit cannot parse, and what that does to
// the prehide, which is one rule for all of them (docs/audits/2026-12-04-autoconsent-18.13.0.md).
//
//     swift docs/audits/2026-12-04-autoconsent-18.13.0/prehide-selectors.swift <package>/rules/compact-rules.json
//
// Runs macOS's WebKit, not the TV's; the two parse selectors alike. Prints the selectors that throw
// in querySelector, how many rules a sheet keeps from the plain list (0: the prehide is lost) and
// from the list in :is() (the local change), and whether an element one selector names is hidden.

import Foundation
import WebKit

let path = CommandLine.arguments[1]
let root = try! JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: path))) as! [String: Any]
let strings = root["s"] as! [String]
let rules = root["r"] as! [[Any]]
let generic = (root["index"] as! [String: Any])["genericRuleRange"] as! [Int]
let selectors = rules[generic[0]..<generic[1]].flatMap { ($0[5] as! [Int]).map { strings[$0] } }
let probe = selectors.first { $0.range(of: #"^#[\w-]+$"#, options: .regularExpression) != nil } ?? "#none"
let list = String(data: try! JSONSerialization.data(withJSONObject: selectors), encoding: .utf8)!

let js = """
    const list = \(list);
    const bad = list.filter(s => { try { document.querySelector(s); return false } catch (e) { return true } });
    const plain = new CSSStyleSheet(); plain.replaceSync(list.join(',') + ' { opacity: 0 }');
    const forgiving = new CSSStyleSheet(); forgiving.replaceSync(':is(' + list.join(',') + ') { opacity: 0 }');
    document.body.innerHTML = '<div id="\(probe.dropFirst())"></div>';
    document.adoptedStyleSheets = [forgiving];
    const hidden = getComputedStyle(document.body.firstChild).opacity === '0';
    JSON.stringify({selectors: list.length, bad, plainRules: plain.cssRules.length,
        isRules: forgiving.cssRules.length, probe: '\(probe)', probeHiddenUnderIs: hidden})
    """

MainActor.assumeIsolated {
    let view = WKWebView(frame: .zero)
    view.loadHTMLString("<p>x</p>", baseURL: nil)
    DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
        view.evaluateJavaScript(js) { result, error in
            print(result ?? "no result", error.map { "\($0)" } ?? "")
            exit(error == nil ? 0 : 1)
        }
    }
}
RunLoop.main.run()
