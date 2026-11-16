//
//  LinkActions.swift
//  BrowserCore
//
//  The link menu (candidate C5, docs/remote-controls.md, Link actions): a held Select over a link
//  opens a menu of what can be done with it, as touch and hold on a link does in Safari on iOS.
//  The link is the one around the element the highlight is on (smart focus) or the element under
//  the pointer. Its address is WebKit's: the link's own `href` property, which WebKit has already
//  resolved against the document's base; nothing here builds an address from strings. Only an
//  http or https link gets the menu: a `javascript:` link runs the page's code and has no address
//  to open elsewhere, and `mailto:`, `tel:`, `data:` and `blob:` have nothing a TV can do with them,
//  so the hold over one does what it does anywhere else.
//

import Foundation

extension PageFunctions {
    /// `function(element) -> element | null`: the link around `element`: the element itself or the
    /// nearest ancestor that is an `<a>` or `<area>` with an `href` (an SVG `<a>`'s `xlink:href`
    /// counts), out through shadow roots to their hosts. An `<a>` without `href` is a named anchor,
    /// not a link, and the walk goes on past it.
    public static let linkAround = """
        function(el) {
          for (var depth = 0; el && depth < 64; depth++) {
            if (el.nodeType === 1) {
              var tag = String(el.localName || el.tagName || '').toLowerCase();
              if ((tag === 'a' || tag === 'area') && (el.hasAttribute('href')
                  || (el.hasAttributeNS && el.hasAttributeNS('http://www.w3.org/1999/xlink', 'href')))) { return el; }
            }
            el = el.parentElement || (el.parentNode && el.parentNode.host) || null;
          }
          return null;
        }
        """

    /// `function(link) -> string`: where `link` goes, as WebKit resolved it. An HTML link's `href`
    /// property is the resolved address already; an SVG link's is an `SVGAnimatedString`, whose
    /// value is resolved by the URL parser against the link's `baseURI`. '' when it cannot be read.
    public static let linkAddress = """
        function(a) {
          try {
            if (typeof a.href === 'string') { return a.href; }
            if (a.href && typeof a.href.baseVal === 'string') { return new URL(a.href.baseVal, a.baseURI).href; }
          } catch (err) {}
          return '';
        }
        """
}

public enum LinkActions {
    /// The link a held Select is over.
    public struct Link: Equatable, Sendable {
        public var url: URL
        /// The link's name (`PageFunctions.linkName`), possibly empty.
        public var name: String

        public init(url: URL, name: String) {
            self.url = url
            self.name = name
        }

        /// The page script's answer (`{u, n}`), or nil when there is no link or it is not http or
        /// https.
        public init?(json: String?) {
            guard let data = json?.data(using: .utf8),
                let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                let address = object["u"] as? String, let url = URL(string: address), LinkActions.opens(url)
            else { return nil }
            let words = (object["n"] as? String ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
            self.init(url: url, name: String(words.prefix(LinkActions.maxName)))
        }
    }

    /// The longest name the menu shows as its title.
    public static let maxName = 80

    /// Whether a link to `url` gets the menu: http or https with a host.
    public static func opens(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return false }
        return url.host()?.isEmpty == false
    }

    /// One row of the menu.
    public enum Row: Equatable, Sendable {
        /// A new normal tab after this one, switched to. Not offered from a private tab.
        case openInNewTab
        /// A new private tab after this one, switched to.
        case openInNewPrivateTab
        /// The link as a bookmark (not a favourite), named by its text. Not for Guest, which keeps
        /// none, nor for an address already saved.
        case addBookmark
        /// The link in Save for Later, named by its text, or out of it when it is there already:
        /// Share's rule for a page (`ShareMenu`). From a private tab too, as Add Bookmark there;
        /// never for Guest, which keeps no pages.
        case saveForLater
        case removeFromSaveForLater
        /// The toolbar's Share menu (`ShareMenu`) for the link's address instead of the page's: Send
        /// to Phone and QR Code live there, not in this menu (owner, 2026-11-16), so the sheet stays
        /// short. Guest too: Share dims what Guest cannot keep, and sends and shows the rest.
        case share
        /// What the hold does away from a link (`HeldSelect`), so the switch stays one hold and one
        /// press away while the highlight sits on a link: smart focus to the pointer (or Click
        /// Only), the pointer back to smart focus.
        case usePointerMode(SitePointerMode)
    }

    /// Whether the hold looks for a link at all. Drag mode's hold drops the grab, and with VoiceOver
    /// the hold does nothing: neither opens the menu.
    public static func looksForLink(_ hold: HeldSelect) -> Bool {
        switch hold {
        case .showPointer, .grabElseSmartFocus: true
        case .drop, .nothing: false
        }
    }

    /// The mode the hold switches the page to when it is not over a link: the menu's last row.
    public static func switchTarget(of hold: HeldSelect) -> SitePointerMode? {
        switch hold {
        case .showPointer(let pointer): pointer
        case .grabElseSmartFocus: .smartFocus
        case .drop, .nothing: nil
        }
    }

    /// How far, in screen points, the pointer moves while Select is still held before a hold over
    /// a link becomes a grab (`holdBecomesGrab`): a thumb resting on the clickpad drifts a few
    /// points; a drag is meant.
    public static let grabDistance: Double = 24

    /// Whether a held Select over a link becomes a grab (owner, 2026-11-16, through the
    /// coordinator): with the pointer, a link inside something draggable (a carousel of linked
    /// cards) is grabbed and dragged when the pointer moves `grabDistance` or more while Select is
    /// down, and gets the link menu when Select is let go without that move, as touch and hold
    /// does on the iPhone. `dx` and `dy` are the move since the hold began. Smart focus has no
    /// pointer to move, so its hold always opens the menu.
    public static func holdBecomesGrab(_ hold: HeldSelect, dx: Double, dy: Double) -> Bool {
        guard hold == .grabElseSmartFocus else { return false }
        return dx * dx + dy * dy >= grabDistance * grabDistance
    }

    /// The rows, in order. A private tab's link opens only in a private tab: a normal tab would put
    /// it in History, which a private tab never does (docs/privacy.md, Private tabs). Every Guest
    /// tab is private, so Guest gets the same.
    public static func rows(
        isPrivate: Bool, isGuest: Bool, isBookmarked: Bool, isSaved: Bool, hold: HeldSelect
    ) -> [Row] {
        var rows: [Row] = isPrivate || isGuest ? [.openInNewPrivateTab] : [.openInNewTab, .openInNewPrivateTab]
        if !isGuest, !isBookmarked { rows.append(.addBookmark) }
        // Share dims its row for Guest; an action sheet cannot dim a row, so it is left out.
        if !isGuest { rows.append(isSaved ? .removeFromSaveForLater : .saveForLater) }
        rows.append(.share)
        if let target = switchTarget(of: hold) { rows.append(.usePointerMode(target)) }
        return rows
    }
}
