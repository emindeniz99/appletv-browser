//
//  ShareMenuView.swift
//  Browser
//
//  The toolbar's Share menu (DESIGN.md, The toolbar: slot 8; design stage 6b): Add Bookmark, Add to
//  Favorites, Send to Phone and QR Code, in one glass menu that hangs from the Share button, its
//  trailing edge under the button's (`ToolbarLayout.shareTrailing`), as the page menu hangs from its own.
//  It is drawn as the page menu is, for the page menu's reasons (docs/engine.md, The page menu): the
//  phone's screen list cannot open or read a system `Menu`. A row that does not apply is dimmed,
//  never removed. Every row closes the menu.
//

import BrowserCore
import SwiftUI

struct ShareMenuState {
    var isPrivate: Bool
    /// The page is a bookmark already, or a favourite; Guest saves neither.
    var isBookmarked: Bool
    var isFavorite: Bool
    var canSave: Bool
    /// The page has an address a phone or a QR code can carry.
    var hasAddress: Bool
}

enum ShareAction: String, CaseIterable {
    case addBookmark, addToFavorites, sendToPhone, qrCode

    var identifier: String { "share.\(rawValue)" }
}

struct ShareMenuView: View {
    let state: ShareMenuState
    /// Where the menu hangs: its trailing edge under the Share button's.
    let trailing: Double
    let onAction: (ShareAction) -> Void
    let onDismiss: () -> Void

    @FocusState private var focus: ShareAction?
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The symbol's column grows with the text, as the page menu's does: at XXXL the glyph touched
    /// its label (design check of stage 7 part B).
    @ScaledMetric(relativeTo: .body) private var symbolColumn = SpacingToken.faviconRow.value
    @State private var dismissalID = UUID()

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            VStack(alignment: .leading, spacing: 0) {
                row(.addBookmark, "Add Bookmark", "book", isEnabled: state.canSave && !state.isBookmarked)
                row(.addToFavorites, "Add to Favorites", "star", isEnabled: state.canSave && !state.isFavorite)
                row(.sendToPhone, "Send to Phone", "iphone", isEnabled: state.hasAddress)
                row(.qrCode, "QR Code", "qrcode", isEnabled: state.hasAddress)
            }
            .modifier(PageMenuPlatter(isPrivate: state.isPrivate, width: width))
            .offset(x: trailing - width, y: Self.top)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text("Share"))
        }
        .ignoresSafeArea()
        .onExitCommand(perform: onDismiss)
        .onPlayPauseCommand(perform: onDismiss)
        .onAppear {
            PanelDismissals.add(dismissalID, onDismiss)
            focus = ShareAction.allCases.first { isEnabled($0) }
        }
        .onDisappear { PanelDismissals.remove(dismissalID) }
    }

    /// The page menu's width, wider at the accessibility text sizes (`PageMenu.width`).
    private var width: Double { PageMenu.width(accessibilitySize: typeSize.isAccessibilitySize) }

    /// A little under the toolbar, as the page menu hangs from the address field.
    private static var top: Double {
        SpacingToken.safeTop.value + SpacingToken.toolbarHeight.value + SpacingToken.sm.value
    }

    private func isEnabled(_ action: ShareAction) -> Bool {
        switch action {
        case .addBookmark: state.canSave && !state.isBookmarked
        case .addToFavorites: state.canSave && !state.isFavorite
        case .sendToPhone, .qrCode: state.hasAddress
        }
    }

    private func row(
        _ action: ShareAction, _ title: LocalizedStringKey, _ systemImage: String, isEnabled: Bool
    ) -> some View {
        Button {
            onAction(action)
        } label: {
            HStack(spacing: SpacingToken.md.value + SpacingToken.xs.value) {
                Image(systemName: systemImage)
                    .font(.body)
                    .frame(width: symbolColumn)
                    .accessibilityHidden(true)
                Text(title).font(.body).lineLimit(typeSize.isAccessibilitySize ? 2 : 1).minimumScaleFactor(0.8)
                Spacer(minLength: SpacingToken.sm.value)
            }
            .padding(.horizontal, SpacingToken.md.value)
            // Room between the grown rows at the accessibility sizes, as in the page menu.
            .padding(.vertical, typeSize.isAccessibilitySize ? SpacingToken.sm.value : 0)
            .frame(minHeight: SpacingToken.rowHeight.value)
        }
        .buttonStyle(PageMenuRowStyle())
        .disabled(!isEnabled)
        .focused($focus, equals: action)
        .accessibilityIdentifier(action.identifier)
    }
}
