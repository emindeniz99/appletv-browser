import BrowserCore
import Foundation
import Testing

@testable import BrowserRemote

/// A subtitle file from the phone (docs/remote.md, Subtitles from the phone): its bytes go as
/// base64 in parts, which the server puts together and checks before the app sees any of it, and
/// the phone moves the delay and turns the file on and off. A malformed message must be refused,
/// a locked session must get nowhere, and the file name of a private tab's film must not leave the
/// TV.
@Suite struct SubtitleCommandTests {
    @Test("Each message the panel sends is understood, the file's name taken from the part")
    func parses() {
        #expect(
            RemoteCommand(["t": "sub", "id": "s1", "seq": 0, "data": "QUJD", "last": true, "name": "Film.tr.srt"])
                == .subtitles(.part(.init(id: "s1", seq: 0, data: "QUJD", last: true), name: "Film.tr.srt")))
        #expect(
            RemoteCommand(["t": "sub", "id": "s1", "seq": 3, "data": "QUJD"])
                == .subtitles(.part(.init(id: "s1", seq: 3, data: "QUJD", last: false), name: nil)))
        for step in SubtitleTransfer.Step.allCases {
            #expect(RemoteCommand(["t": "sub", "op": "delay", "step": step.rawValue]) == .subtitles(.delay(step)))
        }
        #expect(RemoteCommand(["t": "sub", "op": "show", "on": true]) == .subtitles(.show(true)))
        #expect(RemoteCommand(["t": "sub", "op": "show", "on": false]) == .subtitles(.show(false)))
        #expect(RemoteCommand(["t": "sub", "op": "remove"]) == .subtitles(.remove))
    }

    @Test("Malformed messages are refused, and an overlong name is dropped rather than kept")
    func refuses() {
        let bad: [[String: Any]] = [
            ["t": "sub", "seq": 0, "data": "QQ=="],
            ["t": "sub", "id": "has space", "seq": 0, "data": "QQ=="],
            ["t": "sub", "id": "a", "seq": -1, "data": "QQ=="],
            ["t": "sub", "id": "a", "seq": 1.5, "data": "QQ=="],
            ["t": "sub", "id": "a", "seq": true, "data": "QQ=="],
            ["t": "sub", "id": "a", "seq": 0],
            ["t": "sub", "id": "a", "seq": 0, "data": 5],
            ["t": "sub", "op": "delay"],
            ["t": "sub", "op": "delay", "step": "sooner"],
            ["t": "sub", "op": "delay", "by": 1],
            ["t": "sub", "op": "show"],
            ["t": "sub", "op": "show", "on": 1],
            ["t": "sub", "op": "burn"],
            ["t": "sub", "op": "file", "id": "a", "data": "QQ=="],
        ]
        for message in bad { #expect(RemoteCommand(message) == nil, "\(message)") }
        let long = RemoteCommand([
            "t": "sub", "id": "a", "seq": 0, "data": "QQ==", "last": true,
            "name": String(repeating: "x", count: SubtitleTransfer.maxName + 1),
        ])
        #expect(long == .subtitles(.part(.init(id: "a", seq: 0, data: "QQ==", last: true), name: nil)))
    }

    @Test("A locked session can neither send a file nor change the player's subtitles (SessionLocks)")
    func lockedSession() {
        for command: RemoteCommand in [
            .subtitles(.part(.init(id: "a", seq: 0, data: "", last: true), name: nil)),
            .subtitles(.delay(.later)), .subtitles(.show(true)), .subtitles(.remove),
        ] {
            #expect(SessionLocks.gate(command) == nil, "\(command)")
        }
    }

    /// Base64 counts in steps of three bytes, so the server's limit is the 2 MB file's padded
    /// length; the exact byte limit is BrowserCore's, checked once the file is decoded
    /// (`SubtitleFile.read`).
    @Test("The TV's limit is BrowserCore's: a 2 MB file fits in base64, three bytes more do not")
    func limit() {
        #expect(SubtitleTransfer.maxFileBytes == SubtitleFile.maxBytes)
        let fits = Data(count: SubtitleFile.maxBytes).base64EncodedString()
        let over = Data(count: SubtitleFile.maxBytes + 3).base64EncodedString()
        #expect(fits.utf8.count <= SubtitleTransfer.maxBytes)
        #expect(over.utf8.count > SubtitleTransfer.maxBytes)
        var uploads = BookmarkUploads(SubtitleTransfer.uploads)
        let chunk = String(repeating: "A", count: 12_000)
        var outcome = BookmarkUploads.Outcome.waiting
        var seq = 0
        while outcome == .waiting, seq < 400 {
            let part = BookmarkUploads.Part(id: "s", seq: seq, data: chunk, last: false)
            outcome = uploads.receive(part, from: 1, now: Double(seq) / 100)
            seq += 1
        }
        #expect(outcome == .failed(SubtitleNotice.tooLarge), "the phone hears the subtitle code, not the bookmark one")
    }
}

@Suite struct SubtitleStateTests {
    private let tab = UUID()

    private func state(private isPrivate: Bool, subtitle: RemoteState.Media.Subtitle?) -> RemoteState {
        var media = RemoteState.Media(title: "Film", playing: true, time: 10, duration: 100, rate: 1, native: true)
        media.subtitle = subtitle
        return RemoteState.make(
            tabs: [
                .init(
                    id: tab, title: "Film", url: URL(string: "https://film.example/watch"), isPrivate: isPrivate,
                    letter: "F", color: "#33C773", darkInk: false)
            ],
            selected: tab, favorites: [], prompt: nil, media: media)
    }

    @Test("The phone sees the file's name, cues, switch and delay; over a private tab, not its name")
    func privateName() throws {
        let subtitle = RemoteState.Media.Subtitle(name: "Secret.Film.tr.srt", cues: 812, on: true, delay: -1.5)
        #expect(state(private: false, subtitle: subtitle).media?.subtitle == subtitle)
        let hidden = state(private: true, subtitle: subtitle)
        #expect(hidden.media?.subtitle == .init(name: nil, cues: 812, on: true, delay: -1.5))
        let json = String(decoding: try JSONSerialization.data(withJSONObject: hidden.message), as: UTF8.self)
        #expect(!json.contains("Secret"))
    }

    @Test("A new file, the switch or the delay sends a new state at once")
    func clock() {
        var sent = RemoteState.Media(title: "Film", playing: true, time: 10, duration: 100, rate: 1, native: true)
        sent.subtitle = .init(name: "a.srt", cues: 3, on: true, delay: 0)
        var current = sent
        #expect(!MediaClock.needsUpdate(sent: sent, sentAt: 0, current: current, now: 0))
        current.subtitle?.delay = 0.5
        #expect(MediaClock.needsUpdate(sent: sent, sentAt: 0, current: current, now: 0))
        current = sent
        current.subtitle?.on = false
        #expect(MediaClock.needsUpdate(sent: sent, sentAt: 0, current: current, now: 0))
        current.subtitle = nil
        #expect(MediaClock.needsUpdate(sent: sent, sentAt: 0, current: current, now: 0))
    }
}
