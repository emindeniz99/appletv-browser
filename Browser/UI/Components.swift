//
//  Components.swift
//  Browser
//
//  Shared SwiftUI building blocks for the 10-foot UI.
//

import BrowserCore
import SwiftUI

/// The SwiftUI and UIKit side of `DesignTokens` (BrowserCore): which appearance the app draws, and a
/// token turned into the framework's colour. Every value comes from DESIGN.md through the module;
/// `scripts/lint/design-tokens.py` fails on a colour, font size or radius written out anywhere else.
enum Theme {
    /// The Top Shelf's pictures are drawn once and kept, so in one appearance: Dark, as design stage
    /// 7 part A pinned them. The app itself follows the system's appearance since part B.
    static let topShelfAppearance = DesignAppearance.dark

    /// The window follows the system's appearance (design stage 7 part B turned Light on), unless
    /// `-WBAppearance` asks for one for this launch (docs/testing.md). Every colour below is dynamic,
    /// so the views under it follow a change of the system's appearance as it happens.
    static func applyAppearance(to window: UIWindow) {
        guard let choice = TestMode.appearance else {
            window.overrideUserInterfaceStyle = .unspecified
            return
        }
        let system: DesignAppearance = window.screen.traitCollection.userInterfaceStyle == .light ? .light : .dark
        window.overrideUserInterfaceStyle = choice.resolved(system: system) == .light ? .light : .dark
    }

    /// Keeps the window in the appearance it has while the app is in the background, until
    /// `applyAppearance` lets it follow the system again as the app comes back. In the background
    /// the system redraws the app in the other appearance too, for its snapshots; the start page's
    /// views rebuilt for that and came back with nothing focused
    /// (FocusTransitions/testBackgroundAndForeground, once Light was on).
    static func holdAppearance(of window: UIWindow) {
        window.overrideUserInterfaceStyle = window.traitCollection.userInterfaceStyle
    }

    /// The token in the appearance and contrast it is drawn in: a dynamic colour, resolved again
    /// whenever the view's traits change (Light or Dark, Increase Contrast), so a view that set it
    /// once follows a change of either.
    static func color(_ token: ColorToken) -> Color { Color(uiColor: uiColor(token)) }
    nonisolated static func uiColor(_ token: ColorToken) -> UIColor {
        dynamic { token.value(in: $0, increasedContrast: $1) }
    }

    /// The token's value in one appearance, whatever the view draws: for a glyph that always sits
    /// on the same dark disc (the favourite star on `badge-disc`).
    static func color(_ token: ColorToken, in appearance: DesignAppearance) -> Color { token[appearance].color }

    /// A colour the tokens choose per appearance and contrast (a label on the accent, a
    /// monogram's letter), as a dynamic colour. UIKit and SwiftUI call `pick` from whatever thread
    /// draws, so it is made here, in a nonisolated function (docs/crash-audit.md).
    nonisolated static func dynamic(
        _ pick: @escaping @Sendable (_ appearance: DesignAppearance, _ increasedContrast: Bool) -> DesignColor
    ) -> UIColor {
        UIColor { traits in pick(traits.designAppearance, traits.increasedContrast).uiColor }
    }

    /// Black or white for a label on a coloured fill, by contrast (DESIGN.md, Colors): black is
    /// `label-on-focus`, white `primary`'s Dark value. The same in both appearances.
    nonisolated static func ink(isDark: Bool) -> DesignColor {
        isDark ? ColorToken.labelOnFocus[.dark] : ColorToken.primary[.dark]
    }

    /// The traits a colour depends on: what a UIKit view that sets a layer's `CGColor` registers for.
    static let colorTraits: [UITrait] = [UITraitUserInterfaceStyle.self, UITraitAccessibilityContrast.self]

    /// For UIKit's layers, which take a `CGColor` once: the token resolved for `traits`. A view that
    /// sets one sets it again on a trait change (`registerForTraitChanges`).
    static func cgColor(_ token: ColorToken, for traits: UITraitCollection) -> CGColor {
        uiColor(token).resolvedColor(with: traits).cgColor
    }

    /// The accent the user picked in Settings. Reading it in a view's body subscribes the view to
    /// changes, so a new theme repaints every open screen.
    static var accent: Color { BrowserSettings.shared.accentTheme.color }

    /// TEMPORARY (Design Options, design stage 7 part B): the drawings the owner compares on the TV
    /// (Settings > Advanced). Reading it in a body subscribes the view, as `accent` does.
    static var designOptions: DesignOptions { BrowserSettings.shared.designOptions }

    /// The tint of the chrome's glass over a page: one token for the toolbar, the menus, the pill, the
    /// toasts and the sidebar, so they draw one grey (design check of stage 6a: three greys). The
    /// Design Options' lighter glass reaches the large surfaces only (`followsGlassOption`): on the
    /// pill, the toasts and the name chip the tint alone carries the text, 3.4:1 at 45%.
    static func chromeTint(isPrivate: Bool, followsGlassOption: Bool = true) -> ColorToken {
        DesignOptions.chromeTint(isPrivate: isPrivate, glass: followsGlassOption ? designOptions.glass : .darker)
    }

    /// The backdrop of every native screen: one solid colour, as DESIGN.md's content layer is.
    static var backdrop: Color { color(.neutral) }

    /// Deterministic colour for a site monogram.
    static func color(for seed: String) -> Color { color(SiteMonogram.token(forSeed: seed)) }

    /// A site icon's corner for its size (DESIGN.md, Shapes).
    static func iconCorner(_ size: CGFloat) -> CGFloat { size * RadiusToken.iconRatio }

    /// The rounded square of a site icon of this size, with continuous corners.
    static func iconShape(_ size: CGFloat) -> RoundedRectangle {
        RoundedRectangle(cornerRadius: iconCorner(size), style: .continuous)
    }
}

