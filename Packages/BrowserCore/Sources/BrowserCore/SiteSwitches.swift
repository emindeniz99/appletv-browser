//
//  SiteSwitches.swift
//  BrowserCore
//
//  The menu's THIS SITE buttons step a site's choice one press at a time (owner, 2026-11-08).
//  They write the same record as This Site (`SitePreferences`): nil is Default.
//

import Foundation

public enum SiteSwitches {
    /// Request As: Default, Apple TV, iPhone, iPad, Desktop, then Default again. A choice that
    /// gives what Default already gives (`fallback`) is stepped over: pressing would change
    /// nothing on screen.
    public static func next(requestAs: UserAgentMode?, fallback: UserAgentMode) -> UserAgentMode? {
        let order: [UserAgentMode?] = [nil, .appleTV, .iPhone, .iPad, .desktop]
        let start = order.firstIndex(of: requestAs) ?? 0
        for step in 1...order.count {
            let candidate = order[(start + step) % order.count]
            if candidate == nil || candidate != fallback { return candidate }
        }
        return nil
    }

    /// Pop-ups: Default (a window only after a click), Block, Allow, then Default.
    public static func next(popups: SitePopups?) -> SitePopups? {
        switch popups {
        case nil: .block
        case .block: .allow
        case .allow: nil
        }
    }

    /// Autoplay: Allow (nil, as always) or Block (false).
    public static func toggled(autoplay: Bool?) -> Bool? {
        autoplay == false ? nil : false
    }

    /// JavaScript: On (nil) or Off (false).
    public static func toggled(javaScript: Bool?) -> Bool? {
        javaScript == false ? nil : false
    }

    /// Site's Player: switches the site to the player it does not get now. `fullScreen` is the
    /// site's own choice, `fallback` what Default gives (Settings, or a parent site's choice).
    /// A choice equal to Default is stored as Default, so the site follows Settings again.
    public static func toggled(fullScreen: FullScreenPlayer?, fallback: FullScreenPlayer) -> FullScreenPlayer? {
        let next: FullScreenPlayer = (fullScreen ?? fallback) == .site ? .native : .site
        return next == fallback ? nil : next
    }
}
