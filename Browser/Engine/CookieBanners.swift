//
//  CookieBanners.swift
//  Browser
//
//  "Answer Cookie Banners": DuckDuckGo's autoconsent (Browser/Resources/Autoconsent, MPL-2.0)
//  rejects consent pop-ups for the user, or hides them where there is nothing to reject. Its
//  content script runs at document start in every frame, in WebKit's client world, where the
//  page cannot see it or post to its handler. The app plays the part of autoconsent's
//  background worker (`CookieBannerMessage` in BrowserCore): it answers `init` with the rules
//  for that frame, runs a rule's snippet in the page's own world when one asks, hides a pop-up
//  until it is answered with a user style sheet the page cannot see (`CookieBannerPrehide`), and
//  logs what was done. A site the user switched off, or the setting off, gets no answer to
//  `init`, and autoconsent then does nothing. Nothing here sends anything over the network.
//

import BrowserCore
import BrowserStore
import Foundation

enum CookieBanners {
    /// The client-world handler the content script posts to.
    static let messageName = "__wbConsent"

    /// The content script: a sender bound to the handler, then autoconsent's own bundle, which
    /// starts by asking for its rules. Nil when the bundle is missing from the app.
    static let script: String? = {
        guard
            let source = Bundle.main.url(forResource: "autoconsent.playwright", withExtension: "js")
                .flatMap({ try? String(contentsOf: $0, encoding: .utf8) })
        else { return nil }
        return """
            (function(){
              var handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.\(messageName);
              if (!handler || window.autoconsentSendMessage) { return; }
              window.autoconsentSendMessage = function(message) {
                try { handler.postMessage(message); } catch (err) {}
                return Promise.resolve();
              };
            })();
            if (window.autoconsentSendMessage && !window.autoconsentReceiveMessage) {
            \(source)
            }
            """
    }()

    /// The rule set, read and compiled once, off the main thread (470 KB of JSON and about 900
    /// URL patterns).
    private static let rules = Task.detached(priority: .utility) { () -> CookieBannerRules? in
        guard let url = Bundle.main.url(forResource: "compact-rules", withExtension: "json"),
            let data = try? Data(contentsOf: url)
        else { return nil }
        return CookieBannerRules(json: data)
    }

    /// Starts reading the rules, so the first page does not wait for them.
    static func prepare() {
        _ = rules
    }

    // MARK: Per-site switch

    private static let offSitesKey = "cookieBanners.offSites"

    /// The sites whose banners are left alone, kept in the profile's UserDefaults within their
    /// share.
    private(set) static var offSites = storedOffSites()

    private static func storedOffSites() -> CookieBannerOffSites {
        ProfileStorage.current.defaults.storedList(forKey: offSitesKey) {
            ListJSON.decode(CookieBannerOffSites.self, from: $0)
        }
            ?? CookieBannerOffSites()
    }

    /// Another profile is active: its own list.
    static func reloadForProfile() { offSites = storedOffSites() }

    /// Whether the site of `url` has its banners left alone; in a private tab, a choice made
    /// there comes first (`PrivateSession`).
    static func isOff(for url: URL?, isPrivate: Bool) -> Bool {
        PrivateSession.choices.isOff(.cookieBanners, for: url, saved: offSites, isPrivate: isPrivate)
    }

    /// Whether banners on the page at `url` are answered: the setting is on and the site is not off.
    static func answers(on url: URL?, isPrivate: Bool) -> Bool {
        BrowserSettings.shared.answerCookieBanners && !isOff(for: url, isPrivate: isPrivate)
    }

    /// A normal tab's choice is written to UserDefaults; a private tab's stays in memory.
    static func setAnswering(_ on: Bool, for url: URL?, isPrivate: Bool) {
        if isPrivate {
            PrivateSession.choices.set(.cookieBanners, off: !on, for: url)
            return
        }
        offSites.set(!on, for: url)
        ProfileStorage.current.defaults.set(ListJSON.encode(offSites), forKey: offSitesKey)
    }

    /// Clear History: the list names sites the user visited.
    static func clearOffSites() {
        offSites = CookieBannerOffSites()
        ProfileStorage.current.defaults.removeObject(forKey: offSitesKey)
    }

    // MARK: Messages

    /// Answers one message from the content script in `frame` of `webView`, whose tab shows `page`.
    static func handle(_ body: Any, from frame: WebKitFrameInfo, in webView: BrowserWebView, page: URL?) {
        guard let message = CookieBannerMessage(body: body) else { return }
        switch message {
        case .initialize(let url):
            guard answers(on: page, isPrivate: webView.isPrivate) else { return }
            let isMainFrame = frame.isMainFrame
            Task {
                guard let rules = await rules.value else { return }
                let json = rules.rulesJSON(url: url, isMainFrame: isMainFrame)
                _ = await webView.evaluateIsolated(
                    CookieBannerMessage.initResponse(rulesJSON: json, isMainFrame: isMainFrame), in: frame)
            }
        case .prehide(let css):
            // Only the main frame prehides (`CookieBannerMessage.initResponse`); a message from a
            // page already left, which another process can deliver after the next one committed,
            // must not hide anything in that one.
            guard frame.isMainFrame, frame.securityOrigin.host == webView.url?.host() else { return }
            webView.addCookiePrehide(css)
        case .endPrehide:
            guard frame.isMainFrame, frame.securityOrigin.host == webView.url?.host() else { return }
            webView.endCookiePrehide()
        case .evaluate(let id, let code):
            Task {
                let result = await webView.evaluate(CookieBannerMessage.evaluation(code: code), in: frame) == "1"
                _ = await webView.evaluateIsolated(
                    CookieBannerMessage.evaluationResponse(id: id, result: result), in: frame)
            }
        default:
            if let line = message.logLine(page: DiagnosticsLog.page(page, isPrivate: webView.isPrivate)) {
                Diagnostics.log(.navigation, line)
            }
        }
    }
}