extension UITraitCollection {
    /// Light for a Light view, Dark otherwise (tvOS has no third style).
    nonisolated var designAppearance: DesignAppearance { userInterfaceStyle == .light ? .light : .dark }
    /// Increase Contrast (Settings > Accessibility > Display & Text Size).
    nonisolated var increasedContrast: Bool { accessibilityContrast == .high }
}

extension DesignColor {
    var color: Color {
        Color(.sRGB, red: components.red, green: components.green, blue: components.blue, opacity: alpha)
    }
    nonisolated var uiColor: UIColor {
        UIColor(red: components.red, green: components.green, blue: components.blue, alpha: alpha)
    }
}

extension RadiusToken {
    var radius: CGFloat { CGFloat(value) }
    /// The rounded rectangle of this radius, with continuous corners as everywhere in the app.
    var shape: RoundedRectangle { RoundedRectangle(cornerRadius: radius, style: .continuous) }
}

extension AccentTheme {
    /// The accent in the appearance it is drawn in (dynamic, as `Theme.color`).
    var color: Color { Color(uiColor: uiColor) }
    var uiColor: UIColor { Theme.dynamic { appearance, _ in color(in: appearance) } }

    /// `name` from the catalog: BrowserCore has no resources of its own.
    var localizedName: String {
        switch self {
        case .ocean: String(localized: "Ocean", comment: "Accent color name")
        case .nebula: String(localized: "Nebula", comment: "Accent color name")
        case .emerald: String(localized: "Emerald", comment: "Accent color name")
        case .sunset: String(localized: "Sunset", comment: "Accent color name")
        case .rose: String(localized: "Rose", comment: "Accent color name")
        case .lavender: String(localized: "Lavender", comment: "Accent color name")
        case .classic: String(localized: "Classic", comment: "Accent color name: white")
        case .crimson: String(localized: "Crimson", comment: "Accent color name")
        case .sky: String(localized: "Sky", comment: "Accent color name")
        case .gold: String(localized: "Gold", comment: "Accent color name")
        }
    }

    /// What a label drawn on the accent is: black on the light accents (`labelIsDark`).
    var labelColor: Color { Color(uiColor: labelUIColor) }
    var labelUIColor: UIColor { Theme.dynamic { appearance, _ in Theme.ink(isDark: labelIsDark(in: appearance)) } }
}

extension UserAgentMode {
    /// `name` from the catalog: BrowserCore has no resources of its own. iPad and iPhone are
    /// product names and stay as they are.
    var localizedName: String {
        switch self {
        case .desktop: String(localized: "Desktop (Mac)")
        case .iPad, .iPhone: name
        case .appleTV: String(localized: "Apple TV (default)")
        }
    }

    /// `shortName` from the catalog.
    var localizedShortName: String {
        switch self {
        case .desktop:
            String(localized: "Desktop", comment: "Kind of website requested, as in “Requesting Desktop sites”")
        case .iPhone: String(localized: "Mobile", comment: "Kind of website requested, as in “Requesting Mobile sites”")
        case .iPad, .appleTV: shortName
        }
    }
}

extension SiteColor {
    var color: Color { Color(red: red, green: green, blue: blue) }
}

/// What a site tile draws where its icon is not (yet): the first letter on the site's monogram
/// colour, in black or white by contrast, or a globe on the neutral monogram for a host that is not
/// a name (`SiteMonogram`). The start page's tiles and the Top Shelf's pictures both draw it.
struct MonogramGlyph: View {
    let monogram: SiteMonogram
    /// The tile's side: the glyph is sized from it, so it is part of the picture and not text that
    /// Larger Text should grow.
    let size: CGFloat

    var body: some View {
        let monogram = monogram
        let ink = Color(
            uiColor: Theme.dynamic { appearance, _ in Theme.ink(isDark: monogram.labelIsDark(in: appearance)) })
        switch monogram {
        case .letter(let letter, _):
            Text(letter)
                // Icon art: the letter scales with its tile, so it is not a text size.
                .font(.system(size: size * 0.48, weight: .semibold))
                .foregroundStyle(ink)
        case .globe:
            Image(systemName: "globe")
                .resizable().scaledToFit()
                .frame(width: size * 0.5, height: size * 0.5)
                .foregroundStyle(ink)
        }
    }
}

/// A site's icon (from FaviconStore) on white, over a monogram that shows until the icon arrives
/// or when the site has none. A favourite with its site's large icon (`FavoriteIcon`) shows that
/// instead, filling the tile, on the site's colour.
struct FaviconView: View {
    let url: URL
    var size: CGFloat = 96
    /// False for private tabs: only an icon already in the cache is shown.
    var allowsNetwork = true
    /// A favourite's large icon; its file may be gone from Caches, and then the favicon shows.
    var favoriteIcon: FavoriteIcon? = nil
    /// For a site tile (DESIGN.md, Layout): a small favicon is not enlarged onto the white plate. It is
    /// drawn at its own size at most, and one under 64 pixels gives way to the monogram, as on the Top
    /// Shelf (`SiteMonogram.iconSide`). Lists draw their small icons as they always did.
    var smallIconsGiveWay = false

    @State private var icon: UIImage?
    @State private var largeIcon: UIImage?

    /// A site icon is drawn for a white page, so it keeps a white plate in both appearances. In Light
    /// the plate meets the backdrop at 1.1:1, so the tile draws its edge (`surfaceEdge`).
    private static let plate = Color.white

    private var host: String { URLResolver.displayHost(url) }

