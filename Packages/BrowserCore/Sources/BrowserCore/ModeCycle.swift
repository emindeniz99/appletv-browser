//
//  ModeCycle.swift
//  BrowserCore
//
//  Which way of using the remote a page is in, and what a held Select on it does (DESIGN.md,
//  "Smart focus and the pointer"; owner, 2026-11-13 and 2026-11-14). Smart focus is the default:
//  the arrows and swipes move a highlight between links, buttons, fields and players, and the page
//  scrolls where none lies that way. The pointer is one held Select away, for this page only, and
//  a site keeps a lasting choice in the page menu's Pointer Mode.
//
//  Until 2026-11-14 a held Select walked four modes in turn (pointer, links, Clicks Only, Scroll)
//  and wrote the profile's Touch Surface on the way. Now it switches one page between smart focus
//  and the pointer and writes nothing. The four modes stay in the code until the owner decides on
//  the trial; Scroll mode is reached only from Settings > Switch Modes With > Double Click (the old
//  menu's Scroll Mode went in design stage 6d).
//

/// The mode a page is in, from what decides it.
public enum PageMode {
    /// The mode of the page on screen: smart focus while VoiceOver runs (the pointer means nothing
    /// to someone who cannot see it); else what a held Select switched this page to (`page`, which
    /// a new page forgets); else the site's Pointer Mode (`site`); else the profile's own choice
    /// (`profile`, Settings > Siri Remote > Pointer Mode).
    public static func resolve(
        voiceOver: Bool, page: SitePointerMode?, site: SitePointerMode?, profile: SitePointerMode
    ) -> SitePointerMode {
        if voiceOver { return .smartFocus }
        return page ?? site ?? profile
    }

    /// The pointer a held Select brings to a smart-focus page: Clicks Only when the site or the
    /// profile chose it (a thumb that brushes the surface brushes it on this page too), else the
    /// pointer that moves with the thumb.
    public static func pointer(site: SitePointerMode?, profile: SitePointerMode) -> SitePointerMode {
        site == .clicksOnly || (site == nil && profile == .clicksOnly) ? .clicksOnly : .pointer
    }
}

/// What a held Select does on a page.
public enum HeldSelect: Equatable, Sendable {
    /// Smart focus: this page switches to the pointer (`mode`, Pointer or Clicks Only), which
    /// starts where the highlight was.
    case showPointer(SitePointerMode)
    /// The pointer shows: something that can be dragged under it (a slider, a map) is grabbed;
    /// anywhere else the page goes back to smart focus.
    case grabElseSmartFocus
    /// Scroll mode, entered by a double click (Switch Modes With): the page goes back to smart focus.
    case smartFocus
    /// Drag mode: the grab is dropped.
    case drop
    /// VoiceOver runs: the page stays in smart focus.
    case nothing

    /// The hold's action. `mode` is the page's (`PageMode.resolve`); `isScrolling` and
    /// `isDragging` are Scroll and Drag mode, which sit on top of it.
    public static func action(
        mode: SitePointerMode, isScrolling: Bool, isDragging: Bool, site: SitePointerMode?, profile: SitePointerMode,
        voiceOver: Bool
    ) -> HeldSelect {
        if isDragging { return .drop }
        if voiceOver { return .nothing }
        if isScrolling { return .smartFocus }
        switch mode {
        case .smartFocus: return .showPointer(PageMode.pointer(site: site, profile: profile))
        case .pointer, .clicksOnly: return .grabElseSmartFocus
        }
    }
}
