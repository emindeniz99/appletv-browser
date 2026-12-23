//
//  PageMenuView.swift
//  Browser
//
//  The page menu (DESIGN.md, The page menu; design stage 5): one glass menu, 560 points wide, under
//  where the toolbar's address field starts, with what can be changed about the page and its site.
//  Twelve rows in a fixed order, Zoom first (`PageMenuRow`). An adjustment (Zoom, Reader, Dark,
//  Block Ads, Request Desktop Website) keeps the menu open with focus on it; the other rows close
//  it (`MenuBehavior`). It opens on Zoom, or on the button last adjusted on this page in the last
//  five minutes (`MenuFocusMemory`). Dark and Pointer Mode open their choices in place, as a system
//  submenu does; Back goes back to the rows. While Reader shows, Read Aloud joins under Reader, Theme
//  takes Dark's place, Zoom steps Reader's text size, and the rows that act on the page under the
//  reader are dimmed (`PageMenu.rows(inReader:)`).
//
//  It is not tvOS's own `Menu`: that cannot open on a chosen row, and its probe in the tvOS 27.2
//  simulator is written down in docs/engine.md (The page menu).
//

import BrowserCore
import SwiftUI

/// What the page menu shows, read again after every adjustment.
struct PageMenuState {
    /// The page's site, as the per-site choices store it.
    var site: String
    var isPrivate: Bool
    /// The level the page is drawn at, which an automatic fit may have set (`PageZoomLevel`).
    var zoom: PageZoomLevel
    var isReaderActive: Bool
    /// Show Reader (pressable where Readability found an article, else dimmed) or Hide Reader.
    var reader: ReaderOffer.Row = .unavailable
    /// Read Aloud's state for this tab, while Reader shows.
    var readAloud: ReadAloudPlayer.State = .off
    /// Reader's look as chosen; Automatic names what it gives in its choices.
    var readerTheme: ReaderTheme = .automatic
    var readerThemeShown: ReaderTheme = .light
    /// Reader's text size, in percent: the Zoom row's level while Reader shows.
    var readerTextSize = ReaderTextSize.standard
    /// Reader's typeface, chosen under the looks in Theme's choices.
    var readerFont = ReaderFont.system
    /// The page is darkened now.
    var isDark: Bool
    /// The site's own Dark Pages, nil for Default.
    var darkChoice: DarkPages?
    /// What Default gives: Settings', or a parent site's own.
    var darkFallback: DarkPages
    /// The site has hidden elements: the row offers to show them again.
    var hasHiddenItems: Bool
    /// The page is in a web view the picker can point into.
    var canHideItems: Bool
    var blockedCount: Int
    /// Blocking on this site, or nil where it does not apply (blocking off or unsupported).
    var siteBlocking: Bool?
    var requestsDesktop: Bool
    /// The Pointer Mode the site's pages get: its own, else what Default gives.
    var pointer: PointerMode
    /// The lens beside the pointer is on in this tab (C6), and whether it can be: not under
    /// VoiceOver, where nobody aims the pointer.
    var isMagnifying = false
    var canMagnify = true
    /// What the page offers right now, above Zoom (`PageOffer`): the site's Skip Intro and Next
    /// Episode, a stopped redirect, Open in YouTube, Open in Infuse.
    var offers: [PageOfferRow] = []
    /// The PDF reader covers the page: Find on Page, which searches the document, is the one row.
    var isDocument = false
}

/// One row the page offers, as the menu draws it.
struct PageOfferRow: Equatable {
    var offer: PageOffer
    var title: String
    var subtitle: String?
    var symbol: String
}

@Observable
final class PageMenuModel {
    var state: PageMenuState
    /// Where focus starts (`MenuFocusMemory`).
    let initialFocus: BrowserAction

    init(state: PageMenuState, initialFocus: BrowserAction) {
        self.state = state
        self.initialFocus = initialFocus
    }
}

/// What can hold focus in the page menu: a button, or a row that opens its choices.
enum PageMenuFocus: Hashable {
    case action(BrowserAction)
    case submenu(PageMenuSubmenu)
}

/// A row whose choices open beside the menu.
enum PageMenuSubmenu: Hashable {
    case dark
    case pointerMode
    /// Reader's looks, in Dark's place while Reader shows.
    case readerTheme
}

