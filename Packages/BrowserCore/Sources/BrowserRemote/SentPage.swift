//
//  SentPage.swift
//  BrowserRemote
//
//  Send to Phone (docs/remote.md, Send to Phone): the TV's menu sends the page on screen, or the
//  link under the pointer, to every connected phone that may see the active profile. The phone
//  shows "Sent from the TV" with Open and Copy, so only an address a phone can open in a new tab
//  is sent: `http` or `https` with a host. A private tab's page goes too, since the owner asked
//  for it there, marked so the phone keeps it out of its list (and the TV logs no address).
//
//  TV to phone: `{"t":"sent","url","title","private"}`.
//

import Foundation

public enum SentPage {
    /// The longest address sent: more than a phone's address bar takes in practice, and far
    /// under what one message may hold.
    public static let maxAddress = 8_192
    /// The longest title sent; the TV's own titles are cut at the same length.
    public static let maxTitle = 200

    /// The message for `url`, titled `title` (the site's name when empty), or nil when a phone
    /// should not be handed it: not `http` or `https`, no host, or too long.
    public static func message(url: URL, title: String, isPrivate: Bool) -> [String: any Sendable]? {
        let address = url.absoluteString
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
            let host = url.host(), !host.isEmpty, address.count <= maxAddress,
            !address.unicodeScalars.contains(where: { CharacterSet.whitespacesAndNewlines.contains($0) })
        else { return nil }
        let words = title.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
        let shown = words.isEmpty ? host : String(words.prefix(maxTitle))
        return ["t": "sent", "url": address, "title": shown, "private": isPrivate]
    }
}
