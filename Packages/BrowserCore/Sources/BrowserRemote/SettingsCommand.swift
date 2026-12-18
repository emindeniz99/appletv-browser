//
//  SettingsCommand.swift
//  BrowserRemote
//
//  The Settings page on the phone (docs/remote.md, Settings on the phone): it reads the TV's
//  description of every setting it may change (`set` with `op: get`, answered to that phone
//  only), changes one (`set` with `op: set`) and edits the search engines (`engine`). Only the
//  shape is checked here; the TV holds the id and the value to its own description, so a setting
//  the phone may not change, or a value the TV does not offer, is refused there.
//

import Foundation

public enum SettingsCommand: Sendable, Equatable {
    /// The description, for this phone only.
    case read
    /// One setting's new value: a switch's boolean, or a choice's, number's or text's string.
    case change(id: String, value: Value)
    /// An engine of the user's: a name, an address with `%s`, a keyword (may be empty).
    case addEngine(name: String, template: String, keyword: String)
    /// What the phone changed of an engine: a custom engine's name, address or keyword, a built-in
    /// engine's keyword, one or more of them. Nil stays as the TV has it, so a phone whose copy is
    /// older than the TV's sends back nothing it did not change.
    case editEngine(id: String, name: String?, template: String?, keyword: String?)
    case deleteEngine(id: String)

    public enum Value: Sendable, Equatable {
        case toggle(Bool)
        case text(String)
    }

    /// An id is a `SettingID` raw value or `blocklist.` and a list's id: ASCII, at most this long.
    public static let maxID = 64
    /// An engine's id: a built-in raw value, or `custom-` and 8 hex digits.
    public static let maxEngineID = 32

    public init?(_ message: [String: Any]) {
        let op = message["op"] as? String
        switch message["t"] as? String {
        case "set":
            switch op {
            case "get": self = .read
            case "set":
                guard let id = Self.id(message["id"], max: Self.maxID), let value = Self.value(message["value"]) else {
                    return nil
                }
                self = .change(id: id, value: value)
            default: return nil
            }
        case "engine":
            let keyword = message["keyword"] == nil ? "" : Self.line(message["keyword"])
            switch op {
            case "add":
                guard let name = Self.line(message["name"]), let template = Self.line(message["url"]), let keyword
                else { return nil }
                self = .addEngine(name: name, template: template, keyword: keyword)
            case "edit":
                guard let id = Self.id(message["id"], max: Self.maxEngineID) else { return nil }
                // A field that is there must be well formed, and one must be there.
                let name = message["name"].map(Self.line)
                let template = message["url"].map(Self.line)
                let keyword = message["keyword"].map(Self.line)
                guard name != .some(nil), template != .some(nil), keyword != .some(nil),
                    name != nil || template != nil || keyword != nil
                else { return nil }
                self = .editEngine(id: id, name: name ?? nil, template: template ?? nil, keyword: keyword ?? nil)
            case "delete":
                guard let id = Self.id(message["id"], max: Self.maxEngineID) else { return nil }
                self = .deleteEngine(id: id)
            default: return nil
            }
        default:
            return nil
        }
    }

    /// ASCII letters, digits, `.`, `-` and `_`.
    private static func id(_ value: Any?, max: Int) -> String? {
        guard let text = value as? String, (1...max).contains(text.count),
            text.unicodeScalars.allSatisfy({
                $0.isASCII && (CharacterSet.alphanumerics.contains($0) || ".-_".unicodeScalars.contains($0))
            })
        else { return nil }
        return text
    }

    /// A JSON boolean, or a string of one line.
    private static func value(_ value: Any?) -> Value? {
        if let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() {
            return .toggle(number.boolValue)
        }
        return line(value).map(Value.text)
    }

    /// Text within `RemoteCommand.maxText`, tabs as spaces, no control characters.
    private static func line(_ value: Any?) -> String? {
        RemoteCommand.text(value)?.replacingOccurrences(of: "\t", with: " ")
    }
}

/// The notices of the Settings page (docs/remote.md); the done ones go with `warn: false`. The
/// panel has a sentence for each (`PanelStringsTests`).
public enum SettingsNotice {
    /// No setting the phone may change has the id: unknown, TV only, hidden on this tvOS, or not
    /// one of Guest's.
    public static let gone = "setting-gone"
    /// The value is not one the TV offers for the setting, or not of its kind.
    public static let invalid = "setting-invalid"
    /// Guest's engines are the built-in ones; it keeps none of its own.
    public static let guest = "guest-settings"
    /// Done: the engine is in the list.
    public static let engineAdded = "engine-added"
    /// Done: a setting behind the profile's PIN (Allowed Websites) changed, after the phone's PIN.
    public static let saved = "setting-saved"

    /// BrowserCore's `SearchEngines.Refusal` raw values, which this library does not link (a test
    /// holds the two lists together); each is answered as `engine-<value>`.
    public static let engineRefusals = [
        "name", "scheme", "placeholder", "credentials", "address", "keyword", "keyword-taken", "full", "gone",
        "built-in",
    ]

    public static func engine(_ refusal: String) -> String { "engine-" + refusal }

    public static let done: Set<String> = [engineAdded, saved]
    public static let all = [gone, invalid, guest, engineAdded, saved] + engineRefusals.map(engine)
}
