//
//  ProfileCommand.swift
//  BrowserRemote
//
//  Profiles on the phone (docs/remote.md, Profiles on the phone): create, edit, delete and copy
//  one profile into another (`prof`), and the PIN that a profile with one asks for first, typed
//  on the phone's own pad (`prof` with `op: unlock`). Only the shape is checked here; who may do
//  what, and with which PIN, is BrowserCore's `ProfileManagement`, and the names, pictures and
//  sections are held to the TV's own lists there too.
//

import Foundation

public enum ProfileCommand: Sendable, Equatable {
    /// A new profile with this name and picture (an SF Symbols name and `#rrggbb`, as the state
    /// carries them).
    case add(name: String, symbol: String, color: String)
    /// A new name, symbol or colour for the profile; at least one.
    case edit(id: String, name: String?, symbol: String?, color: String?)
    case delete(id: String)
    /// What copying `from` into `to` would do, per section, for this phone only.
    case preview(from: String, to: String)
    /// Writes `sections` of `from` into `to`, merging or replacing each.
    case copy(from: String, to: String, sections: [String], replace: Bool)
    /// The profile's PIN, from the phone's pad, before an action on it.
    case unlock(id: String, pin: String)

    /// A name is cut to 20 characters on the TV; longer than this is not a name.
    public static let maxName = 80
    public static let maxSections = 16

    public init?(_ message: [String: Any]) {
        guard message["t"] as? String == "prof" else { return nil }
        let id = Self.id(message["id"])
        switch message["op"] as? String {
        case "add":
            guard let name = Self.name(message["name"]), let symbol = Self.symbol(message["symbol"]),
                let color = Self.color(message["color"])
            else { return nil }
            self = .add(name: name, symbol: symbol, color: color)
        case "edit":
            guard let id else { return nil }
            let name = message["name"].map(Self.name)
            let symbol = message["symbol"].map(Self.symbol)
            let color = message["color"].map(Self.color)
            // A field that is there must be well formed, and one must be there.
            guard name != .some(nil), symbol != .some(nil), color != .some(nil),
                name != nil || symbol != nil || color != nil
            else { return nil }
            self = .edit(id: id, name: name ?? nil, symbol: symbol ?? nil, color: color ?? nil)
        case "delete":
            guard let id else { return nil }
            self = .delete(id: id)
        case "preview":
            guard let from = Self.id(message["from"]), let to = Self.id(message["to"]) else { return nil }
            self = .preview(from: from, to: to)
        case "copy":
            guard let from = Self.id(message["from"]), let to = Self.id(message["to"]),
                let names = message["sections"] as? [Any], (1...Self.maxSections).contains(names.count)
            else { return nil }
            let sections = names.compactMap { $0 as? String }.filter {
                (1...32).contains($0.count)
                    && $0.unicodeScalars.allSatisfy { $0.isASCII && CharacterSet.letters.contains($0) }
            }
            guard sections.count == names.count else { return nil }
            switch message["mode"] as? String {
            case "merge": self = .copy(from: from, to: to, sections: sections, replace: false)
            case "replace": self = .copy(from: from, to: to, sections: sections, replace: true)
            default: return nil
            }
        case "unlock":
            // Four digits, or a pattern of 4 to 6 steps written as U, D, L and R.
            guard let id, let pin = message["pin"] as? String, Self.isLockSecret(pin) else { return nil }
            self = .unlock(id: id, pin: pin)
        default:
            return nil
        }
    }

    /// Four ASCII digits, or 4 to 6 of the letters U, D, L and R.
    private static func isLockSecret(_ text: String) -> Bool {
        let scalars = text.unicodeScalars
        if scalars.count == 4, scalars.allSatisfy({ ("0"..."9").contains($0) }) { return true }
        return (4...6).contains(scalars.count) && scalars.allSatisfy { "UDLR".unicodeScalars.contains($0) }
    }

    /// "default", "guest" or 8 hex digits on the TV: ASCII letters and digits here.
    private static func id(_ value: Any?) -> String? {
        guard let text = value as? String, (1...RemoteCommand.maxProfileID).contains(text.count),
            text.unicodeScalars.allSatisfy({ $0.isASCII && CharacterSet.alphanumerics.contains($0) })
        else { return nil }
        return text
    }

    /// One line, white space collapsed; empty stays empty, so the TV says the profile needs a name.
    private static func name(_ value: Any?) -> String? {
        guard let text = value as? String, text.count <= maxName else { return nil }
        let words = text.unicodeScalars.split {
            CharacterSet.whitespacesAndNewlines.contains($0) || CharacterSet.controlCharacters.contains($0)
        }
        return words.map { String(String.UnicodeScalarView($0)) }.joined(separator: " ")
    }

    /// An SF Symbols name: lowercase ASCII letters and dots.
    private static func symbol(_ value: Any?) -> String? {
        guard let text = value as? String, (1...40).contains(text.count),
            text.unicodeScalars.allSatisfy({ ("a"..."z").contains($0) || $0 == "." })
        else { return nil }
        return text
    }

    /// `#rrggbb`, lowercase or uppercase.
    private static func color(_ value: Any?) -> String? {
        guard let text = value as? String, text.count == 7, text.first == "#",
            text.dropFirst().unicodeScalars.allSatisfy({
                CharacterSet(charactersIn: "0123456789abcdefABCDEF").contains($0)
            })
        else { return nil }
        return text.uppercased()
    }
}

/// The notices of profile management (docs/remote.md); the done ones go with `warn: false`. The
/// panel has a sentence for each (`PanelStringsTests`).
public enum ProfileNotice {
    /// BrowserCore's `ProfileManagement.Refusal` raw values, which this library does not link (a
    /// test holds the two lists together).
    public static let refusals = ["guest-profiles", "profile-gone", "profile-default", "copy-same", "profiles-full"]
    /// The name is empty once trimmed.
    public static let nameEmpty = "profile-name-empty"
    /// Another profile has the name, ignoring case.
    public static let nameTaken = "profile-name-taken"
    /// A symbol or colour that is not one of the TV's.
    public static let invalid = "profile-invalid"
    /// A section that is not one the TV copies.
    public static let sections = "copy-sections"

    public static let added = "profile-added"
    public static let saved = "profile-saved"
    public static let deleted = "profile-deleted"
    public static let copied = "profile-copied"

    public static let done: Set<String> = [added, saved, deleted, copied]
    public static let all = refusals + [nameEmpty, nameTaken, invalid, sections] + Array(done)
}
