// How far an exception reaches in WebKit's content blockers, asked of WebKit itself: does an
// `ignore-previous-rules` rule in one compiled list undo a block or a hiding rule of another list,
// in either order, and does it when it sits after them in the same list? My Filters' design rests
// on the answer (docs/engine.md, My Filters): its `@@` rules go after every group's rules
// (`ExceptionTail` in BrowserCore) because a list of their own would not reach the lists.
//
//   mise run test-server                       # in another terminal
//   xcrun swiftc -O -o <dir>/exception-scope scripts/blocklists/exception-scope.swift
//   <dir>/exception-scope [http://127.0.0.1:8000]
//
// It loads the test server's /my-filters page in an offscreen WKWebView on the Mac, once per
// arrangement of lists, and prints what the page reports (its title): whether its script loaded
// and whether its hidden line showed. The Mac's WebKit applies content rule lists with the same
// code as the Apple TV's (WebCore's ContentExtensions); the app's e2e check repeats the result
// in the simulator with the real compiled lists.

import Cocoa
import WebKit

setvbuf(stdout, nil, _IOLBF, 0)
let base = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "http://127.0.0.1:8000"
guard let page = URL(string: base + "/my-filters") else { exit(2) }

let block = #"{"trigger":{"url-filter":"my-filters/blocked\\.js"},"action":{"type":"block"}}"#
let hide = #"{"trigger":{"url-filter":".*"},"action":{"type":"css-display-none","selector":".wb-own-ad"}}"#
/// The same hiding rule, for pages whose address matches only: WebKit puts a rule for every page
/// (`.*`, no condition) in a style sheet it applies before any rule is checked.
let hideHere = #"{"trigger":{"url-filter":"/my-filters"},"action":{"type":"css-display-none","selector":".wb-own-ad"}}"#
/// How the converter writes `@@||site^$elemhide` and `$document`: every page of the site.
let unhideSite =
    #"{"trigger":{"url-filter":".*","if-domain":["*127.0.0.1"]},"action":{"type":"ignore-previous-rules"}}"#
let unblock = #"{"trigger":{"url-filter":"my-filters/blocked\\.js"},"action":{"type":"ignore-previous-rules"}}"#
let unhide = #"{"trigger":{"url-filter":"/my-filters"},"action":{"type":"ignore-previous-rules"}}"#

/// Each arrangement: its name and its lists, in the order they are added to the web view.
let arrangements: [(String, [String])] = [
    ("the list alone", ["[\(block),\(hide)]"]),
    ("the list, then the exceptions as a list of their own", ["[\(block),\(hide)]", "[\(unblock),\(unhide)]"]),
    ("the exceptions as a list of their own, then the list", ["[\(unblock),\(unhide)]", "[\(block),\(hide)]"]),
    ("the exceptions after the rules in the same list", ["[\(block),\(hide),\(unblock),\(unhide)]"]),
    ("the exceptions before the rules in the same list", ["[\(unblock),\(unhide),\(block),\(hide)]"]),
    ("a hiding rule for these pages only, the exceptions in a list of their own", ["[\(hideHere)]", "[\(unhide)]"]),
    ("a hiding rule for these pages only, the exceptions after it in the same list", ["[\(hideHere),\(unhide)]"]),
    ("a hiding rule for every page, the converter's site exception after it", ["[\(hide),\(unhideSite)]"]),
    ("a hiding rule for these pages only, the converter's site exception after it", ["[\(hideHere),\(unhideSite)]"]),
]

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let folder = FileManager.default.temporaryDirectory.appending(path: "exception-scope-\(UUID().uuidString)")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
let store = WKContentRuleListStore(url: folder)!

@MainActor func compile(_ json: String, _ name: String) async -> WKContentRuleList {
    await withCheckedContinuation { continuation in
        store.compileContentRuleList(forIdentifier: name, encodedContentRuleList: json) { list, error in
            guard let list else { fatalError("compile failed: \(String(describing: error))") }
            continuation.resume(returning: list)
        }
    }
}

@MainActor func run() async {
    for (index, (name, lists)) in arrangements.enumerated() {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        for (number, json) in lists.enumerated() {
            configuration.userContentController.add(await compile(json, "scope-\(index)-\(number)"))
        }
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: configuration)
        let window = NSWindow(contentRect: webView.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = webView
        webView.load(URLRequest(url: page))
        var title = ""
        for _ in 0..<300 where !title.hasPrefix("own=") {
            try? await Task.sleep(for: .milliseconds(150))
            title = webView.title ?? ""
        }
        print("\(name): \(title.isEmpty ? "no answer (is the test server running?)" : title)")
        window.contentView = nil
    }
    try? FileManager.default.removeItem(at: folder)
    exit(0)
}

Task { @MainActor in await run() }
app.run()