struct PageMenuView: View {
    let model: PageMenuModel
    let onAction: (BrowserAction) -> Void
    let onDismiss: () -> Void
    /// The toolbar's leading edge: it moves beside the open sidebar (stage 6b).
    var toolbarLeading = (SpacingToken.canvasWidth.value - SpacingToken.toolbarWidth.value) / 2

    @FocusState private var focus: PageMenuFocus?
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The checkmark's and the symbol's columns grow with the text, so a glyph at the accessibility
    /// sizes no longer runs into its neighbour (stage 7 audit, T3).
    @ScaledMetric(relativeTo: .callout) private var checkColumn = 28.0
    @ScaledMetric(relativeTo: .body) private var symbolColumn = 40.0
    /// Rows lie past the top or the bottom of the menu, scrolled away.
    @State private var hidden = HiddenRows(above: false, below: false)
    /// The row whose choices are open beside the menu, as a system submenu opens.
    @State private var openSubmenu: PageMenuSubmenu?
    /// Where each such row is on screen (the menu's offset included), for its choices to open
    /// beside it.
    @State private var submenuRowFrames: [PageMenuSubmenu: CGRect] = [:]
    /// The choices' height, to keep them above the safe area's bottom.
    @State private var choicesHeight: Double = 0
    /// This menu's place in `PanelDismissals`.
    @State private var dismissalID = UUID()

    private var state: PageMenuState { model.state }

    /// Under its button, at the leading end of the toolbar's address field (DESIGN.md, The toolbar): a
    /// menu hangs from its own button, as Share does (`ToolbarLayout.pageMenuLeading`).
    private var origin: CGPoint {
        CGPoint(
            x: ToolbarLayout.pageMenuLeading(toolbarLeading: toolbarLeading),
            y: SpacingToken.safeTop.value + SpacingToken.toolbarHeight.value + SpacingToken.sm.value)
    }

    /// 560 points, and at the accessibility sizes the two-column width (860), where the rows' names fit
    /// on one or two lines (stage 7 audit, T3). Beside the wide sidebar it still ends inside the safe area.
    private var width: Double { PageMenu.width(accessibilitySize: typeSize.isAccessibilitySize) }

    /// A row's name takes a second line at the accessibility sizes rather than shrinking out of reach.
    private var titleLines: Int { typeSize.isAccessibilitySize ? 2 : 1 }

    /// Room above and below a row's content: at the accessibility sizes the text filled the 66 points
    /// and the rows touched (T3).
    private var rowPadding: Double { typeSize.isAccessibilitySize ? SpacingToken.sm.value : 0 }

    private struct HiddenRows: Equatable {
        var above: Bool
        var below: Bool
    }