    /// The favicon on its white plate. A site icon is drawn for a white page, so it keeps one.
    @ViewBuilder
    private func faviconPlate(_ icon: UIImage) -> some View {
        let room = size * (1 - 2 * 0.18)
        let pixels = Double(max(icon.size.width, icon.size.height) * icon.scale)
        let side = smallIconsGiveWay ? SiteMonogram.iconSide(pixels: pixels, room: room, isLarge: false) : room
        if let side {
            // The plate is the whole tile: a fitted plate left a frame of the host's monogram colour
            // round the logo, which is unrelated to it. The icon sits at its own size in the middle.
            ZStack {
                RoundedRectangle(cornerRadius: Theme.iconCorner(size), style: .continuous).fill(Self.plate)
                Image(uiImage: icon).resizable().interpolation(.high).scaledToFit().frame(width: side, height: side)
            }
        }
    }

    var body: some View {
        let monogram = SiteMonogram.of(host: host)
        ZStack {
            // Flat: the content layer has no gradient (DESIGN.md, Elevation & Depth).
            RoundedRectangle(cornerRadius: Theme.iconCorner(size), style: .continuous)
                .fill(Theme.color(monogram.background))
            MonogramGlyph(monogram: monogram, size: size)
            if let largeIcon {
                // Drawn for a home screen: edge to edge, on the site's colour where it has
                // transparent parts.
                ZStack {
                    RoundedRectangle(cornerRadius: Theme.iconCorner(size), style: .continuous)
                        .fill(favoriteIcon?.color.flatMap(SiteColor.init(hex:))?.color ?? Self.plate)
                    Image(uiImage: largeIcon).resizable().interpolation(.high).scaledToFit()
                }
            } else if let icon {
                faviconPlate(icon)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: Theme.iconCorner(size), style: .continuous))
        .surfaceEdge(Theme.iconShape(size))
        // Always shown next to the site's name, so VoiceOver skips the icon and its monogram.
        .accessibilityHidden(true)
        .task(id: "\(url.absoluteString)|\(favoriteIcon?.file ?? "")") {
            largeIcon = favoriteIcon.flatMap { FavoriteIconStore.shared.image(file: $0.file) }
            guard largeIcon == nil else { return }
            icon = FaviconStore.shared.cachedImage(for: url)
            if icon == nil { icon = await FaviconStore.shared.image(for: url, allowsNetwork: allowsNetwork) }
        }
    }
}

/// A site on the grid (DESIGN.md, Layout): the icon at 132 points with its title under it, then
/// the host. A cell is as wide as its column (260 on the start page); the system lifts the icon on
/// focus. One tile for the start page and Bookmarks. The icon and its lines start on the cell's
/// leading edge, so a shelf's first tile stands under the shelf's title, as the TV app aligns a
/// shelf to its title: centred in the cell it started 64 points in (design review, 2026-11-16).
struct SiteTile: View {
    let title: String
    let url: URL
    /// A second, quieter line under the title (the site's domain).
    var subtitle: String? = nil
    var badge: String? = nil
    var allowsNetwork = true
    /// A favourite's large icon from its site's manifest.
    var icon: FavoriteIcon? = nil
    /// Set on the first tile of the first shelf, where the start page's focus begins.
    var focus: FocusState<Bool>.Binding? = nil
    /// The tile Move lifted: it jiggles, the only one that does, as on the Home Screen (`TileCarry`,
    /// `TileJiggle`), and carries the move glyph, which says so under Reduce Motion too, where
    /// nothing jiggles.
    var isLifted = false
    let action: () -> Void

