//
//  RedirectRule.swift
//  BrowserCore
//
//  Redirects the app follows itself, outside the web view: a userscript's `GM_xmlhttpRequest`
//  (`UserscriptHost`) and the native player's first hop, subtitles and playlist sniff
//  (`MediaRedirects`). Those requests carry headers the app set by hand, cookies among them, and
//  URLSession copies hand-set headers onto every hop. A hop from https to plain http on the same
//  host would send them in clear, so it is never taken as "the same host".
//

import Foundation

public enum RedirectRule {
    /// Whether the hop from `from` to `to` drops from https to plain http.
    public static func downgrades(from: URL?, to: URL) -> Bool {
        from?.scheme?.lowercased() == "https" && to.scheme?.lowercased() == "http"
    }

    /// Whether the hop stays on the same host and scheme security: what a redirect within the
    /// host means for the rules that keep a Referer or a cookie on it.
    public static func staysOnHost(from: URL, to: URL) -> Bool {
        from.host()?.lowercased() == to.host()?.lowercased() && !downgrades(from: from, to: to)
    }
}
