import BrowserCore
import Foundation
import Testing

/// WebKit reports why a navigation started as a bare integer. Reader mode and the blocked-request
/// counter reset only on navigations the user chose, so a wrong mapping keeps stale state or drops it too soon.
@Suite struct NavigationKindTests {
    @Test(
        "WebKit's raw navigation types map to the same meaning",
        arguments: [
            (0, NavigationKind.linkActivated), (1, .formSubmitted), (2, .backForward), (3, .reload),
            (4, .formResubmitted), (-1, .other),
        ])
    func mapsWebKitValues(raw: Int, kind: NavigationKind) {
        #expect(NavigationKind(webKitValue: raw) == kind)
    }

    @Test("A type WebKit adds later is treated as other, never as a user click", arguments: [5, 99, -2])
    func unknownIsOther(raw: Int) {
        #expect(NavigationKind(webKitValue: raw) == .other)
        #expect(!NavigationKind(webKitValue: raw).isUserNavigation)
    }

    @Test("Only links and form submissions count as the user choosing a new page")
    func userNavigation() {
        #expect(NavigationKind.linkActivated.isUserNavigation)
        #expect(NavigationKind.formSubmitted.isUserNavigation)
        for kind in [NavigationKind.backForward, .reload, .formResubmitted, .other] {
            #expect(!kind.isUserNavigation)
        }
    }
}

/// Apple TV has nothing to hand tel:, mailto: or app-store links to, and following them would leave
/// the page blank. Web content (including inline data and blob documents) must still load.
@Suite struct NavigationPolicyTests {
    @Test(
        "Web pages and inline documents load",
        arguments: [
            "https://example.com", "http://192.168.1.2:8080/", "HTTPS://EXAMPLE.COM", "about:blank",
            "data:text/html,hi", "blob:https://example.com/uuid",
        ])
    func allowsWeb(string: String) throws {
        #expect(NavigationPolicy.allows(try #require(URL(string: string))))
    }

    @Test(
        "Links the TV cannot open are cancelled",
        arguments: [
            "tel:123", "mailto:a@b.c", "itms-apps://apps.apple.com/app/id1", "intent://x", "javascript:alert(1)",
        ]
    )
    func blocksOthers(string: String) throws {
        #expect(!NavigationPolicy.allows(try #require(URL(string: string))))
    }

    /// The browser shows no local files: a page, a link or a typed address must not open the
    /// app's own container (its settings, site data or caches) as a page.
    @Test("Local files are refused", arguments: ["file:///etc/hosts", "FILE:///private/var/mobile/a.html", "file:a"])
    func blocksFiles(string: String) throws {
        #expect(!NavigationPolicy.allows(try #require(URL(string: string))))
    }
}

/// Cancelled and interrupted loads happen on almost every page (redirects, a new click, blocked trackers).
/// Showing them would flash an error toast constantly, but a real failure must still reach the user.
@Suite struct LoadErrorTests {
    @Test("Routine cancellations stay quiet")
    func silent() {
        #expect(LoadError.isSilent(domain: NSURLErrorDomain, code: NSURLErrorCancelled))
        #expect(LoadError.isSilent(domain: "WebKitErrorDomain", code: 102))
        #expect(LoadError.isSilent(domain: "WebKitErrorDomain", code: 204))
    }

    @Test(
        "Real failures are shown, including a 102 from another domain",
        arguments: [
            (NSURLErrorDomain, NSURLErrorNotConnectedToInternet), (NSURLErrorDomain, NSURLErrorTimedOut),
            (NSURLErrorDomain, NSURLErrorServerCertificateUntrusted), (NSURLErrorDomain, 102),
            ("WebKitErrorDomain", 101), ("NSPOSIXErrorDomain", 102),
        ])
    func shown(domain: String, code: Int) {
        #expect(!LoadError.isSilent(domain: domain, code: code))
    }
}

/// A navigation with no target frame opens a new window. Taken for the main frame, a `target=_blank` link
/// rewrote the current tab's address to the popup's and could reload the tab with another user agent.
@Suite struct NavigationTargetTests {
    @Test("No target frame is a new window, not the current tab's main frame")
    func noFrameIsNewWindow() {
        #expect(NavigationTarget(targetFrameIsMain: nil) == .newWindow)
    }

    @Test("A target frame is the main frame or a subframe, as WebKit says")
    func frames() {
        #expect(NavigationTarget(targetFrameIsMain: true) == .mainFrame)
        #expect(NavigationTarget(targetFrameIsMain: false) == .subframe)
    }
}
