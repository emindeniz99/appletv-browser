//
//  SiteSwitches.swift
//  BrowserCore
//
//  The page menu's Request Desktop Website and Pointer Mode set a site's choice (2026-11-14). They
//  write the same record as Website Settings (`SitePreferences`): nil is Default. The rest of the
//  site's choices are Website Settings' rows.
//

import Foundation

public enum SiteSwitches {
    /// The page menu's Request Desktop Website: switches the site between the desktop agent and
    /// the one it gets otherwise. `requestAs` is the site's own choice, `fallback` what Default
    /// gives. Turning it off goes back to Default, unless Default is the desktop agent too; then
    /// the site asks as an iPhone, so it serves its mobile page. Not as an Apple TV: WebKit's own
    /// agent is a Mac string too, and sites kept their desktop page
    /// (docs/bugs/2026-12-07-request-desktop-off-stays-desktop.md). A choice equal to Default is
    /// stored as Default.
    public static func toggled(requestDesktop requestAs: UserAgentMode?, fallback: UserAgentMode) -> UserAgentMode? {
        let isDesktop = (requestAs ?? fallback) == .desktop
        let next: UserAgentMode = isDesktop ? (fallback == .desktop ? .iPhone : fallback) : .desktop
        return next == fallback ? nil : next
    }

    /// Pointer Mode in the page menu: `choice` for the site, or Default when Default already gives
    /// it (`fallback`, the profile's or a parent site's choice), so the site follows Settings
    /// again. Lighting the mode the site has already is how a choice is undone.
    public static func chosen(pointer choice: PointerMode, fallback: PointerMode) -> PointerMode? {
        choice == fallback ? nil : choice
    }
}
