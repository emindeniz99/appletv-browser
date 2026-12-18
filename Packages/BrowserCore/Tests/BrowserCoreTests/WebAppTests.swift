import Foundation
import Testing

@testable import BrowserCore

/// Favourites as web apps (C32). The app's chrome-less tab must cover the app's own site and
/// nothing else, or another site could pass for it with no address on screen; and opening an app
/// again must come back to its tab instead of piling up copies.
@Suite struct WebAppTests {
    private let app = URL(string: "https://www.tv.example/home")!

    @Test("The app's pages are its site's, subdomains included; another site or scheme is not")
    func scope() {
        #expect(WebApp.isInScope(URL(string: "https://www.tv.example/watch?v=1"), app: app))
        #expect(WebApp.isInScope(URL(string: "https://m.tv.example/"), app: app))
        #expect(WebApp.isInScope(URL(string: "http://tv.example/"), app: app))
        // A sign-in on another site shows the browser again.
        #expect(!WebApp.isInScope(URL(string: "https://accounts.example/login"), app: app))
        #expect(!WebApp.isInScope(URL(string: "https://tv.example.evil.example/"), app: app))
        #expect(!WebApp.isInScope(URL(string: "about:blank"), app: app))
        #expect(!WebApp.isInScope(nil, app: app))
        // Two sites under one public suffix are two sites.
        let shared = URL(string: "https://one.github.io/")!
        #expect(!WebApp.isInScope(URL(string: "https://two.github.io/"), app: shared))
    }

    private let id = UUID()
    private func tab(_ n: Int, app: UUID? = nil, isPrivate: Bool = false, isEmpty: Bool = false) -> WebApp.Tab<Int> {
        WebApp.Tab(id: n, app: app, isPrivate: isPrivate, isEmpty: isEmpty)
    }

    @Test("An app open in a tab comes back to that tab, wherever the viewer is")
    func showsItsTab() {
        let tabs = [tab(1, isEmpty: true), tab(2, app: id), tab(3)]
        #expect(WebApp.placement(app: id, isPrivate: false, tabs: tabs, current: 1) == .show(2))
        #expect(WebApp.placement(app: id, isPrivate: false, tabs: tabs, current: 2) == .show(2))
    }

    @Test("Otherwise the empty tab on screen takes it, and a tab with a page never does")
    func emptyTabOrNew() {
        let tabs = [tab(1, isEmpty: true), tab(2), tab(3, app: UUID())]
        #expect(WebApp.placement(app: id, isPrivate: false, tabs: tabs, current: 1) == .loadHere)
        #expect(WebApp.placement(app: id, isPrivate: false, tabs: tabs, current: 2) == .newTab)
        // Another app's tab is that app's.
        #expect(WebApp.placement(app: id, isPrivate: false, tabs: tabs, current: 3) == .newTab)
        #expect(WebApp.placement(app: id, isPrivate: false, tabs: [WebApp.Tab<Int>](), current: nil) == .newTab)
    }

    /// A private tab keeps nothing; a normal app tab shown from the private side would carry the
    /// site's cookies there, and the other way round would keep a private visit.
    @Test("A request from one side never takes the other side's tab")
    func sides() {
        let tabs = [tab(1, app: id), tab(2, isPrivate: true, isEmpty: true)]
        #expect(WebApp.placement(app: id, isPrivate: true, tabs: tabs, current: 2) == .loadHere)
        #expect(WebApp.placement(app: id, isPrivate: true, tabs: tabs, current: 1) == .newTab)
        let privateApp = [tab(1, app: id, isPrivate: true), tab(2, isEmpty: true)]
        #expect(WebApp.placement(app: id, isPrivate: false, tabs: privateApp, current: 2) == .loadHere)
    }
}
