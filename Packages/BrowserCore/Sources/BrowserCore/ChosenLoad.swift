//
//  ChosenLoad.swift
//  BrowserCore
//
//  The page the viewer chose while the one on screen is still there. When the process of the page on
//  screen ends meanwhile, WebKit drops the load that waits, in whichever process it runs, and a reload
//  brings the old page back: the link just chosen came to nothing
//  (docs/bugs/2027-01-02-chosen-page-dropped-when-the-old-one-ends.md). So the tab remembers the choice
//  and loads it again in place of the old page.
//

import Foundation

public struct ChosenLoad: Equatable, Sendable {
    /// What the viewer chose, before the server's redirects, while it loads.
    private var address: URL?
    /// What was loaded again already, until a page commits: one that ends its own process each time
    /// gets one more try, and then the old page's rules (`CrashRecovery.Budget`).
    private var resumed: URL?

    public init() {}

    /// A main-frame load of `target` goes ahead. `byViewer`: typed, a bookmark, the phone's, or right after
    /// a click into the page; what a page starts by itself is no choice. Only a GET can be sent again.
    public mutating func started(_ target: URL, byViewer: Bool, method: String?, isRedirect: Bool) {
        if isRedirect { return }
        address = byViewer && (method ?? "GET").uppercased() == "GET" ? target : nil
    }

    /// The load failed or was stopped.
    public mutating func failed() { address = nil }

    /// A page is on screen.
    public mutating func committed() { self = ChosenLoad() }

    /// The process of the page on screen, `committed`, ended while WebKit said `loading`: the choice to
    /// load again, nil when the old page is to come back. A jump within the page and a reload of it
    /// wait for no other page.
    public mutating func resumes(loading: URL?, committed: URL?, isLoading: Bool) -> URL? {
        guard isLoading, let address, address != resumed, let loading,
            Self.document(loading) != committed.map(Self.document)
        else { return nil }
        resumed = address
        return address
    }

    private static func document(_ url: URL) -> String {
        var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        parts?.fragment = nil
        return (parts?.url ?? url).normalizedForComparison
    }
}