    /// The icon's side (DESIGN.md: "icon 132").
    static let iconSize: CGFloat = 132

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            // The whole tile turns and shakes, icon and title, as the Home Screen's apps do.
            TimelineView(.animation(paused: !isLifted || reduceMotion)) { timeline in
                let pose = TileJiggle.pose(
                    at: timeline.date.timeIntervalSinceReferenceDate, reduceMotion: reduceMotion || !isLifted)
                label
                    .rotationEffect(.radians(pose.angle))
                    .offset(x: pose.x, y: pose.y)
            }
        }
        .buttonStyle(.borderless)
        .startFocus(focus)
        .accessibilityElement(children: .combine)
    }

    private var label: some View {
        VStack(alignment: .leading, spacing: StartPageGrid.tileTitleGap) {
            FaviconView(
                url: url, size: Self.iconSize, allowsNetwork: allowsNetwork, favoriteIcon: icon,
                smallIconsGiveWay: true
            )
            // The system's lift and highlight on the icon alone, whatever it holds (an image
            // or a letter); the title stays put.
            .contentShape(.hoverEffect, Theme.iconShape(Self.iconSize))
            .hoverEffectDisabled()
            .hoverEffect(.highlight)
            .overlay(alignment: .topLeading) {
                if isLifted {
                    // Arrows every way: Left, Right, Up and Down carry it. On the dark disc, as
                    // the star is, and hidden from VoiceOver, which announces the move instead.
                    Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
                        .font(.caption2)
                        .foregroundStyle(Theme.color(.primary, in: .dark))
                        .padding(8)
                        .background(Theme.color(.badgeDisc), in: Circle())
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        .offset(x: -10, y: -10)
                        .accessibilityHidden(true)
                }
            }
            .overlay(alignment: .topTrailing) {
                if let badge {
                    // The star always sits on the dark `badge-disc`, so it is always the Dark
                    // star: the Light one is 1.1:1 there. It is part of the picture, so it
                    // grows with Larger Text only up to the largest size that is not an
                    // accessibility size; past that it covered the icon (stage 7 audit, L7, T2).
                    Image(systemName: badge)
                        .accessibilityLabel("On Start Page")
                        .font(.caption2)
                        .foregroundStyle(Theme.color(.favorite, in: .dark))
                        .padding(6)
                        .background(Theme.color(.badgeDisc), in: Circle())
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        .offset(x: 10, y: -10)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                // Two lines at the accessibility sizes, where one held only a few letters.
                Text(title)
                    .font(.caption)
                    .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                    .multilineTextAlignment(.leading)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(Theme.color(.secondary))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The solid background of a content panel (settings, tabs, bookmarks, history). Content
/// surfaces stay opaque, so text reads the same over any page and with any accessibility
/// setting.
struct PanelBackground: View {
    var body: some View {
        Theme.backdrop.ignoresSafeArea()
    }
}

/// The edge of a card, tile or plate on the backdrop (DESIGN.md, Accessibility; stage 7 audit, L10
/// and I1). In Light a white card on `neutral` is 1.1:1, so it gets a `hairline` edge; under Increase
/// Contrast the edge shows in both appearances and is `hairline-contrast` (`ColorToken.value`). In
/// Dark at the default contrast a card has no edge, as before.
private struct SurfaceEdge<S: InsettableShape>: ViewModifier {
    let shape: S
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content.overlay {
            if scheme == .light || contrast == .increased {
                shape.strokeBorder(Theme.color(.hairline), lineWidth: contrast == .increased ? 2 : 1)
                    .accessibilityHidden(true)
            }
        }
    }
}

/// A panel of the app's own that floats over a dimmed screen (the TV-only questions, the shared
/// link's question): the system's material, opaque `chrome-opaque` with a `hairline` edge under
/// Reduce Transparency, and a `hairline-contrast` edge under Increase Contrast (DESIGN.md,
/// Accessibility; stage 7 audit, I1 and R1).
private struct PanelSurface<S: InsettableShape>: ViewModifier {
    let shape: S
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content
            .background {
                if reduceTransparency {
                    shape.fill(Theme.color(.chromeOpaque))
                } else {
                    shape.fill(.regularMaterial)
                }
            }
            .overlay {
                if reduceTransparency || contrast == .increased {
                    shape.strokeBorder(Theme.color(.hairline), lineWidth: contrast == .increased ? 2 : 1)
                        .accessibilityHidden(true)
                }
            }
    }
}

/// The chrome's glass: the toolbar and its groups, the page menu, Share, the sidebar, the focused
/// control's name and the hints (DESIGN.md, Colors and Accessibility; design stage 7 part B).
///
/// - Over a page the system's glass is tinted with `Theme.chromeTint`, the one tint all the chrome
///   shares; over the app's own screens with `surface-raised-2`, where the dark tint left no visible
///   body and the untinted glass little more.
/// - It always has a `hairline` edge, `hairline-contrast` and 2 pt under Increase Contrast: over a
///   white page the Light glass had none (stage 7 audit, L3 and L5), and on the start page the Dark
///   toolbar's body measured 1.17:1.
/// - Under Reduce Transparency it is opaque: `chrome-opaque`, or `surface-private` in a private tab,
///   in place of the system's own opaque glass, which had no edge (R1).
private struct ChromeSurface<S: InsettableShape>: ViewModifier {
    let shape: S
    let isPrivate: Bool
    let overPage: Bool
    let followsGlassOption: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content
            .background {
                if reduceTransparency { shape.fill(Theme.color(isPrivate ? .surfacePrivate : .chromeOpaque)) }
            }
            .glassEffect(reduceTransparency ? .identity : glass, in: shape)
            .overlay {
                shape.strokeBorder(Theme.color(.hairline), lineWidth: contrast == .increased ? 2 : 1)
                    .accessibilityHidden(true)
            }
            // In Light the edge alone is 1.27:1 over a white page, and the toast, the pill and the
            // opaque menu under Reduce Transparency had no shadow (design check of stage 7 part B).
            .background {
                if scheme == .light {
                    // Cut out under the surface itself, which is translucent and would darken.
                    shape.fill(Theme.color(.shadowChrome)).blur(radius: 10).offset(y: 6)
                        .mask {
                            Rectangle().padding(-60).overlay { shape.blendMode(.destinationOut) }.compositingGroup()
                        }
                        .accessibilityHidden(true)
                }
            }
    }

    /// Over the app's own screens the glass takes `surface-raised-2`: untinted, the start page's
    /// toolbar body measured 1.17:1 on the Dark backdrop (design check of stage 6a).
    private var glass: Glass {
        .regular.tint(
            Theme.color(
                overPage
                    ? Theme.chromeTint(isPrivate: isPrivate, followsGlassOption: followsGlassOption)
                    : .surfaceRaised2))
    }
}

/// The light platter behind a focused control of the chrome (DESIGN.md, Focus: a light platter with
/// dark content), `platter-focus`. On the Light glass over a white page a bare white platter measured
/// 1.02:1 (stage 7 audit, L2 and R2), so in Light it has a `hairline-contrast` edge, 2 pt under
/// Increase Contrast in both appearances, and a shadow always. tvOS's High Contrast focus style has no
/// public API to read, so Increase Contrast stands in for it (I2).
struct FocusPlatter<S: InsettableShape>: View {
    let shape: S
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        shape.fill(Theme.color(.platterFocus))
            .overlay {
                if scheme == .light || contrast == .increased {
                    shape.strokeBorder(Theme.color(.hairlineContrast), lineWidth: contrast == .increased ? 2 : 1)
                }
            }
            .shadow(color: Theme.color(.scrimModal), radius: 10, y: 4)
            .accessibilityHidden(true)
    }
}

/// The selected look of the chrome (DESIGN.md, Focus, selected and the other states): the accent at
/// 18%, and under Increase Contrast a 2 pt accent outline (DESIGN.md, Accessibility).
struct SelectedWash<S: InsettableShape>: View {
    let shape: S
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        shape.fill(Theme.accent.opacity(FocusToken.selectedWash.value))
            .overlay {
                if contrast == .increased { shape.strokeBorder(Theme.accent, lineWidth: 2) }
            }
            .accessibilityHidden(true)
    }
}

