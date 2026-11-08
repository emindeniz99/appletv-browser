//
//  Components.swift
//  Browser
//
//  Shared SwiftUI building blocks for the 10-foot UI.
//

import BrowserCore
import SwiftUI

enum Theme {
    /// The accent the user picked in Settings. Reading it in a view's body subscribes the view to
    /// changes, so a new theme repaints every open screen.
    static var accent: Color { BrowserSettings.shared.accentTheme.color }
    static let backdrop = LinearGradient(
        colors: [Color(red: 0.05, green: 0.06, blue: 0.11), Color(red: 0.02, green: 0.02, blue: 0.04)],
        startPoint: .topLeading, endPoint: .bottomTrailing)

    /// Deterministic colour for a site monogram.
    static func color(for seed: String) -> Color {
        let palette: [Color] = [
            Color(red: 0.95, green: 0.33, blue: 0.31), Color(red: 1.0, green: 0.62, blue: 0.2),
            Color(red: 0.2, green: 0.78, blue: 0.45), Color(red: 0.16, green: 0.65, blue: 0.95),
            Color(red: 0.55, green: 0.42, blue: 0.98), Color(red: 0.93, green: 0.36, blue: 0.68),
            Color(red: 0.1, green: 0.74, blue: 0.74), Color(red: 0.98, green: 0.78, blue: 0.2),
        ]
        let hash = seed.unicodeScalars.reduce(5381) { ($0 << 5) &+ $0 &+ Int($1.value) }
        return palette[abs(hash) % palette.count]
    }
}

extension AccentTheme {
    var color: Color { Color(red: rgb.red, green: rgb.green, blue: rgb.blue) }
    var uiColor: UIColor { UIColor(red: rgb.red, green: rgb.green, blue: rgb.blue, alpha: 1) }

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
    var labelColor: Color { labelIsDark ? .black : .white }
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

/// A site's icon (from FaviconStore) on white, over a coloured monogram that shows until the
/// icon arrives or when the site has none. A favourite with its site's large icon
/// (`FavoriteIcon`) shows that instead, filling the tile, on the site's colour.
struct FaviconView: View {
    let url: URL
    var size: CGFloat = 96
    /// False for private tabs: only an icon already in the cache is shown.
    var allowsNetwork = true
    /// A favourite's large icon; its file may be gone from Caches, and then the favicon shows.
    var favoriteIcon: FavoriteIcon? = nil

    @State private var icon: UIImage?
    @State private var largeIcon: UIImage?

    private var host: String { URLResolver.displayHost(url) }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .fill(Theme.color(for: host).gradient)
            Text(String(host.first ?? "W").uppercased())
                .font(.system(size: size * 0.48, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
            if let largeIcon {
                // Drawn for a home screen: edge to edge, on the site's colour where it has
                // transparent parts.
                ZStack {
                    RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                        .fill(favoriteIcon?.color.flatMap(SiteColor.init(hex:))?.color ?? .white)
                    Image(uiImage: largeIcon).resizable().interpolation(.high).scaledToFit()
                }
            } else if let icon {
                ZStack {
                    RoundedRectangle(cornerRadius: size * 0.24, style: .continuous).fill(.white)
                    Image(uiImage: icon).resizable().interpolation(.high).scaledToFit().padding(size * 0.18)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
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

/// A large tile for a website: favicon + title.
struct SiteTile: View {
    let title: String
    let url: URL
    /// A second, quieter line under the title (the favorites grid shows the site's domain).
    var subtitle: String? = nil
    var badge: String? = nil
    var allowsNetwork = true
    /// A favourite's large icon from its site's manifest.
    var icon: FavoriteIcon? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 18) {
                FaviconView(url: url, size: 110, allowsNetwork: allowsNetwork, favoriteIcon: icon)
                    .overlay(alignment: .topTrailing) {
                        if let badge {
                            Image(systemName: badge)
                                .accessibilityLabel("On Start Page")
                                .font(.system(size: 22, weight: .bold))
                                .foregroundStyle(.yellow)
                                .padding(6)
                                .background(.black.opacity(0.6), in: Circle())
                                .offset(x: 10, y: -10)
                        }
                    }
                VStack(spacing: 4) {
                    Text(title)
                        .font(.system(size: 24, weight: .semibold))
                        .lineLimit(1)
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 18))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: 200)
            }
            .padding(.vertical, 26)
            .padding(.horizontal, 20)
            .frame(width: 250, height: subtitle == nil ? 240 : 264)
        }
        .buttonStyle(.card)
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
            .buttonBorderShape(.roundedRectangle(radius: 24))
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
                .font(.system(size: 38, weight: .semibold))
                .foregroundStyle(isFocused ? Color.black : (isOn ? onAccent : tint))
                .frame(height: 46)
            title
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(isFocused ? Color.black : (isOn ? onAccent : Color.white.opacity(0.85)))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(width: 124, height: 100)
        .opacity(isEnabled ? 1 : 0.35)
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
            .glassEffect(.regular.tint(.black.opacity(0.5)), in: .rect)
            .ignoresSafeArea()
    }
}

/// A button label for destructive actions. Only the icon is red: tvOS's destructive
/// role draws red text on a light-red fill, which is hard to read.
struct DestructiveLabel: View {
    let title: LocalizedStringKey
    let systemImage: String

    init(_ title: LocalizedStringKey, systemImage: String) {
        self.title = title
        self.systemImage = systemImage
    }

    var body: some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: systemImage).foregroundStyle(.red)
        }
    }
}

/// Full-screen panel on a solid background with a title row; Menu closes it.
struct PanelContainer<Content: View, Accessory: View>: View {
    let title: LocalizedStringKey
    let dismiss: () -> Void
    @ViewBuilder var accessory: () -> Accessory
    @ViewBuilder var content: () -> Content
    /// This panel's place in `PanelDismissals`.
    @State var dismissalID = UUID()

    var body: some View {
        ZStack {
            PanelBackground()
            VStack(alignment: .leading, spacing: 30) {
                HStack(alignment: .center) {
                    Text(title)
                        .font(.system(size: 56, weight: .bold))
                    Spacer()
                    accessory()
                }
                // The header spans the full width, so as a focus section it catches
                // Up from content anywhere below and hands focus to the buttons.
                .focusSection()
                content()
            }
            .padding(.horizontal, 90)
            .padding(.top, 60)
        }
        .onExitCommand(perform: dismiss)
        .onAppear { PanelDismissals.add(dismissalID, dismiss) }
        .onDisappear { PanelDismissals.remove(dismissalID) }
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
    init(title: LocalizedStringKey, dismiss: @escaping () -> Void, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.dismiss = dismiss
        self.accessory = { EmptyView() }
        self.content = content
    }
}

/// "Private" in white on a purple capsule, shown wherever a private tab is on screen (the HUD
/// draws the same pill in UIKit).
struct PrivatePill: View {
    var fontSize: CGFloat = 22

    var body: some View {
        Label("Private", systemImage: "eye.slash.fill")
            .font(.system(size: fontSize, weight: .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, fontSize * 0.65)
            .padding(.vertical, fontSize * 0.25)
            .background(Color.purple, in: Capsule())
            .accessibilityLabel("Private Tab")
    }
}

struct SectionHeader: View {
    let title: LocalizedStringKey
    var body: some View {
        Text(title)
            .textCase(.uppercase)
            .font(.system(size: 24, weight: .bold))
            .tracking(2)
            .foregroundStyle(.secondary)
            // VoiceOver's headings, and the phone remote's sections (`RemoteScreen`). The identifier
            // marks it as the browser's own, so the phone keeps it over a private tab too.
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("header")
    }
}
