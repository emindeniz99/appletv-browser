//
//  PhonePage.swift
//  Browser
//
//  The phone remote's Page tab (docs/remote.md): the zoom of the page on screen, and This Site's
//  choices for its site, read and written through the same `SiteSettingsModel` the This Site
//  panel uses, so the phone dims what This Site dims and writes what it writes (in a private tab,
//  to `PrivateSession` only). Nothing changes unless the phone sends a command for it.
//

import BrowserCore
import BrowserRemote
import UIKit

@MainActor
enum PhonePage {
    /// What the Page tab shows; nil without a page on screen.
    static func state(_ browser: BrowserViewController) -> RemoteState.Site? {
        guard let tab = browser.currentTab, !browser.isPageCovered, tab.address != .startPage else { return nil }
        guard let model = SiteSettingsModel(page: tab.url, isPrivate: tab.isPrivate) else {
            return RemoteState.Site(name: nil, isPrivate: tab.isPrivate, zoom: tab.zoom, settings: [], actions: [:])
        }
        let settings = BrowserSettings.shared
        let own = model.preferences
        let inherited = model.inherited
        func onOff(_ value: Bool?) -> String? { value.map { $0 ? "on" : "off" } }
        func number(_ value: Int?) -> String? { value.map(String.init) }
        let reading = inherited.reading(settings: settings.reading)
        func row(_ setting: SiteSetting, _ value: String?, _ fallback: String? = nil, _ enabled: Bool)
            -> RemoteState.Site.Setting
        {
            .init(
                key: setting.rawValue, value: value, fallback: fallback, enabled: enabled,
                choices: Self.numericChoices(setting))
        }
        return RemoteState.Site(
            name: model.site, isPrivate: tab.isPrivate, zoom: tab.zoom,
            // In This Site's order: its quick row, Page, Reading, then Privacy & Security.
            settings: [
                row(.blocking, onOff(model.blocks), nil, model.canBlock),
                row(.thirdParty, own.thirdParty?.rawValue, inherited.thirdParty?.rawValue, true),
                row(
                    .dark, own.dark?.rawValue, inherited.darkPages(settings: settings.darkPages).rawValue,
                    model.canChoose),
                row(
                    .requestAs, own.requestAs?.rawValue,
                    inherited.userAgent(settings: settings.userAgentMode, for: model.url).rawValue, model.canChoose),
                row(.pointer, own.pointer?.rawValue, model.pointerFallback.rawValue, model.canChoose),
                row(.popups, own.popups?.rawValue, nil, model.canChoose),
                row(.autoplay, own.autoplay == false ? "block" : nil, nil, model.canChoose),
                row(.minimumFontSize, number(own.minimumFontSize), number(reading.minimumFontSize), model.canChoose),
                row(.textSize, number(own.textSize), number(reading.textSize), model.canChoose),
                row(.boldText, onOff(own.boldText), onOff(reading.boldText), model.canChoose),
                row(.hideStickyBars, onOff(own.hideStickyBars), onOff(reading.hideStickyBars), model.canChoose),
                row(.cookieBanners, onOff(model.answersBanners), nil, model.canAnswerBanners),
                row(.trackingParameters, onOff(model.removesParameters), nil, true),
                row(.javaScript, own.javaScript == false ? "off" : nil, nil, model.canTurnOffJavaScript),
            ],
            actions: [
                RemoteCommand.SiteAction.fitToWidth.rawValue: tab.webView != nil,
                RemoteCommand.SiteAction.clearData.rawValue: model.canClearData,
                RemoteCommand.SiteAction.reset.rawValue: model.canReset,
                RemoteCommand.SiteAction.setHomePage.rawValue:
                    HomePage.address(of: tab.url, isPrivate: tab.isPrivate) != nil,
            ])
    }

    /// The values the phone may pick for a number, from the lists the TV's own rows use
    /// (`ReadingScale`); nil for the settings whose values the panel knows.
    static func numericChoices(_ setting: SiteSetting) -> [String]? {
        switch setting {
        case .minimumFontSize: ReadingScale.minimumFontSizes.map(String.init)
        case .textSize: ReadingScale.textSizes.map(String.init)
        default: nil
        }
    }