extension View {
    /// See `SurfaceEdge`.
    func surfaceEdge(_ shape: some InsettableShape) -> some View { modifier(SurfaceEdge(shape: shape)) }

    /// See `PanelSurface`.
    func panelSurface(_ shape: some InsettableShape) -> some View { modifier(PanelSurface(shape: shape)) }

    /// See `ChromeSurface`.
    /// `followsGlassOption` false for the small pieces (the pill, toasts, the name chip, hints):
    /// see `Theme.chromeTint`.
    func chromeSurface(
        _ shape: some InsettableShape, isPrivate: Bool = false, overPage: Bool = true, followsGlassOption: Bool = true
    ) -> some View {
        modifier(
            ChromeSurface(
                shape: shape, isPrivate: isPrivate, overPage: overPage, followsGlassOption: followsGlassOption)
        )
    }
}

extension MotionPolicy {
    /// `animation` where items slide to their places, nil under Reduce Motion: they are put there
    /// at once (DESIGN.md, Accessibility).
    func animation(_ animation: Animation) -> Animation? { slides ? animation : nil }
}

/// The one style of a destructive row or button (DESIGN.md, Panels and Settings): its glyph and
/// its label in the `destructive` token, at rest and focused alike, so every destructive row reads
/// the same. `about` is the row's "about this setting" line, shown under it while it has focus.
struct DestructiveLabel: View {
    let title: LocalizedStringKey
    let systemImage: String
    var about: LocalizedStringKey?

    init(_ title: LocalizedStringKey, systemImage: String, about: LocalizedStringKey? = nil) {
        self.title = title
        self.systemImage = systemImage
        self.about = about
    }

    @Environment(\.isFocused) private var isFocused
    @Environment(\.panelExplanation) private var explanation

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: CGFloat(SpacingToken.md.value)) {
            Image(systemName: systemImage)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: CGFloat(SpacingToken.xs.value)) {
                Text(title)
                if isFocused, explanation == nil, let about {
                    Text(about)
                        .font(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityHidden(true)
                }
            }
        }
        .foregroundStyle(Theme.color(.destructive))
        .publishesExplanation(about, isFocused: isFocused)
    }
}

/// How wide a panel's content is (DESIGN.md, Layout): a list sits in the 1160 pt column with its
/// leading edge on the safe area; a grid uses the full 1760 pt between the safe area's sides.
enum PanelWidth {
    case list, full

    var points: CGFloat? { self == .list ? CGFloat(SpacingToken.listColumn.value) : nil }
}

/// The one panel style (DESIGN.md, Panels and Settings): the title in Title 2 on the safe area's
/// top leading corner, header buttons on the same line, trailing, and the content under it. Every
/// full-screen native screen draws its header through this, so every panel has the same insets:
/// `PanelContainer` for a panel of its own, `panelPage` for a page inside Settings' navigation.
struct PanelLayout<Content: View, Accessory: View>: View {
    let title: Text
    var width = PanelWidth.full
    @ViewBuilder var accessory: () -> Accessory
    @ViewBuilder var content: () -> Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat(SpacingToken.lg.value)) {
            // At the accessibility text sizes the title and the header buttons no longer share a
            // line: the buttons go on their own row under it (All Tabs in Turkish truncated and
            // wrapped them; design stage 7 review).
            let layout =
                typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: CGFloat(SpacingToken.lg.value)))
                : AnyLayout(HStackLayout(alignment: .center))
            layout {
                title
                    .font(.title2)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                if !typeSize.isAccessibilitySize { Spacer() }
                accessory()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // The header spans the full width, so as a focus section it catches
            // Up from content anywhere below and hands focus to the buttons.
            .focusSection()
            if let column = width.points {
                // A focused row grows past the column on both sides, with its shadow; the list
                // must not cut its trailing end at the column's edge. The column sits on the
                // leading side and the header's buttons on the trailing one, so the content is a
                // focus section the full width: Down from a header button finds the list under it.
                // Without it nothing lay under History's Clear History, and Down did nothing.
                content().frame(maxWidth: column, alignment: .topLeading).scrollClipDisabled()
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .focusSection()
            } else {
                content()
            }
        }
        // On the safe area itself: tvOS's is DESIGN.md's 60 pt top and 80 pt sides, so the
        // header sits on its top leading corner with no padding of its own. Padding on top of it
        // put panels at 170 pt; drawing it here and ignoring the system's squeezed the controls
        // inside (the Phone Remote panel's network rows).
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// Full-screen panel on a solid background in the one panel style; Menu closes it.
struct PanelContainer<Content: View, Accessory: View>: View {
    let title: LocalizedStringKey
    var width = PanelWidth.full
    let dismiss: () -> Void
    @ViewBuilder var accessory: () -> Accessory
    @ViewBuilder var content: () -> Content
    /// This panel's place in `PanelDismissals`.
    @State var dismissalID = UUID()

    var body: some View {
        ZStack {
            PanelBackground()
            PanelLayout(title: Text(title), width: width, accessory: accessory, content: content)
        }
        .onExitCommand(perform: dismiss)
        .onAppear { PanelDismissals.add(dismissalID, dismiss) }
        .onDisappear { PanelDismissals.remove(dismissalID) }
    }
}

extension EnvironmentValues {
    /// Set by a panel whose navigation draws each page in the panel style (Settings). A page
    /// pushed inside a panel that has its own header (This Site) keeps the system's title.
    @Entry var drawsPanelPages = false
}

