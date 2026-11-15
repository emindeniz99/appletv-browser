//
//  DesignOptions.swift
//  BrowserCore
//
//  TEMPORARY (design stage 7 part B). Settings > Advanced > Design Options: three drawings of the
//  chrome the owner compares on the TV (DESIGN.md, The toolbar and The sidebar; ROADMAP 6g). The
//  defaults are the owner's lean. Once the owner settles, the chosen drawing becomes the only one and
//  this file, its settings, its tests, the two `chrome-tint-*-lighter` tokens and the Settings
//  section leave in one commit.
//

/// The toolbar as three glass groups (navigation, the address field, actions; tvOS 26's player) or
/// as one capsule around all three (visionOS). The controls and their places are the same.
public enum ToolbarDrawing: String, CaseIterable, Sendable {
    case threeGroups, oneBar
}

/// How dark the chrome's glass is over a page: `chrome-tint` (black 60% in Dark, white 60% in Light)
/// or the lighter `chrome-tint-lighter` (45%).
public enum GlassTone: String, CaseIterable, Sendable {
    case darker, lighter
}

/// The three choices together, as Settings stores them (TV-wide, not per profile: the owner compares
/// drawings, not preferences).
public struct DesignOptions: Equatable, Sendable {
    public var toolbar: ToolbarDrawing
    public var sidebar: SidebarWidth
    public var glass: GlassTone

    /// The owner's lean (ROADMAP 6g): three groups, the wide sidebar, the darker glass.
    public static let ownersLean = DesignOptions(toolbar: .threeGroups, sidebar: .wide, glass: .darker)

    public init(toolbar: ToolbarDrawing, sidebar: SidebarWidth, glass: GlassTone) {
        self.toolbar = toolbar
        self.sidebar = sidebar
        self.glass = glass
    }

    /// From the stored raw values; a missing or unknown one is the owner's lean.
    public init(toolbar: String?, sidebar: String?, glass: String?) {
        self.init(
            toolbar: toolbar.flatMap(ToolbarDrawing.init(rawValue:)) ?? Self.ownersLean.toolbar,
            sidebar: sidebar.flatMap(SidebarWidth.init(rawValue:)) ?? Self.ownersLean.sidebar,
            glass: glass.flatMap(GlassTone.init(rawValue:)) ?? Self.ownersLean.glass)
    }

    /// The tint of the chrome's glass over a page: one token for the toolbar, the menus, the pill,
    /// the toasts and the sidebar, so they draw one grey (design check, stage 6a: three greys).
    public static func chromeTint(isPrivate: Bool, glass: GlassTone) -> ColorToken {
        switch (isPrivate, glass) {
        case (false, .darker): .chromeTint
        case (true, .darker): .chromeTintPrivate
        case (false, .lighter): .chromeTintLighter
        case (true, .lighter): .chromeTintPrivateLighter
        }
    }
}