    /// Sets one of This Site's choices for the page on screen; nil, or a notice code.
    static func change(_ setting: SiteSetting, to value: String?, in browser: BrowserViewController) -> String? {
        guard let tab = browser.currentTab, !browser.isPageCovered,
            var model = SiteSettingsModel(page: tab.url, isPrivate: tab.isPrivate)
        else { return "no-site" }
        // A number must be one the TV offers (the command only checked that it is a number).
        if let value, let offered = numericChoices(setting), !offered.contains(value) { return "dimmed" }
        let changed: Bool
        switch setting {
        case .requestAs, .dark, .pointer, .autoplay, .popups, .minimumFontSize, .textSize, .boldText, .hideStickyBars:
            guard model.canChoose else { return "dimmed" }
            switch setting {
            case .requestAs: changed = model.set(\.requestAs, to: value.flatMap(UserAgentMode.init(rawValue:)))
            case .dark: changed = model.set(\.dark, to: value.flatMap(DarkPages.init(rawValue:)))
            case .pointer: changed = model.set(\.pointer, to: value.flatMap(PointerMode.init(rawValue:)))
            case .autoplay: changed = model.set(\.autoplay, to: value == "block" ? false : nil)
            // The reading choices change the page on screen without a reload, as This Site's do.
            case .minimumFontSize: changed = model.set(\.minimumFontSize, to: value.flatMap { Int($0) })
            case .textSize: changed = model.set(\.textSize, to: value.flatMap { Int($0) })
            case .boldText: changed = model.set(\.boldText, to: value.map { $0 == "on" })
            case .hideStickyBars: changed = model.set(\.hideStickyBars, to: value.map { $0 == "on" })
            default: changed = model.set(\.popups, to: value.flatMap(SitePopups.init(rawValue:)))
            }
            if changed { browser.applySiteSettings(to: tab, reload: false) }
            return nil
        case .javaScript:
            guard model.canTurnOffJavaScript else { return "dimmed" }
            changed = model.set(\.javaScript, to: value == "off" ? false : nil)
        case .blocking:
            guard model.canBlock else { return "dimmed" }
            changed = model.setBlocks(value == "on")
        case .cookieBanners:
            guard model.canAnswerBanners else { return "dimmed" }
            changed = model.setAnswersBanners(value == "on")
        case .trackingParameters:
            changed = model.setRemovesParameters(value == "on")
        case .thirdParty:
            // The list compiles before the reload's page loads: the navigation waits for it.
            changed = model.set(\.thirdParty, to: value.flatMap(ThirdPartyMode.init(rawValue:)))
            if changed {
                Task { await ThirdPartyBlocker.prepare(for: model.url, isPrivate: tab.isPrivate) }
            }
        }
        // These show only on a new load, as This Site reloads when it closes.
        if changed { browser.applySiteSettings(to: tab, reload: true) }
        return nil
    }

    /// Fit to Width, Clear Site Data (the phone asked first), Reset This Site (asked too) or Set
    /// Current Page as Home Page.
    /// `done` gets nil or a notice code, after Clear Site Data has finished.
    static func perform(
        _ action: RemoteCommand.SiteAction, in browser: BrowserViewController, done: @escaping (String?) -> Void
    ) {
        guard let tab = browser.currentTab, !browser.isPageCovered,
            var model = SiteSettingsModel(page: tab.url, isPrivate: tab.isPrivate)
        else { return done("no-site") }
        switch action {
        case .fitToWidth:
            guard tab.webView != nil else { return done("no-site") }
            browser.fitToWidth(tab)
            done(nil)
        case .clearData:
            guard model.canClearData else { return done("dimmed") }
            Task {
                let removed = await model.clearData()
                browser.applySiteSettings(to: tab, reload: true)
                done(removed == nil ? "clear-unsupported" : "cleared")
            }
        case .reset:
            guard model.canReset else { return done("dimmed") }
            model.reset()
            tab.applyZoom(nil)
            browser.applySiteSettings(to: tab, reload: true)
            done("reset")
        case .setHomePage:
            // Never a private tab's page: its address would be saved (`HomePage`).
            guard let address = HomePage.address(of: tab.url, isPrivate: tab.isPrivate) else { return done("dimmed") }
            BrowserSettings.shared.homePage = address
            done("home-set")
        }
    }

    /// Zoom Out, Zoom In and the zoom level's reset, as in the menu (kept for the site; in a
    /// private tab for private tabs only, in memory).
    static func zoom(_ zoom: RemoteCommand.Zoom, in browser: BrowserViewController) -> String? {
        guard let tab = browser.currentTab, !browser.isPageCovered, tab.webView != nil else { return "no-page" }
        switch zoom {
        case .zoomOut: browser.run(.zoomOut)
        case .zoomIn: browser.run(.zoomIn)
        case .reset: browser.run(.zoomReset)
        }
        return nil
    }
}