    /// The rows, in a scroll view that ends at the safe area (focus scrolls it). The twelve rows fit;
    /// with what a page offers above them, with Read Aloud, or grown at the accessibility sizes they
    /// ran past the screen's foot. At an edge with rows past it 24 points fade and a small chevron says
    /// there is more: with one row too many, what fades is the gap over Website Settings.
    private var menuRows: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) { rows }
        }
        .frame(
            maxHeight: SpacingToken.canvasHeight.value - SpacingToken.safeTop.value - origin.y
                - 2 * SpacingToken.md.value
        )
        .fixedSize(horizontal: false, vertical: true)
        .scrollIndicators(.hidden)
        // The focused row's shadow reaches past the rows; the mask leaves it the platter's own margin.
        .scrollClipDisabled()
        .onScrollGeometryChange(for: HiddenRows.self) { geometry in
            HiddenRows(
                above: geometry.visibleRect.minY > 1,
                below: geometry.visibleRect.maxY < geometry.contentSize.height - 1)
        } action: { _, now in
            hidden = now
        }
        .mask {
            // A mask reads only alpha: any opaque colour.
            let opaque = Theme.color(.primary)
            let fade = SpacingToken.lg.value
            let margin = SpacingToken.md.value
            VStack(spacing: 0) {
                LinearGradient(colors: [opaque.opacity(0), opaque], startPoint: .top, endPoint: .bottom)
                    .frame(height: hidden.above ? fade : 0)
                Rectangle()
                LinearGradient(colors: [opaque, opaque.opacity(0)], startPoint: .top, endPoint: .bottom)
                    .frame(height: hidden.below ? fade : 0)
            }
            .padding(.horizontal, -margin)
            .padding(.top, hidden.above ? 0 : -margin)
            .padding(.bottom, hidden.below ? 0 : -margin)
        }
        .overlay(alignment: .top) { moreRows("chevron.compact.up", isShown: hidden.above) }
        .overlay(alignment: .bottom) { moreRows("chevron.compact.down", isShown: hidden.below) }
    }

    /// Rows lie past this edge. In the platter's own margin, clear of the rows.
    private func moreRows(_ symbol: String, isShown: Bool) -> some View {
        Image(systemName: symbol)
            .font(.body.weight(.semibold))
            .foregroundStyle(Theme.color(.secondary))
            .frame(height: 2 * SpacingToken.md.value)
            .offset(y: (symbol.hasSuffix("up") ? -1 : 1) * SpacingToken.md.value / 2)
            .opacity(isShown ? 1 : 0)
            .accessibilityHidden(true)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            // The page stays in view; nothing dims it, as under a system menu.
            Color.clear
            menuRows
                // Behind its open choices the menu stays as it is but takes no focus, as a
                // system menu behind its submenu does.
                .disabled(openSubmenu != nil)
                .environment(\.pageMenuBehindSubmenu, openSubmenu != nil)
                .modifier(PageMenuPlatter(isPrivate: state.isPrivate, width: width))
                .offset(x: origin.x, y: origin.y)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(state.isPrivate ? Text("Page Menu, Private") : Text("Page Menu"))
            if let openSubmenu {
                let submenuLeading = PageMenu.submenuLeading(
                    menuLeading: origin.x, menuWidth: width, submenuWidth: SpacingToken.col4.value)
                VStack(alignment: .leading, spacing: 0) { choices(of: openSubmenu) }
                    .focusSection()
                    // The arrow toward the rows goes back to the row that opened the choices, as
                    // Back does and a system submenu does; the rows take no focus behind it, so the
                    // press did nothing (focus audit, 2026-11-16).
                    .onMoveCommand { direction in
                        if direction == (submenuLeading > origin.x ? .left : .right) { back() }
                    }
                    .modifier(PageMenuPlatter(isPrivate: state.isPrivate, width: SpacingToken.col4.value))
                    // Beside the menu, 8 points from its trailing edge (its leading one where the
                    // safe area ends first), level with the row that opened it, as a system submenu
                    // opens (it overlapped the menu by 24 points).
                    .offset(
                        x: submenuLeading,
                        y: min(
                            (submenuRowFrames[openSubmenu]?.minY ?? 0) - SpacingToken.md.value,
                            SpacingToken.canvasHeight.value - SpacingToken.safeTop.value - choicesHeight)
                    )
                    .onGeometryChange(for: Double.self) {
                        $0.size.height
                    } action: {
                        choicesHeight = $0
                    }
                    .transition(.opacity)
            }
        }
        .coordinateSpace(.named(Self.space))
        .ignoresSafeArea()
        .onExitCommand(perform: back)
        .onPlayPauseCommand(perform: onDismiss)
        .onAppear {
            focus = .action(PageMenu.startFocus(remembered: model.initialFocus, isAvailable: isAvailable))
            // The phone's Back goes back one level too, as the remote's does (`PhoneScreen.back`).
            PanelDismissals.add(dismissalID, back)
        }
        .onDisappear { PanelDismissals.remove(dismissalID) }
        // A list of choices opens on the chosen one, and Back returns to the row that opened it.
        .onChange(of: openSubmenu) { closed, opened in
            switch (closed, opened) {
            case (_, .pointerMode): focus = .action(.sitePointerMode(state.pointer))
            case (_, .dark): focus = .action(.siteDarkPages(state.darkChoice))
            case (_, .readerTheme): focus = .action(.readerTheme(state.readerTheme))
            case (let closed?, nil): focus = .submenu(closed)
            case (nil, nil): break
            }
        }
    }

    private static let space = "pageMenu"

    /// Back: from a row's choices to the rows, else closes the menu.
    private func back() {
        if openSubmenu != nil {
            withAnimation(.easeOut(duration: 0.15)) { openSubmenu = nil }
        } else {
            onDismiss()
        }
    }

    /// Whether a button that adjusts the page (`MenuBehavior.adjusts`) has anything to do as the page
    /// is now; the others say so where they are drawn.
    private func isAvailable(_ action: BrowserAction) -> Bool {
        switch action {
        case .zoomIn, .zoomOut:
            let direction = action == .zoomIn ? 1 : -1
            return state.isReaderActive
                ? ReaderTextSize.step(from: state.readerTextSize, direction: direction) != nil
                : ZoomSteps.step(from: state.zoom.zoom, direction: direction) != nil
        // Away from Default Page Zoom, or from Reader's 100%.
        case .zoomReset:
            return state.isReaderActive ? state.readerTextSize != ReaderTextSize.standard : state.zoom.canReset
        case .reader: return state.reader != .unavailable
        case .toggleSiteBlocking: return state.siteBlocking != nil
        default: return true
        }
    }

    /// The level is a button while it can be reset, and stays one while it has the focus: Select on it
    /// left nothing to reset, the button went, and the focus fell to the menu's first row, where a
    /// second Select opened the site's feed
    /// (docs/bugs/2026-12-23-zoom-reset-moves-focus-to-the-feed-row.md). A button that is only
    /// dimmed by its own press, as Larger at the largest zoom, keeps the focus by itself.
    private var levelIsButton: Bool { isAvailable(.zoomReset) || focus == .action(.zoomReset) }

    // MARK: Rows

    @ViewBuilder private var rows: some View {
        if state.isDocument {
            row(.find, "Find on Page", "text.magnifyingglass")
        } else {
            pageRows
        }
    }

    @ViewBuilder private var pageRows: some View {
        // What the page offers comes first, over the twelve rows, which keep their order under it.
        if !state.offers.isEmpty {
            ForEach(state.offers, id: \.offer) { row in
                offerRow(row)
            }
            divider
        }
        zoomRow
        divider
        row(
            .reader, state.reader == .hide ? "Hide Reader" : "Show Reader", "doc.plaintext",
            isOn: state.reader == .hide, isEnabled: isAvailable(.reader))
        if state.isReaderActive {
            readAloudRow
            submenuRow(
                .readerTheme, "Theme", "textformat", value: state.readerTheme.localizedName)
        } else {
            submenuRow(
                .dark,
                LocalizedStringKey(
                    String(
                        localized: "pageMenu.dark", defaultValue: "Dark",
                        comment:
                            "The page menu's row for darkening this site's pages (Dark Pages): Default, Off, On or Automatic beside it"
                    )),
                "moon", value: (state.darkChoice ?? state.darkFallback).localizedName,
                isOn: state.isDark)
        }
        // These act on the page under the reader, so Reader dims them in their places.
        if state.hasHiddenItems {
            row(.showHiddenItems, "Show Hidden Items", "eye", isEnabled: state.canHideItems && !state.isReaderActive)
        } else {
            row(
                .hideItems, "Hide Distracting Items", "eye.slash",
                isEnabled: state.canHideItems && !state.isReaderActive)
        }
        row(
            .clearOverlays, "Clear Overlays", "square.3.layers.3d.down.right.slash", isEnabled: !state.isReaderActive)
        divider
        row(.find, "Find on Page", "text.magnifyingglass", isEnabled: !state.isReaderActive)
        topAndBottomRow
        divider
        row(
            .toggleSiteBlocking, "Block Ads on This Site", "shield.lefthalf.filled", isOn: state.siteBlocking == true,
            subtitle: state.siteBlocking == nil ? nil : String(localized: "\(state.blockedCount) blocked"),
            isEnabled: isAvailable(.toggleSiteBlocking))
        row(.siteRequestDesktop, "Request Desktop Website", "desktopcomputer", isOn: state.requestsDesktop)
        submenuRow(.pointerMode, "Pointer Mode", "cursorarrow.rays", value: state.pointer.localizedName)
        row(.magnifier, "Magnifier", "plus.magnifyingglass", isOn: state.isMagnifying, isEnabled: state.canMagnify)
        divider
        row(.siteSettings, "Website Settings", "gearshape", disclosure: true)
    }

    /// A row the page offers: it does its one thing and closes the menu.
    private func offerRow(_ row: PageOfferRow) -> some View {
        let action = BrowserAction.offer(row.offer)
        return Button {
            onAction(action)
        } label: {
            rowLabel(LocalizedStringKey(row.title), row.symbol, subtitle: row.subtitle)
        }
        .buttonStyle(PageMenuRowStyle())
        .focused($focus, equals: .action(action))
        .accessibilityLabel(Text(verbatim: row.title))
        .accessibilityValue(row.subtitle.map { Text(verbatim: $0) } ?? Text(verbatim: ""))
        .accessibilityIdentifier("page.\(action.identifier)")
    }

    /// Read Aloud, then Pause Reading while it reads and Resume Reading while it is paused.
    private var readAloudRow: some View {
        switch state.readAloud {
        case .off: row(.readAloud, "Read Aloud", "speaker.wave.2")
        case .reading: row(.readAloud, "Pause Reading", "pause")
        case .paused: row(.readAloud, "Resume Reading", "play")
        }
    }

    /// Smaller, the level, larger. Select on the level goes back to Default Page Zoom; it says
    /// whether the level is the site's, Default or this page's fit. While Reader shows they step
    /// Reader's own text size, and Select on the level goes back to 100%.
    private var zoomRow: some View {
        HStack(spacing: SpacingToken.sm.value) {
            zoomButton(.zoomOut, "textformat.size.smaller", label: "Smaller")
            // At Default there is nothing to reset: the level is a label then, not a dimmed
            // button, since Default is what the owner sees most and must read clearly. Reset just
            // now, it is still the button, with the focus.
            if levelIsButton {
                Button {
                    if isAvailable(.zoomReset) { onAction(.zoomReset) }
                } label: {
                    zoomLevel
                }
                .buttonStyle(PageMenuRowStyle())
                .focused($focus, equals: .action(.zoomReset))
                .accessibilityLabel(state.isReaderActive ? "Text Size" : "Page Zoom")
                .accessibilityValue(Text(verbatim: percent + ", ") + Text(zoomKind))
                .accessibilityHint(state.isReaderActive ? "Goes back to 100%" : "Goes back to Default Page Zoom")
                .accessibilityIdentifier("page.zoomReset")
            } else {
                zoomLevel
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(state.isReaderActive ? "Text Size" : "Page Zoom")
                    .accessibilityValue(Text(verbatim: percent + ", ") + Text(zoomKind))
                    .accessibilityIdentifier("page.zoomReset")
            }
            zoomButton(.zoomIn, "textformat.size.larger", label: "Larger")
        }
        .focusSection()
    }

    /// The level in `primary` and what it is in `secondary`, focusable or not.
    private var zoomLevel: some View {
        VStack(spacing: 0) {
            Text(percent).font(.body).monospacedDigit()
            Text(zoomKind).font(.caption2).onFocusPlatter(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, minHeight: SpacingToken.rowHeight.value)
    }

    private var percent: String {
        String(localized: "\(state.isReaderActive ? state.readerTextSize : state.zoom.percent)%")
    }

    private var zoomKind: LocalizedStringKey {
        if state.isReaderActive { return "Reader" }
        return switch state.zoom.kind {
        case .site: "This Site"
        case .standard: "Default"
        case .fitted: "Fitted"
        }
    }

    private func zoomButton(_ action: BrowserAction, _ systemImage: String, label: LocalizedStringKey) -> some View {
        let isAvailable = isAvailable(action)
        return Button {
            onAction(action)
        } label: {
            Image(systemName: systemImage)
                .font(.title3)
                .frame(width: 120)
                .frame(minHeight: SpacingToken.rowHeight.value)
        }
        .buttonStyle(PageMenuRowStyle(isAvailable: isAvailable))
        .disabled(!isAvailable)
        .focused($focus, equals: .action(action))
        .accessibilityLabel(label)
        .accessibilityIdentifier("page.\(action.identifier)")
    }

    private var topAndBottomRow: some View {
        HStack(spacing: SpacingToken.sm.value) {
            halfRow(.scrollToTop, "Top", "arrow.up.to.line")
            halfRow(.scrollToBottom, "Bottom", "arrow.down.to.line")
        }
        .focusSection()
    }

    /// Half a row: its glyph in the menu's icon column, after the checkmark column, as every row's
    /// is (`rowLabel`); a centred label put Top's glyph 15 points off that column.
    private func halfRow(_ action: BrowserAction, _ title: LocalizedStringKey, _ systemImage: String) -> some View {
        Button {
            onAction(action)
        } label: {
            HStack(spacing: SpacingToken.md.value) {
                Color.clear.frame(width: checkColumn, height: 1).accessibilityHidden(true)
                Image(systemName: systemImage)
                    .font(.body)
                    .frame(width: symbolColumn)
                    .accessibilityHidden(true)
                Text(title).font(.body).lineLimit(titleLines).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, SpacingToken.md.value)
            .padding(.vertical, rowPadding)
            .frame(maxWidth: .infinity, minHeight: SpacingToken.rowHeight.value)
        }
        .buttonStyle(PageMenuRowStyle())
        .focused($focus, equals: .action(action))
        .accessibilityIdentifier("page.\(action.identifier)")
    }

    /// A row that opens its choices beside the menu: its value (what the site's pages get) at the
    /// trailing end, a chevron, and the checkmark when `isOn`.
    private func submenuRow(
        _ submenu: PageMenuSubmenu, _ title: LocalizedStringKey, _ systemImage: String, value: String,
        isOn: Bool? = nil
    ) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.15)) { openSubmenu = submenu }
        } label: {
            rowLabel(title, systemImage, isOn: isOn, value: value, disclosure: true)
        }
        .buttonStyle(PageMenuRowStyle(isOpen: openSubmenu == submenu))
        .onGeometryChange(for: CGRect.self) {
            $0.frame(in: .named(Self.space))
        } action: {
            submenuRowFrames[submenu] = $0
        }
        .focused($focus, equals: .submenu(submenu))
        .accessibilityValue(Text(verbatim: value))
        .accessibilityAddTraits(isOn == true ? .isSelected : [])
        .accessibilityIdentifier(Self.identifier(of: submenu))
    }

    private static func identifier(of submenu: PageMenuSubmenu) -> String {
        switch submenu {
        case .dark: "page.darkPages"
        case .pointerMode: "page.pointerMode"
        case .readerTheme: "page.readerTheme"
        }
    }

    /// The choices of `submenu`, the site's one checked. Choosing one closes the menu.
    @ViewBuilder private func choices(of submenu: PageMenuSubmenu) -> some View {
        switch submenu {
        case .pointerMode:
            ForEach(PointerMode.allCases, id: \.self) { mode in
                row(
                    .sitePointerMode(mode), LocalizedStringKey(mode.localizedName), mode.systemImage,
                    isOn: mode == state.pointer)
            }
            submenuNote(
                state.isPrivate
                    ? "For this site, in private tabs until they are closed."
                    : "For this site. Hold Select for one page."
            )
        case .dark:
            // Default (naming what it gives), Off, On and Automatic.
            ForEach(PageMenu.darkChoices, id: \.self) { choice in
                row(
                    .siteDarkPages(choice),
                    LocalizedStringKey(
                        choice?.localizedName ?? String(localized: "Default (\(state.darkFallback.localizedName))")),
                    Self.darkSymbol(choice), isOn: choice == state.darkChoice)
            }
            submenuNote(
                state.isPrivate ? Self.darkNotePrivate : "For this site. Automatic follows the Apple TV's Appearance.")
        case .readerTheme:
            // Automatic names what it gives: Dark with Dark Pages or the Apple TV in Dark, else Light.
            ForEach(ReaderTheme.allCases, id: \.self) { theme in
                // A look is shown by its own colour, as Safari's Reader shows its themes; Automatic
                // keeps the half-filled circle tvOS draws for Appearance's Automatic.
                row(
                    .readerTheme(theme),
                    LocalizedStringKey(
                        theme == .automatic
                            ? String(localized: "Automatic (\(state.readerThemeShown.localizedName))")
                            : theme.localizedName),
                    "circle.lefthalf.filled", isOn: theme == state.readerTheme,
                    swatch: theme == .automatic ? nil : theme.palette.background.color)
            }
            divider
            // A typeface is shown in its own letters, as a look is by its colour.
            ForEach(ReaderFont.allCases, id: \.self) { font in
                row(
                    .readerFont(font), LocalizedStringKey(font.localizedName), "textformat",
                    isOn: font == state.readerFont, face: font)
            }
            submenuNote(
                state.isPrivate
                    ? "For Reader in private tabs, until they are closed."
                    : "For Reader on every site. Automatic is Dark with Dark Pages or when the Apple TV is in Dark.")
        }
    }

    private func submenuNote(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.caption2)
            .foregroundStyle(Theme.color(.secondary))
            .padding(.horizontal, SpacingToken.md.value)
            .padding(.top, SpacingToken.sm.value)
            .fixedSize(horizontal: false, vertical: true)
    }

    private static let darkNotePrivate: LocalizedStringKey =
        "For this site, in private tabs until they are closed. Automatic follows the Apple TV's Appearance."

    /// Default's symbol is the dashed circle of "nothing of its own"; Automatic's the half-filled
    /// circle tvOS draws for Appearance's Automatic.
    private static func darkSymbol(_ choice: DarkPages?) -> String {
        switch choice {
        case nil: "circle.dashed"
        case .off: "sun.max"
        case .on: "moon.fill"
        case .automatic: "circle.lefthalf.filled"
        }
    }

    private func row(
        _ action: BrowserAction, _ title: LocalizedStringKey, _ systemImage: String, isOn: Bool? = nil,
        subtitle: String? = nil, isEnabled: Bool = true, disclosure: Bool = false, swatch: Color? = nil,
        face: ReaderFont? = nil
    ) -> some View {
        Button {
            onAction(action)
        } label: {
            rowLabel(
                title, systemImage, isOn: isOn, subtitle: subtitle, disclosure: disclosure, swatch: swatch, face: face)
        }
        .buttonStyle(PageMenuRowStyle(isAvailable: isEnabled))
        .disabled(!isEnabled)
        .focused($focus, equals: .action(action))
        .accessibilityValue(
            subtitle.map { Text(verbatim: $0) } ?? isOn.map { $0 ? Text("On") : Text("Off") } ?? Text(verbatim: "")
        )
        .accessibilityAddTraits(isOn == true ? .isSelected : [])
        .accessibilityIdentifier("page.\(action.identifier)")
    }

    private func rowLabel(
        _ title: LocalizedStringKey, _ systemImage: String, isOn: Bool? = nil, value: String? = nil,
        subtitle: String? = nil, disclosure: Bool = false, swatch: Color? = nil, face: ReaderFont? = nil
    ) -> some View {
        // As tvOS 27's own menus draw a row: a checkmark column, the symbol, the name, and a
        // chevron for a row that opens more (probe, docs/engine.md, The page menu).
        HStack(spacing: SpacingToken.md.value) {
            Image(systemName: "checkmark")
                .font(.callout.weight(.semibold))
                .opacity(isOn == true ? 1 : 0)
                .frame(width: checkColumn)
                .accessibilityHidden(true)
            if let swatch {
                ColorDot(color: swatch).frame(width: symbolColumn)
            } else if let face {
                Text(verbatim: "Aa")
                    .font(.system(.body, design: face == .serif ? .serif : .default, weight: .semibold))
                    .frame(width: symbolColumn)
                    .accessibilityHidden(true)
            } else {
                Image(systemName: systemImage)
                    .font(.body)
                    .frame(width: symbolColumn)
                    .accessibilityHidden(true)
            }
            // A value shares the name's line when both fit. When they do not ("Zeigermodus" with
            // "Intelligenter Fokus", "ポインタモード" with "スマートフォーカス"), it goes under the name, where
            // a system menu shows a submenu's current choice and where Settings puts a long row's
            // value (DESIGN.md, Long labels), rather than cut short. At the accessibility sizes it is
            // always under.
            if let value, !typeSize.isAccessibilitySize {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: SpacingToken.md.value) {
                        names(title, subtitle: subtitle)
                        Spacer(minLength: SpacingToken.sm.value)
                        valueText(value)
                    }
                    HStack(spacing: 0) {
                        names(title, subtitle: subtitle, value: value)
                        Spacer(minLength: 0)
                    }
                }
            } else {
                names(title, subtitle: subtitle, value: value)
                Spacer(minLength: SpacingToken.sm.value)
            }
            if disclosure {
                Image(systemName: "chevron.forward").font(.callout).accessibilityHidden(true)
            }
        }
        .padding(.horizontal, SpacingToken.md.value)
        .padding(.vertical, rowPadding)
        .frame(minHeight: SpacingToken.rowHeight.value)
    }

    /// The row's name, with a count (a system menu's subtitle: beside the name, a long Turkish name was
    /// cut short) or the value under it.
    private func names(_ title: LocalizedStringKey, subtitle: String?, value: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.body).lineLimit(titleLines).minimumScaleFactor(0.8)
            if let subtitle {
                Text(verbatim: subtitle).font(.caption2).opacity(0.6).lineLimit(1)
            }
            if let value { valueText(value) }
        }
    }

    private func valueText(_ value: String) -> some View {
        Text(verbatim: value).font(.caption).opacity(0.6).lineLimit(1)
    }

    private var divider: some View {
        Rectangle()
            .fill(Theme.color(.hairline))
            .frame(height: 1)
            .padding(.horizontal, SpacingToken.lg.value)
            .padding(.vertical, SpacingToken.sm.value / 2)
            .accessibilityHidden(true)
    }
}

