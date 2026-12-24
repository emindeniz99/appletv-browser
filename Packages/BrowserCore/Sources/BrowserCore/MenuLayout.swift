//
//  MenuLayout.swift
//  BrowserCore
//
//  The rules behind the chrome's changing parts: the page's offer in the toolbar's address field,
//  the page menu's rows and zoom level, and the toolbar's controls. Controls never move (owner,
//  2026-11-07): what does not apply is dimmed in its place.
//

import Foundation

/// What the page offers in the toolbar's address field (Play Video or Send Enter). The slot keeps
/// its width when it is empty, so nothing else in the toolbar shifts.
public enum MenuContext: Equatable, Sendable {
    case playVideo
    case sendEnter
    /// Takes back the last Skip Sponsored Segments skip in the page's player (`PageSponsorSkipper`).
    case undoSkip

    /// A text field with the page's focus wins over the page's video: Enter is what that field
    /// is waiting for, and the video stays one hold of Play/Pause away. A field the user filled
    /// that no longer has the focus loses to a video that is playing: the page has moved on to
    /// the video (a search that started it, docs/bugs/2026-12-16-stale-field-hides-play-video.md).
    /// With the video paused, or no video, it still offers Send Enter, for a page that took the
    /// focus off the field when the prompt filled it. Undo Skip, offered for seconds, comes before
    /// the video, which stays.
    public static func pick(
        field: OfferField?, hasVideo: Bool, isMediaPlaying: Bool, canUndoSkip: Bool = false
    ) -> MenuContext? {
        switch field {
        case .focused?: return .sendEnter
        case _ where canUndoSkip: return .undoSkip
        case .remembered? where !(hasVideo && isMediaPlaying): return .sendEnter
        default: return hasVideo ? .playVideo : nil
        }
    }
}

/// The field Send Enter would press Enter in, as `ActiveField.offer` reports it.
public enum OfferField: String, Sendable {
    /// It has the page's focus.
    case focused
    /// The user filled it through the prompt, the page is still on the same address and the
    /// field in it, but the focus is elsewhere.
    case remembered
}

/// The page menu's rows, in order (DESIGN.md, The page menu): what can be changed about the page
/// and its site, with Zoom first, as text size is the most common fix on a TV and Safari's page
/// menu starts with it. It replaced This Site's quick row (stage 5).
public enum PageMenuRow: String, CaseIterable, Sendable {
    /// Smaller, the level (Select goes back to Default), larger.
    /// While Reader shows, it steps Reader's own text size instead of the page's zoom.
    case zoom
    case reader
    /// Read Aloud, Pause Reading or Resume Reading: only while Reader shows, under Reader.
    case readAloud
    /// Dark Pages for this site: Default, Off, On or Automatic.
    case dark
    /// Reader's look, in Dark's place while Reader shows (Dark Pages does not reach the reader):
    /// Automatic, Light, Sepia, Grey, Dark, then the typefaces, System and Serif. One row for both,
    /// as Safari's Reader keeps them in one menu, so Reader's rows stay as they were.
    case readerTheme
    /// Hide Distracting Items (the element picker), or Show Hidden Items once the site has some.
    case hideItems
    case clearOverlays
    case find
    /// Top and Bottom, in one row.
    case topAndBottom
    /// Block Ads on This Site, with the page's blocked count.
    case blockAds
    case requestDesktop
    /// Pointer Mode for this site: Smart Focus, Pointer or Clicks Only.
    case pointerMode
    /// The lens beside the pointer, on or off (C6, `Magnifier`). Under Pointer Mode: both are
    /// about the pointer.
    case magnifier
    /// The full panel: pop-ups, autoplay, JavaScript, the player, site data and the rest.
    case websiteSettings

