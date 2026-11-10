//
//  DiagnosticsCommand.swift
//  BrowserRemote
//
//  Diagnostics on the phone (docs/remote.md, Diagnostics on the phone): the TV's diagnostics log,
//  read for one phone, and Clear Log.
//
//  Phone to TV:
//  - `{"t":"diag","op":"get","id"}`: the log, as this phone may read it (`DiagnosticsReader` in
//    BrowserCore replaces the addresses it may not see).
//  - `{"t":"diag","op":"clear"}`: Clear Log, as Settings > About has it; the panel asks first.
//
//  TV to phone, to that phone only: `{"t":"diag","op":"ready","id","build","parts","lines"}`, then
//  `{"t":"diag","op":"part","id","seq","data","last"}`: the parts of one JSON text,
//  `{"entries":[{"l","k","u","b"}]}` (the line, its kind, whether it is an unexpected end, and
//  that end's build), oldest first. Clear answers with the notice `diag-cleared`.
//

import Foundation

public enum DiagnosticsCommand: Sendable, Equatable {
    case get(id: String)
    case clear

    /// A `diag` message.
    init?(_ message: [String: Any]) {
        switch message["op"] as? String {
        case "get":
            guard let id = BookmarkUploads.id(message["id"]) else { return nil }
            self = .get(id: id)
        case "clear":
            self = .clear
        default:
            return nil
        }
    }
}

/// What the phone hears about the log. Each has a sentence in the panel (`PanelStringsTests`).
public enum DiagnosticsNotice {
    /// The log was cleared (done, not a refusal).
    public static let cleared = "diag-cleared"
    /// Guest may read the log, without addresses, but not clear what the profiles left in it.
    public static let guest = "guest-diagnostics"

    public static let all = [cleared, guest]
}
