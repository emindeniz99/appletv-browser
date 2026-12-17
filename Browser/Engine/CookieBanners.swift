//
//  CookieBanners.swift
//  Browser
//
//  "Answer Cookie Banners": DuckDuckGo's autoconsent (Browser/Resources/Autoconsent, MPL-2.0)
//  rejects consent pop-ups for the user, or hides them where there is nothing to reject. Its
//  content script runs at document start in every frame, in WebKit's client world, where the
//  page cannot see it or post to its handler, of the pages it answers on (`answers`; a page add-on,
//  `PageAddOns`): with the setting Off or the site switched off a page does not get it. The app plays the part of autoconsent's
//  background worker (`CookieBannerMessage` in BrowserCore): it answers `init` with the rules
//  for that frame, runs a rule's snippet in the page's own world when one asks, hides a pop-up
//  until it is answered, or for the page's life where it can only be hidden, with user style
//  sheets the page cannot see (`CookieBannerSheets`), and logs what was done. A page that still has
//  the script after the site or the setting went off, until its next load, gets no answer to
//  `init`, and autoconsent then does nothing. Under Reject the answer disables the rules that would
//  press a notice's only button (`CookieBannerMode`). Nothing here sends anything over the network.
//

import BrowserCore
import BrowserStore
import Foundation

enum CookieBanners {
    /// The client-world handler the content script posts to.
    static let messageName = "__wbConsent"

    /// The content script: a sender bound to the handler, then autoconsent's own bundle, which
    /// starts by asking for its rules. Nil when the bundle is missing from the app. The sender keeps
    /// what the page's cosmetic rules hid and sends it again when the page comes back from the
    /// back-forward cache: WebKit takes the app's sheet out of a cached page of another site when
    /// the next one commits (`CookieBannerSheets`), and autoconsent, done with the page, would not.
    static let script: String? = {
        guard
            let source = Bundle.main.url(forResource: "autoconsent.playwright", withExtension: "js")
                .flatMap({ try? String(contentsOf: $0, encoding: .utf8) })
        else { return nil }
        return """
            (function(){
              var handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.\(messageName);
              if (!handler || window.autoconsentSendMessage) { return; }
              var hiding = [];
              function post(message) { try { handler.postMessage(message); } catch (err) {} }
              window.autoconsentSendMessage = function(message) {
                var type = message && message.type;
                if (type === 'wbHide' || type === 'wbStylesheet') { hiding.push(message); }
                if (type === 'wbUnhideAll') { hiding = []; }
                post(message);
                return Promise.resolve();
              };
              window.addEventListener('pageshow', function(event) { if (event.persisted) { hiding.forEach(post); } });
            })();
            if (window.autoconsentSendMessage && !window.autoconsentReceiveMessage) {
            \(source)
            }
            """
    }()

    /// The rule set, read and compiled once, off the main thread (600 KB of JSON and about 870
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

    /// Whether banners on the page at `url` are answered: the setting is not Off and the site is not off.
    static func answers(on url: URL?, isPrivate: Bool) -> Bool {
        BrowserSettings.shared.cookieBanners.answers && !isOff(for: url, isPrivate: isPrivate)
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
            let mode = BrowserSettings.shared.cookieBanners
            Task {
                guard let rules = await rules.value else { return }
                let json = rules.rulesJSON(url: url, isMainFrame: isMainFrame)
                _ = await webView.evaluateIsolated(
                    CookieBannerMessage.initResponse(rulesJSON: json, isMainFrame: isMainFrame, mode: mode), in: frame)
            }
        case .prehide(let css):
            guard isTopDocument(frame, of: webView) else { return }
            webView.addCookiePrehide(css)
        case .endPrehide:
            guard isTopDocument(frame, of: webView) else { return }
            webView.endCookiePrehide()
        case .hide(let css):
            guard isTopDocument(frame, of: webView) else { return }
            webView.addCookieBannerHiding(css, key: css, level: .user)
        case .stylesheet(let css, let key):
            guard isTopDocument(frame, of: webView) else { return }
            webView.addCookieBannerHiding(css, key: key ?? css, level: .author)
        case .unhideAll:
            guard isTopDocument(frame, of: webView) else { return }
            webView.endCookieBannerHiding()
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

    /// Whether a message to hide something came from the document the tab shows. The app's sheets
    /// reach the top document alone, so a subframe's would land there: only the main frame
    /// prehides (`CookieBannerMessage.initResponse`), and no frame rule hides (0 of the rule set's
    /// 34). A message from a page already left, which another process can deliver after the next
    /// one committed, must not hide anything in that one.
    private static func isTopDocument(_ frame: WebKitFrameInfo, of webView: BrowserWebView) -> Bool {
        frame.isMainFrame && frame.securityOrigin.host == webView.url?.host()
    }
}