    /// The row's buttons, leading to trailing. `hasHiddenItems`: the site has hidden elements, so
    /// the row offers to show them again.
    public func actions(hasHiddenItems: Bool = false) -> [BrowserAction] {
        switch self {
        case .zoom: [.zoomOut, .zoomReset, .zoomIn]
        case .reader: [.reader]
        case .readAloud: [.readAloud]
        case .dark: PageMenu.darkChoices.map(BrowserAction.siteDarkPages)
        case .readerTheme:
            ReaderTheme.allCases.map(BrowserAction.readerTheme) + ReaderFont.allCases.map(BrowserAction.readerFont)
        case .hideItems: [hasHiddenItems ? .showHiddenItems : .hideItems]
        case .clearOverlays: [.clearOverlays]
        case .find: [.find]
        case .topAndBottom: [.scrollToTop, .scrollToBottom]
        case .blockAds: [.toggleSiteBlocking]
        case .requestDesktop: [.siteRequestDesktop]
        case .pointerMode: PointerMode.allCases.map(BrowserAction.sitePointerMode)
        case .magnifier: [.magnifier]
        case .websiteSettings: [.siteSettings]
        }
    }
}

public enum PageMenu {
    /// The rows shown, in order: on a page the twelve, and while Reader shows Read Aloud under
    /// Reader and Theme in Dark's place. Everything else keeps its place, so a row is found where
    /// it always is; Hide Distracting Items, Clear Overlays and Find are dimmed there, since they
    /// act on the page under the reader.
    public static func rows(inReader: Bool) -> [PageMenuRow] {
        PageMenuRow.allCases.filter { row in
            switch row {
            case .readAloud, .readerTheme: inReader
            case .dark: !inReader
            default: true
            }
        }
    }

    /// The rows that act on the page under the reader, dimmed while Reader shows.
    public static let dimmedInReader: Set<PageMenuRow> = [.hideItems, .clearOverlays, .find]

    /// Where focus starts when nothing is remembered (`MenuFocusMemory`): Zoom's larger, the
    /// zoom change asked for most on a TV. The level would reset the zoom on a stray Select.
    public static let initialFocus: BrowserAction = .zoomIn

    /// Where focus starts: the button remembered, or, where it has nothing to do on the page as it is
    /// (Larger at the largest zoom, the level back at Default), Zoom's larger, else its smaller. A
    /// button that is dimmed takes no focus, and the system would then choose: the first row, which
    /// on a page with a feed leaves the page.
    public static func startFocus(
        remembered: BrowserAction, isAvailable: (BrowserAction) -> Bool
    ) -> BrowserAction {
        [remembered, initialFocus, .zoomOut].first(where: isAvailable) ?? .siteSettings
    }

    /// Dark's choices, in the order they are listed: Default (nil, what Settings or a parent site
    /// gives), then Off, On and Automatic.
    public static let darkChoices: [DarkPages?] = [nil] + DarkPages.allCases

    /// The menu's width: 560 points, and the two-column width (860) at the accessibility text sizes,
    /// where the rows' names did not fit in 560 (stage 7 audit, T3).
    public static func width(accessibilitySize: Bool) -> Double {
        accessibilitySize ? SpacingToken.col2.value : SpacingToken.menuWidth.value
    }

    /// Where Pointer Mode's and Dark's choices open: beside the menu's trailing edge, 8 points off, as a system
    /// submenu opens; where that would run past the safe area (the wide menu beside the sidebar), beside
    /// its leading edge instead.
    public static func submenuLeading(menuLeading: Double, menuWidth: Double, submenuWidth: Double) -> Double {
        let gap = SpacingToken.sm.value
        let trailing = menuLeading + menuWidth + gap
        let limit = SpacingToken.canvasWidth.value - SpacingToken.safeSide.value
        return trailing + submenuWidth <= limit ? trailing : menuLeading - gap - submenuWidth
    }

    /// The row a page menu button is on; nil for an action the page menu does not have.
    public static func row(of action: BrowserAction) -> PageMenuRow? {
        PageMenuRow.allCases.first { row in
            row.actions(hasHiddenItems: false).contains(action) || row.actions(hasHiddenItems: true).contains(action)
        }
    }
}

