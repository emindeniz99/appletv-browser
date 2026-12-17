//
//  PageAddOns.swift
//  Browser
//
//  The scripts a page gets beyond the browser's base ones, decided at each main-frame
//  navigation before its first request (`BrowserWebView.applyPageScripts`): the cookie banner
//  script, the block lists' advanced rules, the reading choices, userscripts, extensions' content
//  scripts and Let Clicks Through. Each names its world; none ever runs in a world other than the one it names. The
//  user's site CSS and hidden elements, extensions' CSS and the block lists' CSS are no script:
//  WebKit applies them as user style sheets, out of the page's DOM (`styleSheets`,
//  `ExtensionStyles`, `advancedCSS`).
//

import BrowserCore
import Foundation

/// One user script for WebKit, with the world it runs in.
struct PageScript: Equatable {
    enum World: Equatable {
        /// The page's own world.
        case page
        /// WebKit's default client world: the browser's own isolated scripts (click, fill,
        /// sign-in) and the advanced rules' extended CSS. Never a third party's code.
        case client
        /// A world of its own: one per userscript or extension.
        case named(String)
    }

    var source: String
    /// 0 at document start, 1 at document end.
    var injectionTime: Int
    var mainFrameOnly: Bool
    var world: World
    /// The message handler the script posts to, added in its world.
    var handlerName: String?
}

@MainActor
enum PageAddOns {
    /// The site rules (`SiteStyleRules`), kept in the profile's UserDefaults within their share.
    static var siteRules = storedSiteRules() {
        didSet {
            ProfileStorage.current.defaults.set(try? JSONEncoder().encode(siteRules), forKey: siteRulesKey)
            NotificationCenter.default.post(name: .addOnsDidChange, object: nil)
        }
    }

    private static func storedSiteRules() -> SiteStyleRules {
        guard let data = ProfileStorage.current.defaults.data(forKey: siteRulesKey),
            let rules = try? JSONDecoder().decode(SiteStyleRules.self, from: data)
        else { return SiteStyleRules() }
        return rules
    }

    /// Another profile is active: its own rules.
    static func reloadForProfile() { siteRules = storedSiteRules() }

    private static let siteRulesKey = "addOns.siteRules"

    /// The site rules for `page`; in a private tab, with the elements hidden or shown again
    /// there (`PrivateSession`).
    static func rules(for page: URL?, isPrivate: Bool) -> [SiteStyleRule] {
        PrivateSession.choices.rules(for: page, saved: siteRules, isPrivate: isPrivate)
    }

    /// Every site's hidden elements and CSS as style sheets for a web view's pages (normal or
    /// private), each gated by WebKit to its own site (`SiteStyleRules.styleSheets`), then the
    /// extensions' content-script CSS, gated by their patterns (`ExtensionLibrary.styleSheets`).
    static func styleSheets(isPrivate: Bool) -> [PageStyleSheet] {
        SiteStyleRules.styleSheets(PrivateSession.choices.allRules(saved: siteRules, isPrivate: isPrivate))
            + ExtensionLibrary.shared.styleSheets(isPrivate: isPrivate)
    }

    /// The block lists' CSS rules for a main-frame load of `page` (none while blocking is off for
    /// it), for the web view's user style sheets (`AdvancedStyleSheets`).
    static func advancedCSS(for page: URL, isPrivate: Bool) -> [String] {
        guard ContentBlocker.isEnabled, !ContentBlocker.isBlockingOff(for: page, isPrivate: isPrivate) else {
            return []
        }
        return AdvancedBlocker.css(for: page, isPrivate: isPrivate)
    }

    /// Hide an Element: kept in UserDefaults, or from a private tab in memory for private tabs.
    static func hide(_ rule: SiteStyleRule, isPrivate: Bool) -> SiteStyleRules.AddResult {
        guard isPrivate else { return siteRules.add(rule) }
        let result = PrivateSession.choices.hide(rule)
        if result == .added { NotificationCenter.default.post(name: .addOnsDidChange, object: nil) }
        return result
    }

    /// Show Hidden Elements Again for `page`; from a private tab for private tabs only.
    static func showHiddenElements(for page: URL?, isPrivate: Bool) {
        guard isPrivate else {
            for rule in siteRules.rules(for: page) where rule.kind == .hide { siteRules.remove(id: rule.id) }
            return
        }
        PrivateSession.choices.showHiddenElements(for: page, saved: siteRules)
        NotificationCenter.default.post(name: .addOnsDidChange, object: nil)
    }

    /// The reading choices for `page` (This Site's, else Settings'). Where WebKit can draw the
    /// minimum font size itself (`BrowserWebView.minimumFontSize`), the script leaves it out.
    static func reading(for page: URL?, isPrivate: Bool) -> ReadingOptions {
        BrowserSettings.shared.reading(for: page, isPrivate: isPrivate)
    }

