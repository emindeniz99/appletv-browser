//
//  ToolbarView.swift
//  Browser
//
//  The toolbar (DESIGN.md, The toolbar; design stage 6a): one floating glass capsule over the page,
//  1244 × 90 points, centred, its top on the safe area. Leading to trailing: Sidebar, Back,
//  Forward; the address field with the page menu, the address, the page's offer and Reload; Share,
//  New Tab and All Tabs (`ToolbarControl`). Icons only; the focused control's name shows under the
//  toolbar. A control that does not apply is dimmed and focus passes over it.
//
//  It lives in a hosting controller over the page, not presented (`BrowserViewController`), so a
//  page's media plays on under it. When it shows, and where focus goes, is `ToolbarMachine`.
//

import BrowserCore
import SwiftUI

/// What the toolbar shows, set by the browser.
@Observable
final class ToolbarModel {
    var context = ToolbarContext(isStartPage: true, canGoBack: false, canGoForward: false, hasSite: false)
    /// The page's host; nil on the start page.
    var host: String?
    var isSecure = false
    var isPrivate = false
    var isLoading = false
    var progress = 0.0
    /// Where focus should go; `focusRequest` changes each time it is asked for. Anything but the
    /// address (the Sidebar button, after Back from a sidebar it opened) holds for that one request:
    /// the toolbar's default stays the address.
    var focusTarget: ToolbarControl = .address
    var focusRequest = 0
    /// The control with focus, nil outside the toolbar.
    @ObservationIgnored var focused: ToolbarControl?
    /// The sidebar is open beside the toolbar, at this width: the toolbar moves into the width that
    /// is left (DESIGN.md, The toolbar). Nil: centred.
    var besideSidebar: SidebarWidth?
    /// The control whose screen is open (the sidebar, the page menu, Share): it shows the selected
    /// look, the accent on its wash, while focus is elsewhere (DESIGN.md, Focus, selected and the
    /// other states).
    var openControl: ToolbarControl?
    /// Where the toolbar's host view starts on the screen. Beside the sidebar it starts past the
    /// panel: a host view over the panel, clear as it is, kept the focus engine from the sidebar's
    /// switch under it (simulator, 2026-11-15).
    var hostLeading = 0.0

    /// The capsule's leading edge, its width and its address field's.
    var frame: (leading: Double, width: Double, addressWidth: Double) {
        besideSidebar?.toolbarBeside
            ?? (ToolbarGeometry.leading, ToolbarGeometry.width, SpacingToken.addressWidth.value)
    }
}

/// The geometry, from the tokens (DESIGN.md, The toolbar, Shapes).
enum ToolbarGeometry {
    static let width = ToolbarLayout.width
    static let height = SpacingToken.toolbarHeight.value
    static let padding = SpacingToken.md.value
    static let control = SpacingToken.control.value
    /// The buttons inside the address field: 54 points, a capsule 6 inside the field's.
    static let inner = SpacingToken.controlInset.value
    static let leading = (SpacingToken.canvasWidth.value - width) / 2
    static let top = SpacingToken.safeTop.value
    /// The page's offer keeps its width when the page offers nothing.
    static let offerWidth = inner
    /// The height the host's view needs: the toolbar, the focused control's name under it, and the
    /// room the focused control grows into.
    static let hostHeight = top + height + 120
}

struct ToolbarView: View {
    let model: ToolbarModel
    let onPress: (ToolbarControl) -> Void
    /// What a held Select's menu chose (Tab History, New Private Tab, Reopen Closed Tab, Close Tab).
    let onAction: (BrowserAction) -> Void
    /// Close Other Tabs, from All Tabs' held menu.
    let onCloseOtherTabs: () -> Void

    @FocusState private var focus: ToolbarControl?
    @Environment(\.colorScheme) private var scheme
    @State private var frames: [ToolbarControl: CGRect] = [:]
    /// A held Select on Back or Forward opened Tab History; the press's own end is ignored. It is
    /// cleared when focus comes back to the toolbar: Tab History usually takes focus before the
    /// press ends, so the end never reaches the button, and the flag then swallowed the next press
    /// of Back or Forward (docs/bugs/2026-11-15-toolbar-press-lost-after-held-back.md).
    @State private var heldForHistory = false

