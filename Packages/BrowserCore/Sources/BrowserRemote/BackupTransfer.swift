//
//  BackupTransfer.swift
//  BrowserRemote
//
//  Back Up and Restore from the phone (docs/remote.md, Backup and Restore): the commands, read
//  from an opened message, and the limits the server holds a backup upload to. This library does
//  not link BrowserCore, so a section is a short name here; the app maps it to `BackupSection`
//  and ignores one it does not know.
//
//  Phone to TV:
//  - `{"t":"backup","op":"info"}`: what each section of the active profile holds.
//  - `{"t":"backup","op":"make","id","sections":[…]}`: a file of those sections, sent back in parts.
//  - `{"t":"restore","id","seq","data","last"}`: one part of a file to restore.
//  - `{"t":"restore","op":"apply","id","sections":[…],"mode":"merge"|"replace"}`: restores them.
//  - `{"t":"restore","op":"cancel","id"}`: forgets the file.
//

import Foundation

public enum BackupTransfer: Sendable, Equatable {
    case info
    case make(id: String, sections: [String])
    /// A part of a file to restore. The server puts the parts together (`BookmarkUploads` with
    /// `BackupTransfer.uploads`); the app gets only `file`.
    case part(BookmarkUploads.Part)
    /// A whole file. Only the server makes it; no message parses to it.
    case file(id: String, text: String)
    case apply(id: String, sections: [String], replace: Bool)
    case cancel(id: String)

    /// The largest backup the phone may send: `ProfileBackup.maxFileBytes` (a test holds the two
    /// equal).
    public static let maxBytes = 24 * 1024 * 1024
    /// What the server holds a restore's upload to, and what the phone hears when it breaks.
    public static let uploads = BookmarkUploads.Kind(
        maxBytes: maxBytes, tooLarge: BackupNotice.tooLarge, broken: BackupNotice.broken)
    /// The most sections a message names, and the longest name.
    static let maxSections = 16
    static let maxSectionName = 24

    /// `backup` and `restore` messages.
    init?(_ message: [String: Any]) {
        let op = message["op"] as? String
        switch message["t"] as? String {
        case "backup":
            switch op {
            case "info":
                self = .info
            case "make":
                guard let id = BookmarkUploads.id(message["id"]), let sections = Self.sections(message["sections"]),
                    !sections.isEmpty
                else { return nil }
                self = .make(id: id, sections: sections)
            default:
                return nil
            }
        case "restore":
            guard let id = BookmarkUploads.id(message["id"]) else { return nil }
            switch op {
            case nil:
                guard let seq = message["seq"] as? NSNumber, CFGetTypeID(seq) != CFBooleanGetTypeID(),
                    seq.doubleValue == seq.doubleValue.rounded(), (0..<1e9).contains(seq.doubleValue),
                    let data = message["data"] as? String
                else { return nil }
                let last = (message["last"] as? NSNumber).map {
                    CFGetTypeID($0) == CFBooleanGetTypeID() && $0.boolValue
                }
                self = .part(BookmarkUploads.Part(id: id, seq: seq.intValue, data: data, last: last ?? false))
            case "apply":
                guard let sections = Self.sections(message["sections"]), !sections.isEmpty else { return nil }
                switch message["mode"] as? String {
                case "merge": self = .apply(id: id, sections: sections, replace: false)
                case "replace": self = .apply(id: id, sections: sections, replace: true)
                default: return nil
                }
            case "cancel":
                self = .cancel(id: id)
            default:
                return nil
            }
        default:
            return nil
        }
    }

    /// A list of section names: at most `maxSections`, each 1 to `maxSectionName` ASCII letters,
    /// each once.
    private static func sections(_ value: Any?) -> [String]? {
        guard let list = value as? [Any], list.count <= maxSections else { return nil }
        var names: [String] = []
        for item in list {
            guard let name = item as? String, (1...maxSectionName).contains(name.count),
                name.unicodeScalars.allSatisfy({ $0.isASCII && CharacterSet.letters.contains($0) })
            else { return nil }
            if !names.contains(name) { names.append(name) }
        }
        return names
    }
}

/// What the phone hears about a backup or a restore: `notice` codes and the `code` of a restore
/// that failed. Each has a sentence in the panel (`PanelStringsTests`); BrowserCore's
/// `BackupProblem` codes (`restore-newer` and the rest) are among them.
public enum BackupNotice {
    /// Guest keeps nothing to back up and takes no restore.
    public static let guest = "guest-backup"
    /// A part missing, out of order or late: the phone may send the file again.
    public static let broken = "restore-failed"
    public static let tooLarge = "restore-too-large"
    /// Apply came for a file the TV no longer holds (too late, another profile, a new file).
    public static let gone = "restore-gone"
    /// A restore finished; the TV shows its own notice. A `warn: false` notice.
    public static let restored = "restored"
    /// A backup with no section chosen, or one still over the size cap with every add-on and the
    /// whole history left out.
    public static let empty = "backup-empty"
    public static let backupTooLarge = "backup-too-large"

    /// Every code here, and those of `BackupProblem`, which BrowserCore defines.
    public static let all = [
        guest, broken, tooLarge, gone, restored, empty, backupTooLarge, "restore-broken", "restore-foreign",
        "restore-newer",
    ]
}