    /// The scripts for a main-frame load of `page`. `log` writes the advanced-rule lookup to the
    /// diagnostics log (never for a private tab). `names` are the load's page-world names
    /// (`PageWorldNames`), for the userscripts' handlers and their page-value helper.
    static func scripts(for page: URL, isPrivate: Bool, log: Bool, names: PageWorldNames) -> [PageScript] {
        var scripts: [PageScript] = []
        // Answer Cookie Banners: autoconsent in every frame, only where the app answers its `init`
        // (the setting is not Off and the site is not switched off). Elsewhere it would wait in
        // every frame for an answer that never comes, at about 3 ms a frame and 18 ms in the main
        // frame (docs/research/2026-12-17-injected-script-size.md). Its handler is a base one.
        if let source = CookieBanners.script, CookieBanners.answers(on: page, isPrivate: isPrivate) {
            scripts.append(PageScript(source: source, injectionTime: 0, mainFrameOnly: false, world: .client))
        }
        // Full Screen Like an iPhone: element full screen answers off in every frame, an embedded
        // player's included, from document start, before the page's scripts ask.
        if BrowserSettings.shared.isLikeIPhone(for: page, isPrivate: isPrivate) {
            scripts.append(
                PageScript(source: PageScripts.iPhoneFullScreen, injectionTime: 0, mainFrameOnly: false, world: .page))
        }
        if ContentBlocker.isEnabled, !ContentBlocker.isBlockingOff(for: page, isPrivate: isPrivate) {
            let advanced = AdvancedBlocker.scripts(for: page, isPrivate: isPrivate, log: log && !isPrivate)
            if let source = advanced.page {
                scripts.append(PageScript(source: source, injectionTime: 0, mainFrameOnly: true, world: .page))
            }
            if let source = advanced.client {
                scripts.append(PageScript(source: source, injectionTime: 0, mainFrameOnly: true, world: .client))
            }
        }
        // Dark Pages: the page is marked dark from document start, so it is never drawn light first;
        // the colour filter's rule is a user style sheet (`BrowserWebView.applyStyleSheets`), or
        // the script inverts the page where WebKit has no filter (`DarkPagesStyle`).
        if BrowserSettings.shared.isDarkPages(for: page, isPrivate: isPrivate) {
            scripts.append(
                PageScript(
                    source: DarkPagesStyle.script(
                        on: true, fallback: !BrowserWebView.filtersColors, atDocumentStart: true),
                    injectionTime: 0, mainFrameOnly: true, world: .client))
        }
        // Reading (Settings and This Site): text size, bolder text and sticky bars, in the main frame.
        var options = reading(for: page, isPrivate: isPrivate)
        if WebKitRuntime.canSetMinimumFontSize { options.minimumFontSize = 0 }
        if !options.isStandard {
            scripts.append(
                PageScript(
                    source: ReadingScript.source(for: options), injectionTime: 0, mainFrameOnly: true, world: .client))
        }
        for (_, injection) in UserscriptLibrary.shared.injections(for: page, isPrivate: isPrivate, names: names) {
            let world: PageScript.World =
                switch injection.world {
                case .page: .page
                case .isolated(let name): .named(name)
                }
            scripts.append(
                PageScript(
                    source: injection.source, injectionTime: injection.injectionTime,
                    mainFrameOnly: injection.mainFrameOnly, world: world, handlerName: injection.handlerName))
        }
        scripts += ExtensionLibrary.shared.pageScripts(for: page, isPrivate: isPrivate)
        // Let Clicks Through (Settings and This Site): the sweep for invisible click-catching
        // layers, in the main frame, from the end of the document (`ClickCatchers`).
        if BrowserSettings.shared.clicksThrough(for: page, isPrivate: isPrivate) {
            scripts.append(
                PageScript(
                    source: ClickCatchers.script(
                        every: ReducedResourceUse.clickSweepInterval(reduced: SystemResources.prefersReduced)),
                    injectionTime: 1, mainFrameOnly: true, world: .client))
        }
        // Hide What's Playing from Other Devices: a neutral title on every media element, in every
        // frame (an embedded player is a frame), so WebKit publishes it instead of the page's
        // title or site. A private tab's title is empty in Now Playing already.
        if !isPrivate, BrowserSettings.shared.hidesNowPlaying {
            scripts.append(
                PageScript(
                    source: NowPlayingPrivacy.titleScript(neutral: AppInfo.displayName), injectionTime: 0,
                    mainFrameOnly: false, world: .client))
        }
        return scripts
    }
}