    private static let space = "toolbar"

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            capsule
                .offset(x: model.frame.leading - model.hostLeading, y: ToolbarGeometry.top)
            name
        }
        .coordinateSpace(.named(Self.space))
        .ignoresSafeArea()
        .defaultFocus($focus, model.focusTarget)
        .onChange(of: model.focusRequest) {
            // Asked once focus has entered the host: a request made as it lands elsewhere is dropped.
            Task { @MainActor in
                focus = model.focusTarget
                model.focusTarget = .address
            }
        }
        .onChange(of: focus) { old, new in
            if old == nil, new != nil { heldForHistory = false }
            model.focused = new
        }
        .onChange(of: model.context) {
            // A control that has just been dimmed keeps no focus: Back on the first page, Forward
            // on the last, the page's controls on the start page. It goes to the nearest control
            // that applies. Only the start page was checked before, and Back kept focus dimmed.
            if let focus { self.focus = ToolbarLayout.focus(after: focus, in: model.context) }
        }
    }

    // MARK: The capsule

    /// One capsule, or three glass groups (TEMPORARY: Settings > Advanced > Design Options, the
    /// owner's pick on the TV). The controls keep their places either way (`ToolbarLayout.groups`).
    private var capsule: some View {
        let groups = ToolbarLayout.groups(width: model.frame.width, addressWidth: model.frame.addressWidth)
        let threeGroups = Theme.designOptions.toolbar == .threeGroups
        return HStack(spacing: SpacingToken.groupGap.value) {
            HStack(spacing: ToolbarGeometry.padding) {
                button(.sidebar, "sidebar.leading")
                navigationButton(.back, "chevron.backward")
                navigationButton(.forward, "chevron.forward")
            }
            field
            HStack(spacing: ToolbarGeometry.padding) {
                button(.share, "square.and.arrow.up")
                newTabButton
                allTabsButton
            }
        }
        .padding(.horizontal, ToolbarGeometry.padding)
        // Text and glyphs stop growing at the largest size that is not an accessibility size, as
        // the system's bars do: at XXXL the page menu's "AA" ran under the address's platter.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .frame(width: model.frame.width, height: ToolbarGeometry.height)
        .background(alignment: .leading) {
            if threeGroups {
                ZStack(alignment: .topLeading) {
                    ForEach(groups.indices, id: \.self) { index in
                        Color.clear
                            .frame(width: groups[index].width, height: ToolbarGeometry.height)
                            .chromeSurface(Capsule(), isPrivate: model.isPrivate, overPage: overPage)
                            .offset(x: groups[index].start)
                    }
                }
            } else {
                Color.clear.chromeSurface(Capsule(), isPrivate: model.isPrivate, overPage: overPage)
            }
        }
        .focusSection()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(model.isPrivate ? Text("Toolbar, Private") : Text("Toolbar"))
    }

    /// Over a page the chrome's tint; over the start page `surface-raised-2`, as over every screen of
    /// the app's own (DESIGN.md, Elevation & Depth): the dark tint on the dark backdrop left the
    /// toolbar no visible body. Either way with the chrome's edge (`chromeSurface`).
    private var overPage: Bool { !model.context.isStartPage }

    /// The address field: a darker well, not a second sheet of glass (DESIGN.md: no glass on glass).
    private var field: some View {
        HStack(spacing: 0) {
            button(.pageMenu, Self.pageMenuSymbol, size: ToolbarGeometry.inner)
            addressButton
            offerButton
            button(.reload, model.isLoading ? "xmark" : "arrow.clockwise", size: ToolbarGeometry.inner)
        }
        .padding(.horizontal, (ToolbarGeometry.control - ToolbarGeometry.inner) / 2)
        .frame(width: model.frame.addressWidth, height: ToolbarGeometry.control)
        .background(Capsule().fill(Theme.color(.fieldWell)))
        .overlay(alignment: .bottom) { loadingLine }
    }

    /// The thin accent line along the field's foot while the page loads (owner, 2026-11-14 and
    /// 2026-11-15: the accent, as in Safari), on a `progress-track` the field's width, so the accent
    /// holds 3:1 however the glass renders behind it.
    @ViewBuilder private var loadingLine: some View {
        if model.isLoading {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.color(.progressTrack))
                    Capsule()
                        .fill(Theme.accent)
                        .frame(width: max(proxy.size.width * model.progress, SpacingToken.lg.value))
                }
            }
            .frame(height: SpacingToken.readingPillProgress.value)
            .padding(.horizontal, SpacingToken.lg.value)
            .accessibilityHidden(true)
        }
    }

    /// The lock or the warning, "Private", and the host; on the start page what Select does.
    private var addressButton: some View {
        Button {
            onPress(.address)
        } label: {
            Group {
                // In a private tab the word goes before the host's whole name does: beside the open
                // sidebar Japanese's "プライベート" and Korean's "개인정보 보호" were cut, and the host
                // shrank to "en.wi…ia.org" in four languages. The hand still says private, and
                // VoiceOver still reads the word (`addressLabel`).
                if model.isPrivate {
                    ViewThatFits(in: .horizontal) {
                        addressLine(namesPrivate: true)
                        addressLine(namesPrivate: false)
                    }
                } else {
                    addressLine(namesPrivate: false)
                }
            }
            .font(.body)
            .padding(.horizontal, SpacingToken.lg.value)
            .frame(maxWidth: .infinity, minHeight: ToolbarGeometry.inner)
        }
        // The address fills the field: grown, it would cover the page menu beside it.
        .buttonStyle(ToolbarButtonStyle(grows: false))
        .focused($focus, equals: .address)
        .modifier(Reports(control: .address, frames: $frames))
        .accessibilityLabel(addressLabel)
        .accessibilityIdentifier(ToolbarControl.address.identifier)
    }

    private func addressLine(namesPrivate: Bool) -> some View {
        HStack(spacing: SpacingToken.sm.value) {
            if model.isPrivate {
                Image(systemName: "hand.raised.fill").accessibilityHidden(true)
                if namesPrivate {
                    Text("Private").foregroundStyle(Theme.color(.secondary))
                }
            }
            if let host = model.host {
                Image(systemName: model.isSecure ? "lock.fill" : "exclamationmark.triangle.fill")
                    .font(.caption)
                    .accessibilityHidden(true)
                Text(verbatim: host).lineLimit(1).truncationMode(.middle)
            } else {
                Image(systemName: "magnifyingglass").accessibilityHidden(true)
                Text("Search or enter website").lineLimit(1)
            }
        }
    }

    private var addressLabel: Text {
        guard let host = model.host else { return Text("Search or enter website") }
        let security = model.isSecure ? String(localized: "Secure") : String(localized: "Not Secure")
        let prefix = model.isPrivate ? String(localized: "Private") + ", " : ""
        return Text(verbatim: prefix + host + ", " + security)
    }

    /// Play Video, Send Enter or Undo Skip, in a slot that keeps its width when the page offers nothing.
    @ViewBuilder private var offerButton: some View {
        switch model.context.offer {
        case .playVideo?: button(.pageOffer, "play.fill", size: ToolbarGeometry.inner)
        case .sendEnter?: button(.pageOffer, "return", size: ToolbarGeometry.inner)
        case .undoSkip?: button(.pageOffer, "arrow.uturn.backward", size: ToolbarGeometry.inner)
        case nil: Color.clear.frame(width: ToolbarGeometry.offerWidth, height: ToolbarGeometry.inner)
        }
    }

    // MARK: Buttons

    /// The page menu's glyph, as Safari 27 draws its Page Menu button on visionOS, iPadOS and iOS:
    /// three lines, the last one shorter (`text.menu`, tvOS 27). tvOS 26 has no such symbol, so it
    /// gets `text.alignleft`, the nearest it has (DESIGN.md, The toolbar).
    static var pageMenuSymbol: String {
        if #available(tvOS 27, *) { "text.menu" } else { "text.alignleft" }
    }

    private func button(
        _ control: ToolbarControl, _ systemImage: String, size: Double = ToolbarGeometry.control
    ) -> some View {
        Button {
            onPress(control)
        } label: {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .frame(width: size, height: size)
        }
        .buttonStyle(ToolbarButtonStyle(isOpen: isOpen(control)))
        .disabled(!ToolbarLayout.isEnabled(control, in: model.context))
        .focused($focus, equals: control)
        .modifier(Reports(control: control, frames: $frames))
        .accessibilityLabel(Self.name(of: control, model: model))
        .accessibilityAddTraits(isOpen(control) ? .isSelected : [])
        .accessibilityIdentifier(control.identifier)
    }

    private func isOpen(_ control: ToolbarControl) -> Bool {
        ToolbarLayout.isOpen(control, openControl: model.openControl, sidebarOpen: model.besideSidebar != nil)
    }

    /// Back and Forward: held, Tab History, as a held Back does in a desktop browser (the remote's
    /// own Back cannot be held: tvOS keeps it).
    private func navigationButton(_ control: ToolbarControl, _ systemImage: String) -> some View {
        Button {
            if heldForHistory {
                heldForHistory = false
                return
            }
            onPress(control)
        } label: {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .frame(width: ToolbarGeometry.control, height: ToolbarGeometry.control)
        }
        .buttonStyle(ToolbarButtonStyle())
        .disabled(!ToolbarLayout.isEnabled(control, in: model.context))
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.6).onEnded { _ in
                heldForHistory = true
                onAction(.tabHistory)
            }
        )
        .focused($focus, equals: control)
        .modifier(Reports(control: control, frames: $frames))
        .accessibilityLabel(Self.name(of: control, model: model))
        .accessibilityIdentifier(control.identifier)
        .accessibilityAction(named: Text("Tab History")) { onAction(.tabHistory) }
    }

    /// New Tab; held, New Private Tab and Reopen Closed Tab (DESIGN.md, The toolbar).
    private var newTabButton: some View {
        button(.newTab, "plus")
            .contextMenu {
                Button {
                    onAction(.newPrivateTab)
                } label: {
                    Label("New Private Tab", systemImage: "hand.raised")
                }
                Button {
                    onAction(.reopenTab)
                } label: {
                    Label("Reopen Closed Tab", systemImage: "arrow.uturn.backward")
                }
            }
            // The same as accessibility actions, which VoiceOver lists and the phone presses: a
            // phone cannot hold Select. SwiftUI lists the last one first.
            .accessibilityAction(named: Text("Reopen Closed Tab")) { onAction(.reopenTab) }
            .accessibilityAction(named: Text("New Private Tab")) { onAction(.newPrivateTab) }
    }

    /// All Tabs; held, New Private Tab, Close This Tab and Close Other Tabs. The menu opens on its
    /// first row, so the closing rows come after it: it opened on Close This Tab, in red, where
    /// a second Select closed the tab (first-time walkthrough, 2026-12-16).
    private var allTabsButton: some View {
        button(.allTabs, "square.on.square")
            .contextMenu {
                Button {
                    onAction(.newPrivateTab)
                } label: {
                    Label("New Private Tab", systemImage: "hand.raised")
                }
                Button(role: .destructive) {
                    onAction(.closeTab)
                } label: {
                    Label("Close This Tab", systemImage: "xmark")
                }
                Button(action: onCloseOtherTabs) {
                    Label("Close Other Tabs", systemImage: "xmark.square")
                }
            }
            .accessibilityAction(named: Text("Close Other Tabs"), onCloseOtherTabs)
            .accessibilityAction(named: Text("Close This Tab")) { onAction(.closeTab) }
            .accessibilityAction(named: Text("New Private Tab")) { onAction(.newPrivateTab) }
    }

    // MARK: The name

    /// The focused control's name, under it, in Caption 1 (DESIGN.md, The toolbar).
    @ViewBuilder private var name: some View {
        if let focus, let frame = frames[focus] {
            // On the toolbar's glass, as a label of the chrome: over a white page, bare white text
            // did not read.
            Text(Self.name(of: focus, model: model))
                .font(.caption)
                // The app's appearance, resolved here: the small glass adapts to the page under it,
                // and the dynamic `primary` flipped with it to white on light grey, 2.61:1 in Light
                // over a dark page (design check of stage 7 part B).
                .foregroundStyle(Theme.color(.primary, in: scheme == .light ? .light : .dark))
                .fixedSize()
                .padding(.horizontal, SpacingToken.md.value)
                .padding(.vertical, SpacingToken.xs.value)
                .chromeSurface(Capsule(), isPrivate: model.isPrivate, overPage: overPage, followsGlassOption: false)
                .position(x: frame.midX, y: ToolbarGeometry.top + ToolbarGeometry.height + SpacingToken.lg.value + 6)
                .accessibilityHidden(true)
                .transition(.opacity)
        }
    }

    static func name(of control: ToolbarControl, model: ToolbarModel) -> LocalizedStringKey {
        switch control {
        case .sidebar: "Sidebar"
        case .back: "Back"
        case .forward: "Forward"
        case .pageMenu: "Page Menu"
        case .address: model.host == nil ? "Search or enter website" : "Address"
        case .pageOffer:
            switch model.context.offer {
            case .sendEnter?: "Send Enter"
            case .undoSkip?: "Undo Skip"
            case .playVideo?, nil: "Play Video"
            }
        case .reload: model.isLoading ? "Stop" : "Reload"
        case .share: "Share"
        case .newTab: "New Tab"
        case .allTabs: "All Tabs"
        }
    }
}