/// `panelPage`'s body: the list panel's layout in Settings and Website Settings, the system's
/// title elsewhere.
private struct PanelPage<Content: View>: View {
    let title: Text
    let picture: PanelPicture?
    let content: Content
    @Environment(\.drawsPanelPages) private var drawsPanelPages
    /// The page that pushed this one, for a page with no picture of its own.
    @Environment(\.panelPicture) private var parentPicture

    var body: some View {
        if drawsPanelPages {
            let shown = picture ?? parentPicture ?? .symbol("globe")
            ListPanelLayout(title: title, picture: shown) { content }
                .environment(\.panelPicture, shown)
                .navigationTitle(title)
                .toolbar(.hidden, for: .navigationBar)
        } else {
            content.navigationTitle(title)
        }
    }
}

extension View {
    /// A page inside a panel's navigation (Settings and what it pushes, Website Settings): the
    /// list panel's layout (DESIGN.md, Panels and Settings), with `picture` on the leading half,
    /// or the picture of the page that pushed it. What Back does is not decided here: the
    /// navigation pops a pushed page, and only the panel's first page closes the panel
    /// (`SettingsView`).
    func panelPage(_ title: Text, picture: PanelPicture? = nil) -> some View {
        PanelPage(title: title, picture: picture, content: self)
    }

    func panelPage(_ title: LocalizedStringKey, picture: PanelPicture? = nil) -> some View {
        panelPage(Text(title), picture: picture)
    }

    /// A title that is not translated: a site, a script's or a profile's name.
    @_disfavoredOverload
    func panelPage<S: StringProtocol>(_ title: S, picture: PanelPicture? = nil) -> some View {
        panelPage(Text(title), picture: picture)
    }
}

/// What a list panel shows on its leading half (DESIGN.md, Panels and Settings).
enum PanelPicture: Equatable {
    /// One SF Symbol on the plate: a Settings page.
    case symbol(String)
    /// Website Settings: the site's tile icon on the plate and its host under it.
    case site(URL)
    /// The profile editor: the avatar, on no plate, and the name under it.
    case profile(ProfileAvatar, name: String)
    /// The update page: a QR code of `address` on the plate, and `caption` under it.
    case code(String, caption: String)
}

extension EnvironmentValues {
    /// The picture of the list panel page this view is on, which a page it pushes keeps when it
    /// has none of its own.
    @Entry var panelPicture: PanelPicture? = nil
    /// Where a list panel shows the focused row's explanation; nil outside one, where a row shows
    /// it under its title as before.
    @Entry var panelExplanation: PanelExplanation? = nil
}

/// The focused row's explanation in a list panel, shown under the picture. A row with one sets it
/// when it gains focus and clears it when it loses focus, so a row with none leaves it empty.
@Observable
final class PanelExplanation {
    private(set) var text: LocalizedStringKey?
    /// Counts the changes, for the cross-fade (`LocalizedStringKey` cannot be hashed).
    private(set) var revision = 0
    private var owner: UUID?

    func show(_ text: LocalizedStringKey?, for row: UUID) {
        owner = row
        guard text != self.text else { return }
        self.text = text
        revision += 1
    }

    func hide(for row: UUID) {
        guard owner == row else { return }
        owner = nil
        guard text != nil else { return }
        text = nil
        revision += 1
    }
}

/// Publishes a row's explanation to its list panel while the row has focus. Outside a list panel
/// it reports false, and the row draws the explanation itself.
private struct PublishesExplanation: ViewModifier {
    let text: LocalizedStringKey?
    let isFocused: Bool
    @Environment(\.panelExplanation) private var explanation
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onChange(of: isFocused, initial: true) { _, focused in
                guard let explanation else { return }
                if focused { explanation.show(text, for: id) } else { explanation.hide(for: id) }
            }
            .onDisappear { explanation?.hide(for: id) }
    }
}

extension View {
    /// See `PublishesExplanation`.
    func publishesExplanation(_ text: LocalizedStringKey?, isFocused: Bool) -> some View {
        modifier(PublishesExplanation(text: text, isFocused: isFocused))
    }
}

/// The list panel layout (DESIGN.md, Panels and Settings; owner, 2026-11-14), after tvOS's own
/// Settings: the title centred on the safe area's top edge, a 780 pt list on the trailing half
/// from 188 pt down, and on the leading half a picture with the focused row's explanation under
/// it. The positions are tvOS 27.2's own, measured on the 1920 x 1080 canvas, so they are laid out
/// on the screen, not inside the safe area. Only the list scrolls; nothing on the leading half
/// takes focus.
struct ListPanelLayout<Content: View>: View {
    let title: Text
    let picture: PanelPicture
    @ViewBuilder var content: () -> Content

