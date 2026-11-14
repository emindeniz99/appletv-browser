//
//  MenuLayout.swift
//  BrowserCore
//
//  The rules behind the Play/Pause menu's changing parts. The menu's buttons never move (owner,
//  2026-11-07), so what changes lives in fixed places: one context slot at the top right, and
//  the four tab thumbnails.
//

import Foundation

/// What the menu's context slot offers. The slot keeps its place when it is empty, so nothing
/// else in the menu shifts.
public enum MenuContext: Equatable, Sendable {
    case playVideo
    case sendEnter

    /// A text field the user is typing into wins over the page's video: Enter is what that
    /// field is waiting for, and the video stays one hold of Play/Pause away.
    public static func pick(hasActiveField: Bool, hasVideo: Bool) -> MenuContext? {
        if hasActiveField { return .sendEnter }
        if hasVideo { return .playVideo }
        return nil
    }
}

/// The tabs the menu shows as thumbnails.
public enum RecentTabs {
    /// The menu's TABS row has room for four.
    public static let limit = 4

    /// The current tab first, then the tabs most recently used, then the newest of the rest
    /// (tabs a launch restored have not been used yet). `used` is most recent first and may
    /// name tabs that have closed since; `all` is in tab order, newest last.
    public static func pick<ID: Hashable>(current: ID?, used: [ID], all: [ID], limit: Int = limit) -> [ID] {
        let open = Set(all)
        var picked: [ID] = []
        let candidates = [current].compactMap { $0 } + used + all.reversed()
        for id in candidates where open.contains(id) && !picked.contains(id) {
            picked.append(id)
            if picked.count == limit { break }
        }
        return picked
    }
}

/// The page menu's rows, in order (DESIGN.md, The page menu): what can be changed about the page
/// and its site, with Zoom first, as text size is the most common fix on a TV and Safari's page
/// menu starts with it. It replaced This Site's quick row (stage 5).
public enum PageMenuRow: String, CaseIterable, Sendable {
    /// Smaller, the level (Select goes back to Default), larger.
    case zoom
    case reader
    case dark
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
    /// The full panel: pop-ups, autoplay, JavaScript, the player, site data and the rest.
    case websiteSettings

    /// The row's buttons, leading to trailing. `hasHiddenItems`: the site has hidden elements, so
    /// the row offers to show them again.
    public func actions(hasHiddenItems: Bool = false) -> [BrowserAction] {
        switch self {
        case .zoom: [.zoomOut, .zoomReset, .zoomIn]
        case .reader: [.reader]
        case .dark: [.toggleDarkPages]
        case .hideItems: [hasHiddenItems ? .showHiddenItems : .hideItems]
        case .clearOverlays: [.clearOverlays]
        case .find: [.find]
        case .topAndBottom: [.scrollToTop, .scrollToBottom]
        case .blockAds: [.toggleSiteBlocking]
        case .requestDesktop: [.siteRequestDesktop]
        case .pointerMode: SitePointerMode.allCases.map(BrowserAction.sitePointerMode)
        case .websiteSettings: [.siteSettings]
        }
    }
}

public enum PageMenu {
    /// Where focus starts when nothing is remembered (`MenuFocusMemory`): Zoom's larger, the
    /// zoom change asked for most on a TV. The level would reset the zoom on a stray Select.
    public static let initialFocus: BrowserAction = .zoomIn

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
