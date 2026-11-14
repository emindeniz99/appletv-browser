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
    /// The app is Dark only until stage 7 turns Light on (docs/design/2026-11-12-safari-for-tvos.md).
    /// This is the one place that will change.
    static let appearance = DesignAppearance.dark

    static func color(_ token: ColorToken) -> Color { token[appearance].color }
    static func uiColor(_ token: ColorToken) -> UIColor { token[appearance].uiColor }

    /// The accent the user picked in Settings. Reading it in a view's body subscribes the view to
    /// changes, so a new theme repaints every open screen.
    static var accent: Color { BrowserSettings.shared.accentTheme.color }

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

extension DesignColor {
    var color: Color {
        Color(.sRGB, red: components.red, green: components.green, blue: components.blue, opacity: alpha)
    }
    var uiColor: UIColor {
        UIColor(red: components.red, green: components.green, blue: components.blue, alpha: alpha)
    }
}

extension RadiusToken {
    var radius: CGFloat { CGFloat(value) }
    /// The rounded rectangle of this radius, with continuous corners as everywhere in the app.
    var shape: RoundedRectangle { RoundedRectangle(cornerRadius: radius, style: .continuous) }
}

extension AccentTheme {
    var color: Color { color(in: Theme.appearance).color }
    var uiColor: UIColor { color(in: Theme.appearance).uiColor }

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
    var labelColor: Color { labelIsDark(in: Theme.appearance) ? .black : .white }
}

extension UserAgentMode {
    /// `name` from the catalog: BrowserCore has no resources of its own. iPad and iPhone are
    /// product names and stay as they are.
    var localizedName: String {
        switch self {
        case .desktop: String(localized: "Desktop (Mac Safari)")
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
        let ink = monogram.labelIsDark(in: Theme.appearance) ? Color.black : Color.white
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
                RoundedRectangle(cornerRadius: Theme.iconCorner(size), style: .continuous).fill(.white)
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
                        .fill(favoriteIcon?.color.flatMap(SiteColor.init(hex:))?.color ?? .white)
                    Image(uiImage: largeIcon).resizable().interpolation(.high).scaledToFit()
                }
            } else if let icon {
                faviconPlate(icon)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: Theme.iconCorner(size), style: .continuous))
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
/// focus. One tile for the start page and Bookmarks.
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
    let action: () -> Void

    /// The icon's side (DESIGN.md: "icon 132").
    static let iconSize: CGFloat = 132

    var body: some View {
        Button(action: action) {
            VStack(spacing: StartPageGrid.tileTitleGap) {
                FaviconView(
                    url: url, size: Self.iconSize, allowsNetwork: allowsNetwork, favoriteIcon: icon,
                    smallIconsGiveWay: true
                )
                // The system's lift and highlight on the icon alone, whatever it holds (an image
                // or a letter); the title stays put.
                .contentShape(.hoverEffect, Theme.iconShape(Self.iconSize))
                .hoverEffectDisabled()
                .hoverEffect(.highlight)
                .overlay(alignment: .topTrailing) {
                    if let badge {
                        Image(systemName: badge)
                            .accessibilityLabel("On Start Page")
                            .font(.caption2)
                            .foregroundStyle(Theme.color(.favorite))
                            .padding(6)
                            .background(Theme.color(.badgeDisc), in: Circle())
                            .offset(x: 10, y: -10)
                    }
                }
                VStack(spacing: 2) {
                    Text(title)
                        .font(.caption)
                        .lineLimit(1)
                    if let subtitle {
                        Text(subtitle)
                            .font(.caption2)
                            .foregroundStyle(Theme.color(.secondary))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderless)
        .startFocus(focus)
        .accessibilityElement(children: .combine)
    }
}

/// Icon + label button used in the menu and on the start page. These are controls, so they
/// take the system's Liquid Glass button style; the focus lift and highlight are the system's.
/// A switch (`isOn` not nil) shows its state: on, it is drawn in the accent colour. It stays one
/// button whatever its state, only its tint changes: the menu stays open after a switch is
/// pressed (`MenuBehavior`), and swapping between two buttons sent focus away from it, as it
/// did in This Site's quick row.
///
/// The style is `.glass` with the accent as the glass's tint (`chrome(isOn:)`), not
/// `.glassProminent` with a clear tint: with that, or in a `GlassEffectContainer`, a focus move
/// lit the other buttons of the row white for a moment (docs/bugs/2026-11-08-menu-flash.md).
struct ChromeButton: View {
    let title: LocalizedStringKey
    let systemImage: String
    var tint: Color = .white
    /// A switch's state; nil for a plain button.
    var isOn: Bool? = nil
    var isEnabled = true
    /// The name VoiceOver and the UI tests read, where the title shows a state (THIS SITE's
    /// Request As); nil reads the title.
    var label: LocalizedStringKey? = nil
    /// The value read instead of On or Off, for a choice of more than two.
    var value: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) { buttonLabel }
            .buttonStyle(.chrome(isOn: isOn == true))
            .buttonBorderShape(.roundedRectangle(radius: RadiusToken.lg.radius))
            .disabled(!isEnabled)
            .accessibilityLabel(label ?? title)
            .accessibilityValue(
                value.map { Text(verbatim: $0) } ?? isOn.map { $0 ? Text("On") : Text("Off") } ?? Text(verbatim: "")
            )
            .accessibilityAddTraits(isOn == true ? .isSelected : [])
    }

    private var buttonLabel: some View {
        ChromeButtonLabel(
            title: Text(title), systemImage: systemImage, tint: tint, isOn: isOn == true, isEnabled: isEnabled)
    }
}