    @State private var explanation = PanelExplanation()
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The leading half's centre: halfway between the screen's edge and the list.
    private static var leadingCentre: Double { SpacingToken.settingsListLeading / 2 }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            title
                .font(.title2.bold())
                .foregroundStyle(Theme.color(.secondary))
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .padding(.top, SpacingToken.safeTop.value)
                .accessibilityAddTraits(.isHeader)
            // At the accessibility text sizes the picture goes and the explanation starts at
            // the list's top (DESIGN.md, Accessibility).
            let showsPicture = !typeSize.isAccessibilitySize
            if showsPicture {
                PanelPictureView(picture: picture)
                    .frame(width: SpacingToken.settingsPicture.value)
                    .offset(
                        x: Self.leadingCentre - SpacingToken.settingsPicture.value / 2,
                        y: SpacingToken.settingsPictureTop.value)
            }
            explanationText
                .frame(width: SpacingToken.settingsExplanation.value, alignment: .top)
                .offset(
                    x: Self.leadingCentre - SpacingToken.settingsExplanation.value / 2,
                    y: showsPicture ? explanationTop : SpacingToken.settingsListTop.value)
            content()
                .environment(\.panelExplanation, explanation)
                // tvOS's own Settings sets its row labels at about 38 pt (Headline); the
                // system's Form rows are 31 pt otherwise.
                .font(.headline)
                // A focused row grows about 4 pt past the list on every side; the list must not
                // cut it.
                .scrollClipDisabled()
                .frame(width: SpacingToken.settingsListWidth.value)
                .frame(maxHeight: .infinity, alignment: .top)
                // Every list panel's rows are a Form, which keeps 35 pt above its first row on
                // tvOS 27.2 (a List keeps none; `contentMargins` does not remove it). Less that,
                // the first row starts at the token's 188 pt, as in tvOS's own Settings.
                .padding(.top, SpacingToken.settingsListTop.value - 35)
                .offset(x: SpacingToken.settingsListLeading)
                // The leading half holds nothing that takes focus, so Left from the list stays.
                .focusSection()
        }
        .ignoresSafeArea()
    }

    /// Under the picture, a gutter apart; the site's host and the profile's name sit between.
    private var explanationTop: Double {
        SpacingToken.settingsPictureTop.value + SpacingToken.settingsPicture.value + SpacingToken.gutter.value
            + (picture.hasCaption ? PanelPictureView.captionHeight : 0)
    }

    private var explanationText: some View {
        ZStack(alignment: .top) {
            if let text = explanation.text {
                Text(text)
                    .font(.body)
                    .foregroundStyle(Theme.color(.secondary))
                    .multilineTextAlignment(.center)
                    .lineLimit(5)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
                    .id(explanation.revision)
            }
        }
        .frame(maxWidth: .infinity)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: explanation.revision)
        // VoiceOver reads the explanation as the row's hint (`aboutHint`).
        .accessibilityHidden(true)
    }
}

extension SpacingToken {
    /// Where a list panel's list starts: the safe area's trailing edge less the list's width.
    static var settingsListLeading: Double {
        canvasWidth.value - safeSide.value - settingsListWidth.value
    }
}

extension PanelPicture {
    /// The site's host under the picture's square (a profile's name sits inside it).
    var hasCaption: Bool {
        switch self {
        case .symbol, .profile: false
        case .site, .code: true
        }
    }
}

/// A list panel's picture: a symbol or a site's icon on the plate, or a profile's avatar.
struct PanelPictureView: View {
    let picture: PanelPicture

    /// The caption's line, in Callout, and the space above it.
    static let captionHeight = SpacingToken.gutter.value + 46

    private var size: Double { SpacingToken.settingsPicture.value }

    var body: some View {
        VStack(spacing: SpacingToken.gutter.value) {
            switch picture {
            case .symbol(let name):
                plate {
                    Image(systemName: name)
                        // Icon art drawn to its plate (design-tokens.allow).
                        .font(.system(size: SpacingToken.settingsSymbol.value))
                        .foregroundStyle(Theme.color(.secondary))
                }
            case .site(let url):
                // The site tile's icon at the plate's size: the large icon, or the monogram;
                // never a small icon enlarged.
                FaviconView(url: url, size: size, allowsNetwork: false)
                caption(Text(verbatim: URLResolver.displayHost(url)))
            case .code(let address, let caption):
                plate { QRCodePicture(address: address, side: size - 2 * SpacingToken.gutter.value) }
                self.caption(Text(verbatim: caption))
            case .profile(let avatar, let name):
                // The avatar where the plate's middle would be, and its name a gutter under it,
                // inside the picture's square.
                VStack(spacing: SpacingToken.gutter.value) {
                    ProfileAvatarView(avatar: avatar, size: SpacingToken.settingsAvatar.value)
                    caption(Text(verbatim: name))
                }
                .padding(.top, (size - SpacingToken.settingsAvatar.value) / 2)
                .frame(height: size, alignment: .top)
            }
        }
        .accessibilityHidden(true)
    }

    private func plate(@ViewBuilder _ content: () -> some View) -> some View {
        ZStack {
            Theme.iconShape(size).fill(Theme.color(.surfaceRaised))
            content()
        }
        .frame(width: size, height: size)
        .surfaceEdge(Theme.iconShape(size))
    }

    private func caption(_ text: Text) -> some View {
        text.font(.callout).foregroundStyle(Theme.color(.primary)).lineLimit(1).truncationMode(.middle)
    }
}

/// A QR code of `address` for a phone's camera, on white with the quiet zone a camera needs, at
/// most `side` points and in whole points per module, so every module is an equal, sharp square.
struct QRCodePicture: View {
    let address: String
    let side: Double

    var body: some View {
        if let code = PageQRCode.image(for: address) {
            // Three more white modules, which with the generator's own make the four-module quiet
            // zone (as `PageQRCodeView` draws it).
            let module = max(1, (side / Double(code.width + 6)).rounded(.down))
            Image(decorative: code, scale: 1)
                .interpolation(.none)
                .resizable()
                .frame(width: module * Double(code.width), height: module * Double(code.height))
                .padding(module * 3)
                .background(.white, in: RadiusToken.lg.shape)
        }
    }
}

/// The open panels' own dismiss, newest last. The phone remote's Back (`PhoneScreen.back`)
/// closes a panel with it, as the remote's Back does, so whatever the panel does on closing
/// still happens (This Site reloads the page for a change that needs it).
@MainActor
enum PanelDismissals {
    private(set) static var open: [(id: UUID, dismiss: () -> Void)] = []

    static func add(_ id: UUID, _ dismiss: @escaping () -> Void) { open.append((id, dismiss)) }
    static func remove(_ id: UUID) { open.removeAll { $0.id == id } }
}

extension PanelContainer where Accessory == EmptyView {
    init(
        title: LocalizedStringKey, width: PanelWidth = .full, dismiss: @escaping () -> Void,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.width = width
        self.dismiss = dismiss
        self.accessory = { EmptyView() }
        self.content = content
    }
}

