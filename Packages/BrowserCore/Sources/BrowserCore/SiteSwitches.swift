//
//  SiteSwitches.swift
//  BrowserCore
//
//  The menu's THIS SITE buttons step a site's choice one press at a time (owner, 2026-11-08),
//  and the page menu's Request Desktop Website and Pointer Mode set one (2026-11-14). They write
//  the same record as Website Settings (`SitePreferences`): nil is Default.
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

    /// The page menu's Request Desktop Website: switches the site between the desktop agent and
    /// the one it gets otherwise. `requestAs` is the site's own choice, `fallback` what Default
    /// gives. Turning it off goes back to Default, unless Default is the desktop agent too; then
    /// the site asks as an Apple TV, the browser's own agent. A choice equal to Default is stored
    /// as Default.
    public static func toggled(requestDesktop requestAs: UserAgentMode?, fallback: UserAgentMode) -> UserAgentMode? {
        let isDesktop = (requestAs ?? fallback) == .desktop
        let next: UserAgentMode = isDesktop ? (fallback == .desktop ? .appleTV : fallback) : .desktop
        return next == fallback ? nil : next
    }

    /// Pointer Mode in the page menu: `choice` for the site, or Default when Default already gives
    /// it (`fallback`, Touch Surface or a parent site's choice), so the site follows Settings
    /// again. Lighting the mode the site has already is how a choice is undone.
    public static func chosen(pointer choice: SitePointerMode, fallback: SitePointerMode) -> SitePointerMode? {
        choice == fallback ? nil : choice
    }

    /// Site's Player: switches the site to the player it does not get now. `fullScreen` is the
    /// site's own choice, `fallback` what Default gives (Settings, or a parent site's choice).
    /// A choice equal to Default is stored as Default, so the site follows Settings again.
    public static func toggled(fullScreen: FullScreenPlayer?, fallback: FullScreenPlayer) -> FullScreenPlayer? {
        let next: FullScreenPlayer = (fullScreen ?? fallback) == .site ? .native : .site
        return next == fallback ? nil : next
    }
}
