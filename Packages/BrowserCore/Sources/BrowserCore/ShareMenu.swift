//
//  ShareMenu.swift
//  BrowserCore
//
//  The toolbar's Share menu (DESIGN.md, The toolbar: Share): which rows it shows, in which group,
//  whether each can be pressed, and the line under a row. tvOS has no system share sheet
//  (`ShareLink` and `UIActivityViewController` are unavailable), so there is no AirDrop, Copy or
//  Messages: Share is the app's own menu, and it holds only what works on an Apple TV.
//
//  Three groups, in this order: this page (Add Bookmark, Add to Favorites, Save for Later), send (Send to Phone,
//  QR Code), and Open In (Open in YouTube, Open in Infuse). The first two groups are always there,
//  a row that cannot be pressed dimmed with the reason under it. A page that is saved already gets
//  Remove Bookmark, Remove from Favorites and Remove from Save for Later in the same places, as
//  Safari's share menu does, so it is unsaved from where it was saved. The Open In rows show only while their app is installed
//  and the page has something it can open, so the group is often absent. Where Open in YouTube
//  is offered, Infuse is not.
//

import Foundation

/// One row of the Share menu.
public enum ShareRow: String, CaseIterable, Sendable {
    case addBookmark, removeBookmark, addToFavorites, removeFromFavorites, saveForLater, removeFromSaveForLater
    case sendToPhone, qrCode, openInYouTube, openInInfuse

    /// A stable name for UI tests and the phone's screen list.
    public var identifier: String { "share.\(rawValue)" }
}

public enum ShareMenu {
    /// What the rows depend on, read when the menu opens and again when the Infuse check answers.
    public struct Context: Equatable, Sendable {
        /// Guest saves no bookmarks or favourites.
        public var isGuest: Bool
        public var isBookmarked: Bool
        public var isFavorite: Bool
        /// The page is in Save for Later.
        public var isSaved: Bool
        /// The page has an http(s) address a phone or a QR code can carry (`PageQRCode.payload`).
        public var hasAddress: Bool
        /// The names of the phones connected now, sorted.
        public var phones: [String]
        /// The page is a YouTube video and the YouTube app is installed.
        public var youTube: Bool
        /// Infuse is installed and the page's video has an address it can play. Not offered when
        /// `youTube` is.
        public var infuse: Bool

        public init(
            isGuest: Bool = false, isBookmarked: Bool = false, isFavorite: Bool = false, isSaved: Bool = false,
            hasAddress: Bool = true, phones: [String] = [], youTube: Bool = false, infuse: Bool = false
        ) {
            self.isGuest = isGuest
            self.isBookmarked = isBookmarked
            self.isFavorite = isFavorite
            self.isSaved = isSaved
            self.hasAddress = hasAddress
            self.phones = phones
            self.youTube = youTube
            self.infuse = infuse
        }
    }

    /// The line under a row: why it is dimmed, where it goes, or what it leaves behind.
    public enum Note: Equatable, Sendable {
        /// Guest keeps no bookmarks.
        case guest
        /// Guest keeps nothing for later either.
        case guestSaved
        /// Remove Bookmark on a favourite: the favourite goes too, since a favourite is a bookmark.
        case alsoFavorite
        /// The page is not a web page (no http or https address).
        case notWebPage
        /// The one connected phone, by its name.
        case phone(String)
        /// More than one phone is connected; the page goes to each.
        case phones(Int)
        /// No phone is connected: the row opens Phone Remote to pair or connect one.
        case noPhone
        /// Infuse gets only the address, not the site's sign-in.
        case withoutSignIn
    }

    public struct Item: Equatable, Sendable {
        public var row: ShareRow
        public var isEnabled: Bool
        public var note: Note?

        public init(_ row: ShareRow, isEnabled: Bool = true, note: Note? = nil) {
            self.row = row
            self.isEnabled = isEnabled
            self.note = note
        }
    }

    /// The groups, in order, each with its rows; an empty group is left out.
    public static func groups(_ context: Context) -> [[Item]] {
        // Guest keeps nothing, so its page is never saved: both add rows, dimmed, saying why.
        let thisPage: [Item] =
            context.isGuest
            ? [
                Item(.addBookmark, isEnabled: false, note: .guest),
                Item(.addToFavorites, isEnabled: false, note: .guest),
                Item(.saveForLater, isEnabled: false, note: .guestSaved),
            ]
            : [
                context.isBookmarked
                    ? Item(.removeBookmark, note: context.isFavorite ? .alsoFavorite : nil) : Item(.addBookmark),
                context.isFavorite ? Item(.removeFromFavorites) : Item(.addToFavorites),
                // Save for Later keeps a web address to open again, as Safari's Reading List does.
                context.isSaved
                    ? Item(.removeFromSaveForLater)
                    : Item(
                        .saveForLater, isEnabled: context.hasAddress, note: context.hasAddress ? nil : .notWebPage),
            ]
        let send: [Item] = [
            Item(
                .sendToPhone, isEnabled: context.hasAddress, note: context.hasAddress ? phoneNote(context) : .notWebPage
            ),
            Item(.qrCode, isEnabled: context.hasAddress, note: context.hasAddress ? nil : .notWebPage),
        ]
        var openIn: [Item] = []
        if context.youTube { openIn.append(Item(.openInYouTube)) }
        // Where Open in YouTube is offered, Infuse is not: YouTube's streams most likely do not play
        // there (owner, 2026-11-15).
        if context.infuse, !context.youTube { openIn.append(Item(.openInInfuse, note: .withoutSignIn)) }
        return [thisPage, send, openIn].filter { !$0.isEmpty }
    }

    /// Where focus starts: the first row that can be pressed.
    public static func initialFocus(_ context: Context) -> ShareRow? {
        groups(context).joined().first { $0.isEnabled }?.row
    }

    private static func phoneNote(_ context: Context) -> Note {
        switch context.phones.count {
        case 0: .noPhone
        case 1: .phone(context.phones[0])
        default: .phones(context.phones.count)
        }
    }
}