extension PrimitiveButtonStyle where Self == GlassButtonStyle {
    /// The menu's and This Site's buttons: the system's glass, tinted with the accent while a
    /// switch is on. One style type for both states, so a switch stays one button.
    static func chrome(isOn: Bool) -> GlassButtonStyle {
        .glass(isOn ? .regular.tint(Theme.accent) : .regular)
    }
}

/// The glass turns light when focused, so the label turns dark with it. On the accent fill of
/// a switch that is on, the label is white, or black on a light accent. This Site's quick row
/// draws its buttons with it too.
///
/// `isFocused` changes at once, while the system's glass turns light within about 0.15 s and
/// dark again over about 0.35 s (measured in the simulator). So the label turns dark at once and
/// fades back over 0.35 s: switched at once, the button focus left showed a white label on its
/// still white glass, a blank white tile; faded in too, the button gaining focus did.
struct ChromeButtonLabel: View {
    let title: Text
    let systemImage: String
    let tint: Color
    let isOn: Bool
    let isEnabled: Bool
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: systemImage)
                .accessibilityHidden(true)
                .font(.headline)
                .foregroundStyle(isFocused ? Color.black : (isOn ? onAccent : tint))
                .frame(height: 46)
            title
                .font(.caption2)
                .foregroundStyle(isFocused ? Color.black : (isOn ? onAccent : Color.white.opacity(0.85)))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(width: 124, height: 100)
        .opacity(isEnabled ? 1 : FocusToken.disabledOpacity.value)
        .animation(isFocused ? nil : .easeInOut(duration: 0.35), value: isFocused)
    }

    private var onAccent: Color { BrowserSettings.shared.accentTheme.labelColor }
}

/// The solid background of a content panel (settings, tabs, bookmarks, history). Content
/// surfaces stay opaque, so text reads the same over any page and with any accessibility
/// setting.
struct PanelBackground: View {
    var body: some View {
        Theme.backdrop.ignoresSafeArea()
    }
}

/// Behind the menu: the system's glass over the page, so the page stays visible, tinted dark so
/// white labels read over a white page. With Reduce Transparency on, the system draws the glass
/// opaque.
struct MenuBackdrop: View {
    var body: some View {
        Color.clear
            .glassEffect(.regular.tint(Theme.color(.chromeTint)), in: .rect)
            .ignoresSafeArea()
    }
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

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: CGFloat(SpacingToken.md.value)) {
            Image(systemName: systemImage)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: CGFloat(SpacingToken.xs.value)) {
                Text(title)
                if isFocused, let about {
                    Text(about)
                        .font(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityHidden(true)
                }
            }
        }
        .foregroundStyle(Theme.color(.destructive))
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

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat(SpacingToken.lg.value)) {
            HStack(alignment: .center) {
                title
                    .font(.title2)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                accessory()
            }
            // The header spans the full width, so as a focus section it catches
            // Up from content anywhere below and hands focus to the buttons.
            .focusSection()
            if let column = width.points {
                // A focused row grows past the column on both sides, with its shadow; the list
                // must not cut its trailing end at the column's edge.
                content().frame(maxWidth: column, alignment: .topLeading).scrollClipDisabled()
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

/// `panelPage`'s body: the panel's header in Settings, the system's title elsewhere.
private struct PanelPage<Content: View>: View {
    let title: Text
    let width: PanelWidth
    let content: Content
    @Environment(\.drawsPanelPages) private var drawsPanelPages

    var body: some View {
        if drawsPanelPages {
            PanelLayout(title: title, width: width, accessory: { EmptyView() }, content: { content })
                .navigationTitle(title)
                .toolbar(.hidden, for: .navigationBar)
        } else {
            content.navigationTitle(title)
        }
    }
}

extension View {
    /// A page inside a panel's navigation (Settings and what it pushes): the panel's header and
    /// insets in place of the system's navigation bar, the list in the 1160 pt column. What Back
    /// does is not decided here: the navigation pops a pushed page, and only the panel's first
    /// page closes the panel (`SettingsView`).
    func panelPage(_ title: Text, width: PanelWidth = .list) -> some View {
        PanelPage(title: title, width: width, content: self)
    }

    func panelPage(_ title: LocalizedStringKey, width: PanelWidth = .list) -> some View {
        panelPage(Text(title), width: width)
    }

    /// A title that is not translated: a site, a script's or a profile's name.
    @_disfavoredOverload
    func panelPage<S: StringProtocol>(_ title: S, width: PanelWidth = .list) -> some View {
        panelPage(Text(title), width: width)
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

/// "Private" in white on a purple capsule, shown wherever a private tab is on screen (the HUD
/// draws the same pill in UIKit).
struct PrivatePill: View {
    var font: Font = .caption2

    var body: some View {
        Label("Private", systemImage: "eye.slash.fill")
            .font(font)
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .background(Color.purple, in: Capsule())
            .accessibilityLabel("Private Tab")
    }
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