/// What the page menu's Zoom row shows: the page's own level, which is not always the site's. A
/// page too wide for Default Page Zoom is fitted for that load only, and the site keeps no zoom
/// for it (`FitToWidth.afterLoad`), so reading the site's zoom showed "Default (175%)" over a
/// page at 100%.
public struct PageZoomLevel: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// The site's own zoom, which the owner chose.
        case site
        /// No zoom of the site's: Default Page Zoom.
        case standard
        /// No zoom of the site's, and this load was fitted to the screen's width.
        case fitted
    }

    /// The level the page is drawn at.
    public var zoom: Double
    public var kind: Kind

    public init(zoom: Double, kind: Kind) {
        self.zoom = zoom
        self.kind = kind
    }

    /// `page` is the zoom the page is drawn at, `site` the site's own zoom (nil for Default) and
    /// `defaultZoom` Settings' Default Page Zoom.
    public static func of(page: Double, site: Double?, defaultZoom: Double) -> PageZoomLevel {
        if site != nil { return PageZoomLevel(zoom: page, kind: .site) }
        return PageZoomLevel(zoom: page, kind: abs(page - defaultZoom) < 0.005 ? .standard : .fitted)
    }

    /// Whether Select on the level changes anything: it goes back to Default Page Zoom.
    public var canReset: Bool { kind != .standard }

    /// The level in whole percent.
    public var percent: Int { Int((zoom * 100).rounded()) }
}

/// The toolbar's controls, leading to trailing (DESIGN.md, The toolbar): the navigation group, the
/// address field and what sits inside it, the actions. Places never change: a control that does
/// not apply is dimmed and skipped by focus, never removed (owner's rule, 2026-11-07).
public enum ToolbarControl: String, CaseIterable, Sendable {
    case sidebar, back, forward
    /// Inside the address field: the page menu at its leading end, the address in its middle, the
    /// page's offer (Play Video or Send Enter) and Reload, or Stop while loading, at its trailing end.
    case pageMenu, address, pageOffer, reload
    case share, newTab, allTabs

    /// The three groups inside the capsule.
    public static let groups: [[ToolbarControl]] = [
        [.sidebar, .back, .forward], [.pageMenu, .address, .pageOffer, .reload], [.share, .newTab, .allTabs],
    ]

    /// A stable name for the UI tests, agent access and the phone's screen list (`toolbar.<name>`).
    public var identifier: String { "toolbar.\(rawValue)" }
}

/// What the toolbar's controls depend on.
public struct ToolbarContext: Equatable, Sendable {
    public var isStartPage: Bool
    public var canGoBack: Bool
    public var canGoForward: Bool
    /// The page has a site, so the page menu applies (an address with a host).
    public var hasSite: Bool
    /// What the page offers in the field's slot; nil leaves the slot empty, at its width.
    public var offer: MenuContext?
    /// The sidebar exists (stage 6b) and so does the Share menu (6b).
    public var hasSidebar: Bool
    public var hasShare: Bool
    /// Another open tab opened this one: on its first page Back returns there (`BackPress`).
    public var hasOpener: Bool

    public init(
        isStartPage: Bool, canGoBack: Bool, canGoForward: Bool, hasSite: Bool, offer: MenuContext? = nil,
        hasSidebar: Bool = false, hasShare: Bool = false, hasOpener: Bool = false
    ) {
        self.isStartPage = isStartPage
        self.canGoBack = canGoBack
        self.canGoForward = canGoForward
        self.hasSite = hasSite
        self.offer = offer
        self.hasSidebar = hasSidebar
        self.hasShare = hasShare
        self.hasOpener = hasOpener
    }
}

public enum ToolbarLayout {
    /// The capsule's width from its parts: its padding on each side, six 66-point buttons 12 apart in
    /// their two groups, the 720-point field, and 28 between the groups (DESIGN.md, The toolbar).
    public static var width: Double {
        let buttons = 6 * SpacingToken.control.value + 4 * SpacingToken.md.value
        return 2 * SpacingToken.md.value + buttons + SpacingToken.addressWidth.value + 2 * SpacingToken.groupGap.value
    }

