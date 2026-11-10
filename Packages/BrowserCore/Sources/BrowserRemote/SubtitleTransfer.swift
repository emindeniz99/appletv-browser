//
//  SubtitleTransfer.swift
//  BrowserRemote
//
//  A subtitle file from the phone for the video in the native player (docs/remote.md, Subtitles
//  from the phone), and the phone's controls for it. The phone sends the file's bytes, not its
//  text: only the TV decides how to read them (`SubtitleText` in BrowserCore), so an old
//  Windows-1254 file keeps its Turkish letters. The bytes go as base64 in parts, put together by
//  the server like a bookmark file (`BookmarkUploads` with `SubtitleTransfer.uploads`); the app
//  gets only `file`.
//
//  Phone to TV:
//  - `{"t":"sub","id","seq","data","last","name"}`: one part, `data` base64; the last part names
//    the file.
//  - `{"t":"sub","op":"delay","step":"earlier"|"later"|"reset"}`: the Subtitle Delay menu's steps.
//  - `{"t":"sub","op":"show","on":true|false}`: the phone's file on, or subtitles off.
//  - `{"t":"sub","op":"remove"}`: drops the phone's file from the player and forgets it.
//
//  TV to phone: `{"t":"sub","op":"added","id","cues","name"}` or `{"t":"sub","op":"failed","id",
//  "code"}`, and the state's `media.subtitle` while the player shows a file from the phone.
//

import Foundation

public enum SubtitleTransfer: Sendable, Equatable {
    /// A part of a file, with the name the last part gives.
    case part(BookmarkUploads.Part, name: String?)
    /// A whole file, decoded from base64. Only the server makes it; no message parses to it.
    case file(id: String, name: String?, data: Data)
    case delay(Step)
    case show(Bool)
    case remove

    public enum Step: String, Sendable, CaseIterable {
        case earlier, later, reset
    }

    /// The largest file, in bytes: `SubtitleFile.maxBytes` in BrowserCore (a test holds the two
    /// equal).
    public static let maxFileBytes = 2 * 1024 * 1024
    /// The same in base64 characters, which is what the parts carry.
    public static let maxBytes = (maxFileBytes + 2) / 3 * 4
    /// What the server holds an upload to, and what the phone hears when it breaks.
    public static let uploads = BookmarkUploads.Kind(
        maxBytes: maxBytes, tooLarge: SubtitleNotice.tooLarge, broken: SubtitleNotice.broken)
    /// The longest file name the phone may send; the TV shows at most 80 characters of it.
    static let maxName = 1_024

    /// A `sub` message.
    init?(_ message: [String: Any]) {
        switch message["op"] as? String {
        case nil:
            guard let id = BookmarkUploads.id(message["id"]),
                let seq = message["seq"] as? NSNumber, CFGetTypeID(seq) != CFBooleanGetTypeID(),
                seq.doubleValue == seq.doubleValue.rounded(), (0..<1e9).contains(seq.doubleValue),
                let data = message["data"] as? String
            else { return nil }
            let last = (message["last"] as? NSNumber).map { CFGetTypeID($0) == CFBooleanGetTypeID() && $0.boolValue }
            let name = (message["name"] as? String).flatMap { $0.count <= Self.maxName ? $0 : nil }
            self = .part(BookmarkUploads.Part(id: id, seq: seq.intValue, data: data, last: last ?? false), name: name)
        case "delay":
            guard let step = (message["step"] as? String).flatMap(Step.init(rawValue:)) else { return nil }
            self = .delay(step)
        case "show":
            guard let on = message["on"] as? NSNumber, CFGetTypeID(on) == CFBooleanGetTypeID() else { return nil }
            self = .show(on.boolValue)
        case "remove":
            self = .remove
        default:
            return nil
        }
    }
}

/// What the phone hears about a subtitle file: the `code` of a `sub` that failed, or a notice.
/// Each has a sentence in the panel (`PanelStringsTests`).
public enum SubtitleNotice {
    public static let tooLarge = "subtitles-too-large"
    /// A part missing, out of order or late, or not base64: the phone may send the file again.
    public static let broken = "subtitles-failed"
    /// Not SubRip, WebVTT or SubStation in any encoding the TV reads, or no cue in it.
    public static let unreadable = "subtitles-unreadable"
    /// The video plays in the site's own player, not the TV's: the file goes to the TV's player.
    public static let noPlayer = "subtitles-no-player"
    /// A delay, Show or Remove with no file from the phone in the player.
    public static let gone = "subtitles-gone"

    public static let all = [tooLarge, broken, unreadable, noPlayer, gone]
}
