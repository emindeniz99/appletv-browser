//
//  FiltersCommand.swift
//  BrowserRemote
//
//  My Filters on the phone (docs/remote.md, My Filters on the phone): the rules, typed or pasted
//  where typing is easy, and the lists added by address. Only the shape is checked here; the TV
//  checks the text, the address and the name as its own Settings screen does.
//
//  Phone to TV:
//  - `{"t":"filters","op":"get"}`: the rules, their switch, how the last save went and the lists,
//    answered to that phone only.
//  - `{"t":"filters","id","seq","data","last"}`: one part of the rules to save. A message carries
//    at most 16 KB, so the phone sends the text in parts; the server puts them together
//    (`BookmarkUploads` with `FiltersCommand.uploads`) and the app gets only `save`.
//  - `{"t":"filters","op":"on","value":true|false}`: My Filters on or off.
//  - `{"t":"filters","op":"add","url","name"}`: a list added by address.
//  - `{"t":"filters","op":"list","id","value":true|false}`: a list added by address on or off.
//  - `{"t":"filters","op":"remove","id"}`.
//

import Foundation

public enum FiltersCommand: Sendable, Equatable {
    case read
    /// A part of the rules. Only the server reads it; the app gets `save`.
    case part(BookmarkUploads.Part)
    /// The whole text. Only the server makes it; no message parses to it.
    case save(text: String)
    case enable(Bool)
    case addList(url: String, name: String)
    case setList(id: String, on: Bool)
    case removeList(id: String)

    /// The longest text the phone may send: BrowserCore's `MyFilters.maxTextBytes` (a test holds
    /// the two equal).
    public static let maxBytes = 30 * 1024
    /// What the server holds an upload of the rules to, and what the phone hears when it breaks.
    public static let uploads = BookmarkUploads.Kind(
        maxBytes: maxBytes, tooLarge: FiltersNotice.tooLarge, broken: FiltersNotice.broken)
    /// A list's id: `custom-` and 12 hex digits.
    public static let maxListID = 32
    /// An address and a name, as BrowserCore's `CustomBlocklists` takes them at most.
    public static let maxAddress = 512
    public static let maxName = 60

    init?(_ message: [String: Any]) {
        guard message["t"] as? String == "filters" else { return nil }
        switch message["op"] as? String {
        case nil:
            guard let id = BookmarkUploads.id(message["id"]), let seq = Self.integer(message["seq"]), seq >= 0,
                let data = message["data"] as? String
            else { return nil }
            self = .part(BookmarkUploads.Part(id: id, seq: seq, data: data, last: Self.isTrue(message["last"])))
        case "get":
            self = .read
        case "on":
            guard let on = Self.bool(message["value"]) else { return nil }
            self = .enable(on)
        case "add":
            guard let url = Self.line(message["url"], max: Self.maxAddress),
                let name = message["name"] == nil ? "" : Self.line(message["name"], max: Self.maxName)
            else { return nil }
            self = .addList(url: url, name: name)
        case "list":
            guard let id = Self.listID(message["id"]), let on = Self.bool(message["value"]) else { return nil }
            self = .setList(id: id, on: on)
        case "remove":
            guard let id = Self.listID(message["id"]) else { return nil }
            self = .removeList(id: id)
        default:
            return nil
        }
    }

    /// `custom-` and lowercase hex digits.
    private static func listID(_ value: Any?) -> String? {
        guard let id = value as? String, (1...maxListID).contains(id.count), id.hasPrefix("custom-"),
            id.dropFirst("custom-".count).allSatisfy({ $0.isHexDigit && !$0.isUppercase })
        else { return nil }
        return id
    }

    /// One line of text within `max` characters, without control characters.
    private static func line(_ value: Any?, max: Int) -> String? {
        guard let text = value as? String, text.count <= max,
            !text.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
        else { return nil }
        return text
    }

    private static func bool(_ value: Any?) -> Bool? {
        guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else { return nil }
        return number.boolValue
    }

    private static func isTrue(_ value: Any?) -> Bool { bool(value) ?? false }

    private static func integer(_ value: Any?) -> Int? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        let double = number.doubleValue
        guard double.isFinite, double == double.rounded(), (0..<1e9).contains(double) else { return nil }
        return Int(double)
    }
}

/// What the phone hears about My Filters and the lists added by address: `notice` codes, and the
/// `code` of an upload that failed. Each has a sentence in the panel (`PanelStringsTests`).
public enum FiltersNotice {
    /// Done: the rules were saved (their conversion follows; `get` says how it went).
    public static let saved = "filters-saved"
    /// Past the share: nothing was saved.
    public static let tooLarge = "filters-too-large"
    /// A part missing, out of order or late: the phone may send the text again.
    public static let broken = "filters-failed"
    /// Saved, but a rule could not be read: the last rules that converted stay in use.
    public static let badRule = "filters-bad-rule"
    /// Saved, but the conversion stopped: the last rules that converted stay in use.
    public static let notConverted = "filters-not-converted"
    /// Done: the list was added; the TV fetches it now.
    public static let listAdded = "list-added"

    /// BrowserCore's `CustomBlocklists.Refusal` raw values, which this library does not link (a
    /// test holds the two lists together); each is answered as `list-<value>`.
    public static let listRefusals = ["address", "credentials", "name", "duplicate", "full", "gone"]

    public static func list(_ refusal: String) -> String { "list-" + refusal }

    public static let done: Set<String> = [saved, listAdded]
    public static let all = [saved, tooLarge, broken, badRule, notConverted, listAdded] + listRefusals.map(list)
}