/// "Private" with the hand, on the private grey, wherever a private tab's screen needs saying so (the
/// QR code). Private is grey with the word, never purple (DESIGN.md, Colors; stage 7 audit, L5).
struct PrivatePill: View {
    var font: Font = .caption2

    var body: some View {
        Label("Private", systemImage: TabSwitchWords.privateSymbol)
            .font(font)
            .foregroundStyle(Theme.color(.primary))
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .background(Theme.color(.surfacePrivate), in: Capsule())
            .surfaceEdge(Capsule())
            .accessibilityLabel("Private Tab")
    }
}

/// A `Form` section's header or footer: the system's own text (uppercase headers, plain footers) in
/// `secondary`. The system's grey there measured 2.6:1 in Dark and 2.8:1 in Light (stage 7 review).
/// `scripts/lint/design-tokens.py` fails on a header or footer drawn without it. A line inside that
/// sets its own colour (a warning, a result) keeps it.
struct FormNote<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        content().foregroundStyle(Theme.color(.secondary))
    }
}

/// A text field in a `Form` whose placeholder reads (design stage 7 review): the system drew it at
/// 2.85:1 at rest and 1.68:1 on the focused field. At rest it is `secondary`; the focused field is a
/// white platter in both appearances, so there it takes `secondary`'s Light value (5.6:1 on white).
struct FormTextField: View {
    let label: Text
    @Binding var text: String
    /// What the empty field shows; the label when nil.
    var prompt: Text? = nil
    @FocusState private var isFocused: Bool

    init(_ titleKey: LocalizedStringKey, text: Binding<String>, prompt: Text? = nil) {
        self.label = Text(titleKey)
        self._text = text
        self.prompt = prompt
    }

    @_disfavoredOverload
    init(_ title: String, text: Binding<String>, prompt: Text? = nil) {
        self.label = Text(verbatim: title)
        self._text = text
        self.prompt = prompt
    }

    var body: some View {
        TextField(
            text: $text,
            prompt: (prompt ?? label)
                .foregroundStyle(isFocused ? Theme.color(.secondary, in: .light) : Theme.color(.secondary))
        ) { label }
        .focused($isFocused)
    }
}

/// A site in a list of the app's own: its icon, its title and its host, and a trailing note, on a
/// system card in the 1160 pt column. The search screen and History draw their rows with it, one
/// style for both (design check of stage 4).
struct SiteRowCard<Trailing: View>: View {
    let url: URL
    let title: String
    /// False for private tabs: only an icon already in the cache is shown.
    var allowsNetwork = true
    let action: () -> Void
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        Button(action: action) {
            HStack(spacing: 24) {
                FaviconView(url: url, size: 56, allowsNetwork: allowsNetwork)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: title).font(.callout).lineLimit(1)
                    Text(verbatim: URLResolver.displayHost(url)).font(.caption2)
                        .onFocusPlatter(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                trailing()
            }
            .padding(.horizontal, 30)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(RowCardStyle())
        .accessibilityElement(children: .combine)
    }
}

/// A row on a card in a list of the app's own (History, the search screen) and a text cell on the
/// start page (Save for Later, Recently Closed): `surface-raised` at rest,
/// with its edge in Light, and the light platter with dark content when focused, as tvOS Settings
/// draws its rows (DESIGN.md, Focus). The system's `.card` focus was a grey lift in Dark: 1.72:1
/// on the backdrop (design check of stage 7 part B). Text that is not `primary` takes its colour with
/// `onFocusPlatter`.
struct RowCardStyle: ButtonStyle {
    /// The card's corner: `lg` for a row in a list, `md` for the start page's text cells (DESIGN.md,
    /// Shapes).
    var radius = RadiusToken.lg

    func makeBody(configuration: Configuration) -> some View {
        Face(configuration: configuration, shape: radius.shape)
    }

    private struct Face: View {
        let configuration: ButtonStyleConfiguration
        let shape: RoundedRectangle
        @Environment(\.isFocused) private var isFocused

        var body: some View {
            configuration.label
                .foregroundStyle(isFocused ? Theme.color(.labelOnFocus) : Theme.color(.primary))
                .background {
                    if isFocused {
                        FocusPlatter(shape: shape)
                    } else {
                        shape.fill(Theme.color(.surfaceRaised)).surfaceEdge(shape)
                    }
                }
                .scaleEffect(configuration.isPressed ? 0.98 : 1)
                .animation(.easeOut(duration: 0.12), value: isFocused)
                .contentShape(shape)
        }
    }
}

/// A colour token on a row that turns into the light platter when focused: the token itself at rest,
/// its Light value on the platter, which is white in both appearances (`secondary` there is 5.6:1;
/// as `FormTextField`'s placeholder).
private struct OnFocusPlatter: ViewModifier {
    let token: ColorToken
    @Environment(\.isFocused) private var isFocused

    func body(content: Content) -> some View {
        content.foregroundStyle(isFocused ? Theme.color(token, in: .light) : Theme.color(token))
    }
}

extension View {
    /// See `OnFocusPlatter`.
    func onFocusPlatter(_ token: ColorToken) -> some View { modifier(OnFocusPlatter(token: token)) }
}

struct SectionHeader: View {
    let title: LocalizedStringKey
    var body: some View {
        // Sentence case in Callout and the primary colour (DESIGN.md, Typography): the uppercase,
        // letter-spaced header is not a tvOS pattern.
        Text(title)
            .font(.callout)
            .foregroundStyle(Theme.color(.primary))
            // VoiceOver's headings, and the phone remote's sections (`RemoteScreen`). The identifier
            // marks it as the browser's own, so the phone keeps it over a private tab too.
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("header")
    }
}