    /// Whether `control` applies; a dimmed one keeps its place and focus passes over it.
    public static func isEnabled(_ control: ToolbarControl, in context: ToolbarContext) -> Bool {
        switch control {
        case .sidebar: context.hasSidebar
        case .back: context.canGoBack || (context.hasOpener && !context.isStartPage)
        case .forward: context.canGoForward
        case .pageMenu: !context.isStartPage && context.hasSite
        case .address, .newTab, .allTabs: true
        case .pageOffer: !context.isStartPage && context.offer != nil
        case .reload: !context.isStartPage
        case .share: context.hasShare && !context.isStartPage
        }
    }

    /// Whether `control` shows its screen open: the one whose menu is up (the page menu, Share), and
    /// the Sidebar button the whole time the sidebar is beside the toolbar, a menu opened from the
    /// toolbar then included.
    public static func isOpen(_ control: ToolbarControl, openControl: ToolbarControl?, sidebarOpen: Bool) -> Bool {
        control == openControl || (control == .sidebar && sidebarOpen)
    }

    /// The controls focus stops on, leading to trailing.
    public static func stops(in context: ToolbarContext) -> [ToolbarControl] {
        ToolbarControl.allCases.filter { isEnabled($0, in: context) }
    }

    /// Where focus goes when `control`, which has it, stops applying in `context` (Back on the
    /// first page, Forward on the last): the nearest control that applies, and of two as near, the
    /// one toward the address, where focus rests (DESIGN.md, Focus: never on something dimmed).
    /// A control that still applies keeps focus.
    public static func focus(after control: ToolbarControl, in context: ToolbarContext) -> ToolbarControl {
        guard !isEnabled(control, in: context) else { return control }
        let all = ToolbarControl.allCases
        guard let from = all.firstIndex(of: control), let address = all.firstIndex(of: .address) else {
            return .address
        }
        let towardAddress = address >= from ? 1 : -1
        for distance in 1..<all.count {
            for index in [from + towardAddress * distance, from - towardAddress * distance]
            where all.indices.contains(index) && isEnabled(all[index], in: context) {
                return all[index]
            }
        }
        return .address
    }

    /// One end group: three buttons with the toolbar's padding round them (246 points).
    private static var endGroup: Double { 3 * SpacingToken.control.value + 4 * SpacingToken.md.value }

    /// TEMPORARY (Design Options, `ToolbarDrawing.threeGroups`): where the three glass groups lie
    /// along a toolbar `width` wide with an `addressWidth` field, from its leading edge. Each group
    /// wraps its controls in the toolbar's padding, so every control keeps the place it has in the one
    /// capsule, and the groups stand 4 points apart: the 28-point group gap less both paddings, as the
    /// design concept draws them (docs/design/2026-11-12-safari-for-tvos-concept).
    public static func groups(width: Double, addressWidth: Double) -> [(start: Double, width: Double)] {
        let field = addressWidth + 2 * SpacingToken.md.value
        let gap = SpacingToken.groupGap.value - 2 * SpacingToken.md.value
        return [(0, endGroup), (endGroup + gap, field), (width - endGroup, endGroup)]
    }

    /// Where the page menu's leading edge hangs, under its button's (DESIGN.md, The toolbar): the
    /// button sits at the address field's leading end, inside the field's inset.
    public static func pageMenuLeading(toolbarLeading: Double) -> Double {
        toolbarLeading + endGroup + SpacingToken.groupGap.value - SpacingToken.md.value
            + (SpacingToken.control.value - SpacingToken.controlInset.value) / 2
    }

    /// Where Share's trailing edge hangs, under its button's: a menu hangs from its own button, on the
    /// side away from the toolbar's middle, so neither runs past the toolbar's end. Share used to hang
    /// from the toolbar's trailing end, 156 points past its button (design check of stage 6b).
    public static func shareTrailing(toolbarLeading: Double, width: Double) -> Double {
        toolbarLeading + width - 2 * SpacingToken.control.value - 3 * SpacingToken.md.value
    }
}
