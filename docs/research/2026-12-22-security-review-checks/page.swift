// For docs/audits/2026-12-22-review-since-1203.md. In a command-line WKWebView on the Mac:
// L3: which third-party pictures get past the list `ThirdPartyRules` makes with one allowed host;
// L4: the `currentTime` of a video that has loaded nothing.
import AppKit
import WebKit

let port = CommandLine.arguments[1]
let page = URL(string: "http://127.0.0.1:\(port)/")!
/// Another registrable domain than the page's, and the same server.
let third = "localhost:\(port)"

@MainActor func view(_ list: WKContentRuleList?) async -> WKWebView {
    let configuration = WKWebViewConfiguration()
    if let list { configuration.userContentController.add(list) }
    let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 400, height: 300), configuration: configuration)
    view.load(URLRequest(url: page))
    repeat { try? await Task.sleep(for: .milliseconds(100)) } while view.isLoading
    return view
}

@MainActor func thirdParty(_ mode: ThirdPartyMode, folder: URL) async throws {
    let json = ThirdPartyRules.json(for: ThirdPartyPolicy(mode: mode, allowedHosts: ["allowed.example"]))
    let store = WKContentRuleListStore(url: folder)!
    let list = try await store.compileContentRuleList(forIdentifier: "\(mode)", encodedContentRuleList: json)
    let view = await view(list)
    let addresses = [
        "http://\(third)/x/\(mode)-plain",
        "http://allowed.example@\(third)/x/\(mode)-user-name",
        "http://allowed.example:x@\(third)/x/\(mode)-password",
        "http://\(third)/x/\(mode)-query?q=.mp4",
    ]
    for address in addresses {
        _ = try? await view.callAsyncJavaScript(
            "const i = new Image(); i.src = address; document.body.append(i);", arguments: ["address": address],
            contentWorld: .page)
    }
    try? await Task.sleep(for: .seconds(2))
}

@MainActor func currentTime() async throws {
    let answer = try await view(nil).callAsyncJavaScript(
        "const v = document.createElement('video'); v.currentTime = 1e300; return String(v.currentTime);",
        contentWorld: .defaultClient)
    print("currentTime of an empty video set to 1e300, read in another content world: \(answer ?? "nothing")")
}

NSApplication.shared.setActivationPolicy(.prohibited)
Task { @MainActor in
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    do {
        for mode in [ThirdPartyMode.block, .video] { try await thirdParty(mode, folder: folder) }
        try await currentTime()
    } catch {
        print("failed: \(error)")
    }
    try? FileManager.default.removeItem(at: folder)
    exit(0)
}
NSApplication.shared.run()
