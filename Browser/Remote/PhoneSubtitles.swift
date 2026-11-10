//
//  PhoneSubtitles.swift
//  Browser
//
//  A subtitle file from the phone for the video in the native player (docs/remote.md, Subtitles
//  from the phone), and the phone's Subtitle Delay, Show and Remove for it. The server has put
//  the file's parts together and decoded the base64 (`SubtitleTransfer`); here its bytes are read
//  (`SubtitleFile`: the encoding, then SubRip, WebVTT or SubStation), the cues go to the player as
//  its own track, shown at once, and the player remembers the file for that video
//  (`RememberedSubtitles`). Guest's tabs are private, so its files stay in memory. The locks come
//  before this: a locked session never gets here (`SessionLocks`), nor does any phone while the
//  profile waits for its PIN (`PhoneRemote.perform`).
//
//  A video in the site's own player gets no file: a `<track>` added to it shows only where the
//  site's player draws the video's tracks, and many draw their own captions or hide the tracks, so
//  the phone hears why and the TV suggests Play Video (docs/engine.md).
//
//  The diagnostics log gets the format, the encoding and the cue count: never the file's name,
//  which names the film.
//

import BrowserCore
import BrowserRemote
import Foundation

final class PhoneSubtitles {
    /// Sends a message to one session.
    private let reply: ([String: any Sendable], Int) -> Void

    init(reply: @escaping ([String: any Sendable], Int) -> Void) {
        self.reply = reply
    }

    /// A file, or a change to the phone's file; returns the notice for the phone, if any.
    func perform(_ transfer: SubtitleTransfer, from client: Int, in browser: BrowserViewController) -> String? {
        let player = browser.nativePlayer
        switch transfer {
        case .part:
            return nil  // the server puts the parts together
        case .file(let id, let name, let data):
            guard let player else {
                Diagnostics.log(.remote, "A phone sent subtitles with no native player open")
                browser.toast.show(
                    String(localized: "To add subtitles from the phone, play the video with Play Video."),
                    duration: 4)
                return failed(id, SubtitleNotice.noPlayer, to: client)
            }
            switch SubtitleFile.read(data) {
            case .failure(.tooLarge):
                return failed(id, SubtitleNotice.tooLarge, to: client)
            case .failure(.unreadable):
                Diagnostics.log(.remote, "A phone sent a subtitle file that could not be read (\(data.count) bytes)")
                return failed(id, SubtitleNotice.unreadable, to: client)
            case .success(let parsed):
                let entry = SubtitleFile.Entry(
                    name: SubtitleFile.displayName(name) ?? String(localized: "Subtitles"), cues: parsed.cues)
                player.addPhoneSubtitles(entry)
                Diagnostics.log(
                    .video,
                    "Subtitles from a phone: \(parsed.format.rawValue), \(parsed.encoding.rawValue), "
                        + "\(parsed.cues.count) cues")
                reply(["t": "sub", "op": "added", "id": id, "cues": parsed.cues.count, "name": entry.name], client)
                return nil
            }
        case .delay(let step):
            guard let player, player.hasSubtitles else { return SubtitleNotice.gone }
            switch step {
            case .earlier: player.changeSubtitleDelay(bySteps: -1)
            case .later: player.changeSubtitleDelay(bySteps: 1)
            case .reset: player.changeSubtitleDelay(to: 0)
            }
            return nil
        case .show(let on):
            return player?.showPhoneSubtitles(on) == true ? nil : SubtitleNotice.gone
        case .remove:
            return player?.removePhoneSubtitles() == true ? nil : SubtitleNotice.gone
        }
    }

    /// The phone's file as the state shows it, while the native player has one.
    static func state(of player: NativeVideoPlayer?) -> RemoteState.Media.Subtitle? {
        guard let player, let file = player.phoneSubtitles else { return nil }
        return RemoteState.Media.Subtitle(
            name: file.name, cues: file.cues, on: file.isShown, delay: player.currentSubtitleDelay)
    }

    private func failed(_ id: String, _ code: String, to client: Int) -> String? {
        reply(["t": "sub", "op": "failed", "id": id, "code": code], client)
        return nil
    }
}
