//
//  TrustedClick.swift
//  BrowserCore
//
//  Settings > Siri Remote > Trusted Clicks (docs/engine.md, Trusted clicks). The click script
//  dispatches mouse events from the page's own constructors, so every one carries
//  `isTrusted` false and a site that checks it ignores the click. With the setting on, the
//  script still finds what is under the pointer but dispatches nothing, and the browser asks
//  WebKit to click there itself (`-[WKWebView _performInteraction:completionHandler:]`, private
//  API): WebKit hit-tests the point, frames from other origins included, and sends pointerdown,
//  mousedown, mouseup and click as the user's own. Measured in the tvOS 27.2 simulator
//  (docs/research/2026-11-09-trusted-click.md).
//

import Foundation

public enum TrustedClick {
    /// Whether the click the script found (its answer's `kind`) goes to WebKit, given the
    /// click's `detail`.
    ///
    /// - `click` and `toggle` (a checkbox, a radio, a button input): yes.
    /// - `frame` (a frame from another origin): yes. WebKit hit-tests into the frame itself, so
    ///   the frame routing (`FrameClickTarget`) is not needed.
    /// - `text`, `login`, `select`: no. Those open the browser's own prompt, and the script has
    ///   already focused the field; a click from WebKit would focus it a second time.
    /// - `none` (nothing under the pointer) and anything unknown: no.
    /// - A second click of a double click (`detail` 2): no. WebKit's click always has `detail`
    ///   1 and sends no `dblclick`, so the script's double click is kept.
    public static func dispatchesNatively(kind: String?, detail: Int) -> Bool {
        guard detail == 1, let kind else { return false }
        return nativeKinds.contains(kind)
    }

    static let nativeKinds: Set<String> = ["click", "toggle", "frame"]

    /// The `kind` of a click script's answer, or nil when it is not one.
    public static func kind(ofClickResult json: String?) -> String? {
        guard let data = json?.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        return object["kind"] as? String
    }
}
