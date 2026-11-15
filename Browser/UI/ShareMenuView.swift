//
//  ShareMenuView.swift
//  Browser
//
//  The toolbar's Share menu (DESIGN.md, The toolbar: Share), in one glass menu that hangs from the
//  Share button, its trailing edge under the button's (`ToolbarLayout.shareTrailing`), as the page
//  menu hangs from its own. Its rows come in groups (`ShareMenu`): this page (Add Bookmark, Add to
//  Favorites, Save for Later), send (Send to Phone, QR Code) and Open In (Open in YouTube, Open in Infuse), with a
//  divider between groups as the page menu has. It is drawn as the page menu is, for the page menu's
//  reasons (docs/engine.md, The page menu): the phone's screen list cannot open or read a system
//  `Menu`. A saved page gets Remove Bookmark, Remove from Favorites and Remove from Save for Later
//  in place of the add rows. A
//  row that cannot be pressed is dimmed with the reason under it; the Open In rows show only when
//  they can work. Every row closes the menu.
//

import BrowserCore
import SwiftUI

/// What Share shows, read again when the Infuse check answers after the menu opened.
@Observable
final class ShareMenuModel {
    var isPrivate: Bool
    var context: ShareMenu.Context

    init(isPrivate: Bool, context: ShareMenu.Context) {
        self.isPrivate = isPrivate
        self.context = context
    }
}

struct ShareMenuView: View {
    let model: ShareMenuModel
    /// Where the menu hangs: its trailing edge under the Share button's.
    let trailing: Double
    let onAction: (ShareRow) -> Void
    let onDismiss: () -> Void

    @FocusState private var focus: ShareRow?
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The symbol's column grows with the text, as the page menu's does: at XXXL the glyph touched
    /// its label (design check of stage 7 part B).
    @ScaledMetric(relativeTo: .body) private var symbolColumn = SpacingToken.faviconRow.value
    @State private var dismissalID = UUID()

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            menuRows
                .modifier(PageMenuPlatter(isPrivate: model.isPrivate, width: width))
                .offset(x: trailing - width, y: Self.top)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(Text("Share"))
        }
        .ignoresSafeArea()
        .onExitCommand(perform: onDismiss)
        .onPlayPauseCommand(perform: onDismiss)
        .onAppear {
            PanelDismissals.add(dismissalID, onDismiss)
            focus = ShareMenu.initialFocus(model.context)
        }
        .onDisappear { PanelDismissals.remove(dismissalID) }
    }

    /// The rows; at the accessibility sizes in a scroll view that ends at the safe area, as the page
    /// menu's, since a grown row with its note takes two or three lines.
    @ViewBuilder private var menuRows: some View {
        if typeSize.isAccessibilitySize {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) { rows }
            }
            .frame(
                maxHeight: SpacingToken.canvasHeight.value - SpacingToken.safeTop.value - Self.top
                    - 2 * SpacingToken.md.value
            )
            .fixedSize(horizontal: false, vertical: true)
        } else {
            VStack(alignment: .leading, spacing: 0) { rows }
        }
    }

    @ViewBuilder private var rows: some View {
        let groups = ShareMenu.groups(model.context)
        ForEach(groups.indices, id: \.self) { index in
            if index > 0 { divider }
            ForEach(groups[index], id: \.row) { item in
                row(item)
            }
        }
    }

    /// The page menu's width, wider at the accessibility text sizes (`PageMenu.width`).
    private var width: Double { PageMenu.width(accessibilitySize: typeSize.isAccessibilitySize) }

    /// A little under the toolbar, as the page menu hangs from the address field.
    private static var top: Double {
        SpacingToken.safeTop.value + SpacingToken.toolbarHeight.value + SpacingToken.sm.value
    }

    private func row(_ item: ShareMenu.Item) -> some View {
        let note = item.note.map(Self.text)
        return Button {
            onAction(item.row)
        } label: {
            HStack(spacing: SpacingToken.md.value + SpacingToken.xs.value) {
                Image(systemName: Self.symbol(item.row))
                    .font(.body)
                    .frame(width: symbolColumn)
                    .accessibilityHidden(true)
                // The note goes under the name, as a system menu's subtitle and the page menu's.
                VStack(alignment: .leading, spacing: 0) {
                    Text(Self.title(item.row)).font(.body).lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                        .minimumScaleFactor(0.8)
                    if let note {
                        Text(verbatim: note).font(.caption2).opacity(0.6)
                            .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                    }
                }
                Spacer(minLength: SpacingToken.sm.value)
            }
            .padding(.horizontal, SpacingToken.md.value)
            // Room between the grown rows at the accessibility sizes, as in the page menu.
            .padding(.vertical, typeSize.isAccessibilitySize ? SpacingToken.sm.value : 0)
            .frame(minHeight: SpacingToken.rowHeight.value)
        }
        .buttonStyle(PageMenuRowStyle())
        .disabled(!item.isEnabled)
        .focused($focus, equals: item.row)
        // The name alone, with the note as the value, as the page menu's rows: the phone's screen
        // list shows them on two lines rather than one joined label.
        .accessibilityLabel(Text(Self.title(item.row)))
        .accessibilityValue(Text(verbatim: note ?? ""))
        .accessibilityIdentifier(item.row.identifier)
    }

    private var divider: some View {
        Rectangle()
            .fill(Theme.color(.hairline))
            .frame(height: 1)
            .padding(.horizontal, SpacingToken.lg.value)
            .padding(.vertical, SpacingToken.sm.value / 2)
            .accessibilityHidden(true)
    }

    private static func title(_ row: ShareRow) -> LocalizedStringKey {
        switch row {
        case .addBookmark: "Add Bookmark"
        case .removeBookmark: "Remove Bookmark"
        case .addToFavorites: "Add to Favorites"
        case .removeFromFavorites: "Remove from Favorites"
        case .saveForLater: "Save for Later"
        case .removeFromSaveForLater: "Remove from Save for Later"
        case .sendToPhone: "Send to Phone"
        case .qrCode: "QR Code"
        case .openInYouTube: "Open in YouTube"
        case .openInInfuse: "Open in Infuse"
        }
    }

    private static func symbol(_ row: ShareRow) -> String {
        switch row {
        case .addBookmark: "book"
        case .removeBookmark: "book.fill"
        case .addToFavorites: "star"
        case .removeFromFavorites: "star.slash"
        // Safari's Reading List glyph.
        case .saveForLater: "eyeglasses"
        case .removeFromSaveForLater: "eyeglasses.slash"
        case .sendToPhone: "iphone"
        case .qrCode: "qrcode"
        case .openInYouTube: "play.rectangle"
        case .openInInfuse: "arrow.up.forward.app"
        }
    }

    private static func text(_ note: ShareMenu.Note) -> String {
        switch note {
        case .guest: String(localized: "Guest keeps no bookmarks")
        case .guestSaved: String(localized: "Guest keeps no pages for later")
        case .alsoFavorite: String(localized: "Also removes it from Favorites")
        case .notWebPage: String(localized: "Only for web pages")
        case .phone(let name):
            String(localized: "To \(name)", comment: "Send to Phone's one connected phone, by its name")
        case .phones(let count): String(localized: "To \(count) phones")
        case .noPhone: String(localized: "No phone connected")
        case .withoutSignIn: String(localized: "Without the site's sign-in")
        }
    }
}