/// A row of the page menu, drawn as tvOS 27's menus draw theirs (probe, docs/engine.md): nothing
/// behind it until it has focus, then the light platter with dark content (`FocusPlatter`, with an
/// edge in Light, where the bare white platter on the white glass measured 1.02:1), and the system's press;
/// the row whose choices are open beside the menu keeps a grey capsule. Rows sit on the menu's
/// glass and draw none of their own (DESIGN.md: no glass on glass).
struct PageMenuRowStyle: ButtonStyle {
    /// The row's choices are open beside the menu.
    var isOpen = false
    /// False for a row that does not apply here (Find while Reader shows). Behind an open submenu
    /// every row is disabled, so the row says itself whether it is dimmed: there the rows Reader
    /// dims were drawn as available (design review, 2026-11-16).
    var isAvailable = true

    func makeBody(configuration: Configuration) -> some View {
        RowBody(configuration: configuration, isOpen: isOpen, isAvailable: isAvailable)
    }

    private struct RowBody: View {
        let configuration: ButtonStyleConfiguration
        let isOpen: Bool
        let isAvailable: Bool
        @Environment(\.isFocused) private var isFocused
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.pageMenuBehindSubmenu) private var isBehindSubmenu

        var body: some View {
            configuration.label
                .foregroundStyle(isFocused ? Theme.color(.labelOnFocus) : Theme.color(.primary))
                // Behind an open submenu the rows take no focus but keep their look, dimmed or not. The
                // content alone: a button its own press dimmed keeps the focus, and its platter must
                // still say where the focus is.
                .opacity(isAvailable && (isEnabled || isBehindSubmenu) ? 1 : FocusToken.disabledOpacity.value)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background {
                    FocusPlatter(shape: Capsule()).opacity(isFocused ? 1 : 0)
                    Capsule().fill(Theme.color(.hairlineContrast)).opacity(isOpen && !isFocused ? 0.4 : 0)
                }
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .animation(.easeOut(duration: 0.12), value: isFocused)
                .contentShape(Capsule())
        }
    }
}

/// The menu's platter: the chrome's glass, tinted as the toolbar is (grey in a private tab), with its
/// edge (`chromeSurface`; stage 7 audit, L3).
struct PageMenuPlatter: ViewModifier {
    let isPrivate: Bool
    let width: Double

    func body(content: Content) -> some View {
        content
            .padding(SpacingToken.md.value)
            .frame(width: width, alignment: .leading)
            .chromeSurface(RadiusToken.xl.shape, isPrivate: isPrivate)
    }
}

extension EnvironmentValues {
    /// The page menu's rows are behind an open submenu.
    @Entry var pageMenuBehindSubmenu = false
}
