//
//  PhoneDiagnostics.swift
//  Browser
//
//  Diagnostics on the phone (docs/remote.md, Diagnostics on the phone): the TV's diagnostics log,
//  read for one phone, sorted into kinds and with the unexpected ends marked, and Clear Log as
//  Settings > Advanced has it.
//
//  The log is device-wide; what a phone may see of it is BrowserCore's (`DiagnosticsReader`): the
//  addresses of its active profile's lines only, none in Guest, and none from lines older than the
//  profile tags while any profile has a PIN. The log goes to the phone that asked, never in the
//  broadcast state, in parts (`partLength`), as a backup does. A session locked to a PIN never gets
//  here (`SessionLocks`), nor does any phone while the profile waits for its PIN (`PhoneRemote`).
//

import BrowserCore
import BrowserRemote
import Foundation

final class PhoneDiagnostics {
    /// Characters per message to the phone: the log is at most 256 KB, so a few parts.
    static let partLength = 64 * 1024

    private let reply: ([String: any Sendable], Int) -> Void

    init(reply: @escaping ([String: any Sendable], Int) -> Void) {
        self.reply = reply
    }

    func perform(_ command: DiagnosticsCommand, from client: Int) {
        switch command {
        case .get(let id):
            let viewer = Self.viewer
            Task {
                let text = await Diagnostics.read()
                send(DiagnosticsReader.entries(text, for: viewer), id: id, to: client)
            }
        case .clear:
            // Guest reads the log without addresses, but what the profiles left in it is theirs.
            guard !Profiles.shared.isGuest else {
                return reply(["t": "notice", "code": DiagnosticsNotice.guest, "warn": true], client)
            }
            Task {
                await Diagnostics.clear()
                Diagnostics.log(.remote, "A phone cleared the log")
                reply(["t": "notice", "code": DiagnosticsNotice.cleared, "warn": false], client)
            }
        }
    }

    /// Who the phone is: the active profile, by its place, and whether any profile has a PIN.
    private static var viewer: DiagnosticsReader.Viewer {
        let profiles = Profiles.shared
        return DiagnosticsReader.Viewer(
            place: profiles.number(of: profiles.activeID), isGuest: profiles.isGuest,
            anyPIN: profiles.list.profiles.contains(where: \.hasPIN))
    }

    private func send(_ entries: [DiagnosticsEntry], id: String, to client: Int) {
        let items: [[String: Any]] = entries.map { entry in
            var item: [String: Any] = ["l": entry.line, "k": entry.kind.rawValue]
            if entry.isUnexpectedEnd {
                item["u"] = true
                if let build = entry.build { item["b"] = build }
            }
            return item
        }
        let data = (try? JSONSerialization.data(withJSONObject: ["entries": items])) ?? Data("{\"entries\":[]}".utf8)
        let text = String(decoding: data, as: UTF8.self)
        var parts: [String] = []
        var start = text.startIndex
        repeat {
            let end = text.index(start, offsetBy: Self.partLength, limitedBy: text.endIndex) ?? text.endIndex
            parts.append(String(text[start..<end]))
            start = end
        } while start < text.endIndex
        reply(
            [
                "t": "diag", "op": "ready", "id": id, "build": SettingsView.version, "parts": parts.count,
                "lines": entries.count,
            ], client)
        for (seq, part) in parts.enumerated() {
            reply(
                ["t": "diag", "op": "part", "id": id, "seq": seq, "data": part, "last": seq == parts.count - 1], client)
        }
    }
}