/// Reports a control's frame in the toolbar's space, for its name to sit under it.
private struct Reports: ViewModifier {
    let control: ToolbarControl
    @Binding var frames: [ToolbarControl: CGRect]

    func body(content: Content) -> some View {
        content.onGeometryChange(for: CGRect.self) {
            $0.frame(in: .named("toolbar"))
        } action: {
            frames[control] = $0
        }
    }
}

/// A toolbar control: no fill of its own on the glass (DESIGN.md: plain buttons, no glass on glass),
/// and the light platter with dark content while it has focus, as tvOS draws a focused control on
/// glass (`FocusPlatter`, with its edge in Light). A dimmed control keeps its place at 35%.
struct ToolbarButtonStyle: ButtonStyle {
    /// A round control grows a little with focus, as a focused square does (`FocusToken`).
    var grows = true
    /// Its screen is open: the accent on its 18% wash while focus is elsewhere.
    var isOpen = false

    func makeBody(configuration: Configuration) -> some View {
        Platter(configuration: configuration, grows: grows, isOpen: isOpen)
    }

    private struct Platter: View {
        let configuration: ButtonStyleConfiguration
        let grows: Bool
        let isOpen: Bool
        @Environment(\.isFocused) private var isFocused
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            configuration.label
                .foregroundStyle(
                    isFocused ? Theme.color(.labelOnFocus) : isOpen ? Theme.accent : Theme.color(.primary)
                )
                .background {
                    FocusPlatter(shape: Capsule()).opacity(isFocused ? 1 : 0)
                    SelectedWash(shape: Capsule()).opacity(isOpen && !isFocused ? 1 : 0)
                }
                // No growth under Reduce Motion: the platter cross-fades (DESIGN.md, Accessibility).
                .scaleEffect(
                    configuration.isPressed
                        ? 0.97
                        : MotionPolicy(reduceMotion: reduceMotion).focusScale(
                            grows ? FocusToken.scaleSquare.value : 1, isFocused: isFocused)
                )
                .opacity(isEnabled ? 1 : FocusToken.disabledOpacity.value)
                .animation(.easeOut(duration: 0.12), value: isFocused)
                .contentShape(Capsule())
        }
    }
}
