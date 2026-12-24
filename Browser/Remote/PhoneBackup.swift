//
//  PhoneBackup.swift
//  Browser
//
//  Back Up and Restore from the phone (docs/remote.md, Backup and Restore): the active profile
//  backed up to a file the phone saves, and a file from the phone restored into it. What goes in,
//  what comes back and every check on the way are BrowserCore's (`ProfileBackup`); this reads and
//  writes the profile through `ProfileBackupStore` and talks to the phone.
//
//  - Info: per section, what it holds now (counts and bytes), for the Back Up sheet's switches.
//  - Make: a file of the chosen sections, cut to `ProfileBackup.maxFileBytes`, sent to that phone
//    only in parts (`ready`, then `part` messages), as the bookmark export reaches it.
//  - A file from the phone (the server put its parts together): read and checked, and a preview
//    of what Merge and Replace would do sent back, changing nothing.
//  - Apply: the profile is left, written and opened again (`ProfileSwitch.reopen`), and the TV
//    says so. The preview waits ten minutes, one per session and two in all, and goes when its
//    session ends or a profile switch comes (`PendingPreviews`).
//
//  Guest keeps nothing to back up. The locks come before this: a locked session never gets here
//  (`SessionLocks`), nor does any phone while the profile waits for its PIN (`PhoneRemote`). The
//  diagnostics log gets sections and counts, never an address, a title or a setting's value.
//

import BrowserCore
import BrowserRemote
import Foundation

final class PhoneBackup {
    /// How long a preview waits for Restore, in seconds.
    static let previewLifetime = 600.0
    /// Characters of the file per message to the phone; a message to the phone has no 16 KB limit,
    /// but a few hundred KB each keeps every message small next to the panel's own bundle.
    static let partLength = 256 * 1024

    private var pending = PendingPreviews<BackupFile>(lifetime: PhoneBackup.previewLifetime)
    /// Sends a message to one session.
    private let reply: ([String: any Sendable], Int) -> Void

    init(reply: @escaping ([String: any Sendable], Int) -> Void) {
        self.reply = reply
    }

    /// Another profile is active: a preview was counted against the other one.
    func profileChanged() {
        pending.removeAll()
    }

    /// The session ended: its preview goes with it.
    func sessionEnded(_ client: Int) {
        pending.drop(session: client)
    }

    func transfer(_ transfer: BackupTransfer, from client: Int, in browser: BrowserViewController) {
        let now = ProcessInfo.processInfo.systemUptime
        guard !Profiles.shared.isGuest else {
            switch transfer {
            case .file(let id, _), .apply(let id, _, _): return failed(id, BackupNotice.guest, to: client)
            default: return reply(["t": "notice", "code": BackupNotice.guest, "warn": true], client)
            }
        }
        switch transfer {
        case .info:
            browser.tabManager.saveSession()
            LibraryStore.shared.saveNow()
            let contents = ProfileBackup.contents(of: ProfileBackupStore(), sections: Set(BackupSection.allCases))
            let summary = ProfileBackup.summary(of: contents)
            reply(
                [
                    "t": "backup", "op": "info", "maxBytes": ProfileBackup.maxFileBytes,
                    "sections": BackupSection.allCases.map { section -> [String: any Sendable] in
                        let item = summary[section] ?? SectionSummary(count: 0, bytes: 0, parts: [:])
                        return [
                            "id": section.rawValue, "count": item.count, "bytes": item.bytes, "parts": item.parts,
                            "on": section.isOnByDefault,
                        ]
                    },
                ], client)
        case .make(let id, let names):
            make(id: id, sections: Set(names.compactMap(BackupSection.init(rawValue:))), for: client, in: browser)
        case .part:
            break  // the server puts the parts together
        case .file(let id, let text):
            pending.drop(session: client)
            switch ProfileBackup.decode(Data(text.utf8)) {
            case .failure(let problem):
                Diagnostics.log(
                    .remote, "A phone sent a file that is not a backup this build reads: \(problem.rawValue)")
                failed(id, problem.rawValue, to: client)
            case .success(let file):
                pending.put(file, id: id, for: client, now: now)
                let current = ProfileBackup.contents(of: ProfileBackupStore(), sections: file.sections.sections)
                let preview = ProfileBackup.preview(file.sections, current: current, context: Self.fileContext)
                Diagnostics.log(
                    .remote, "A phone sent a backup with \(file.sections.sections.sorted().map(\.rawValue))")
                reply(Self.previewMessage(id: id, file: file, preview), client)
            }
        case .apply(let id, let names, let replace):
            // Opening the profile again would close the picker.
            guard let window = SceneDelegate.window, !browser.isChoosingProfile else {
                return failed(id, "busy", to: client)
            }
            guard let file = pending.take(id, for: client, now: now) else {
                return failed(id, BackupNotice.gone, to: client)
            }
            let sections = Set(names.compactMap(BackupSection.init(rawValue:))).intersection(
                file.sections.sections)
            let mode: RestoreMode = replace ? .replace : .merge
            Task { @MainActor [weak self, reply] in
                let plan = await ProfileSwitch.reopen(in: window) {
                    let store = ProfileBackupStore()
                    let current = ProfileBackup.contents(of: store, sections: sections)
                    let plan = ProfileBackup.plan(
                        file.sections, current: current, sections: sections, mode: mode,
                        context: Self.fileContext)
                    ProfileBackup.write(plan, to: store)
                    return plan
                }
                guard let plan else {
                    // A switch was running; nothing was written.
                    self?.pending.put(file, id: id, for: client, now: ProcessInfo.processInfo.systemUptime)
                    return reply(["t": "restore", "op": "failed", "id": id, "code": "busy"], client)
                }
                Diagnostics.log(.remote, "Restored a backup from a phone (\(mode.rawValue)): \(Self.logLine(plan))")
                reply(
                    [
                        "t": "restore", "op": "done", "id": id, "mode": mode.rawValue,
                        "sections": plan.report.keys.sorted().map { section in
                            ["id": section.rawValue, "report": plan.report[section]?.fields ?? [:]]
                                as [String: any Sendable]
                        },
                    ], client)
                (window.rootViewController as? BrowserViewController)?.toast.show(
                    String(localized: "Restored from a backup", comment: "Toast after a restore from the phone"))
            }
        case .cancel(let id):
            pending.cancel(id, for: client)
        }
    }

    /// What the restore checks a file against: this build's block lists. A copy between profiles
    /// checks against the same (`PhoneProfiles`).
    static var restoreContext: RestoreContext {
        RestoreContext(blockLists: Set(BlocklistLibrary.shared.lists.map(\.id)))
    }

    /// A file from the phone: also, My Filters' new trusted rules wait for the TV's question
    /// (`RestoreContext.trustedRule`), as a save of My Filters from the phone does.
    private static var fileContext: RestoreContext {
        var context = restoreContext
        context.trustedRule = BlocklistLibrary.callsTrustedScriptlet
        return context
    }

    /// The file, made and sent in parts after a `ready` message that names it.
    private func make(id: String, sections: Set<BackupSection>, for client: Int, in browser: BrowserViewController) {
        guard !sections.isEmpty else { return failed(id, BackupNotice.empty, to: client, kind: "backup") }
        browser.tabManager.saveSession()
        LibraryStore.shared.saveNow()
        let contents = ProfileBackup.contents(of: ProfileBackupStore(), sections: sections)
        let profile = Profiles.shared.active
        let info = BackupProfileInfo(
            name: profile?.name ?? Profiles.defaultName, symbol: profile?.avatar.symbolName,
            color: profile?.avatar.colorHex)
        let now = Date()
        let encode = { (sections: BackupContents) in
            ProfileBackup.encode(
                BackupFile(build: AppInfo.buildID ?? "", created: now, profile: info, sections: sections))
        }
        let (fitted, left) = ProfileBackup.fitted(contents, encode: encode)
        let data = encode(fitted)
        guard data.count <= ProfileBackup.maxFileBytes else {
            return failed(id, BackupNotice.backupTooLarge, to: client, kind: "backup")
        }
        // Cut between Unicode scalars, so each part is valid text; the phone joins them as they came.
        let scalars = String(decoding: data, as: UTF8.self).unicodeScalars
        var parts: [String] = []
        var start = scalars.startIndex
        while start < scalars.endIndex {
            let end = scalars.index(start, offsetBy: Self.partLength, limitedBy: scalars.endIndex) ?? scalars.endIndex
            parts.append(String(scalars[start..<end]))
            start = end
        }
        Diagnostics.log(
            .remote,
            "Backed up \(sections.sorted().map(\.rawValue)) for a phone: \(data.count) bytes, \(parts.count) parts"
                + (left.isEmpty ? "" : ", \(left.addOns.count) add-ons and \(left.history) pages left out"))
        reply(
            [
                "t": "backup", "op": "ready", "id": id, "name": ProfileBackup.fileName(profile: info.name, date: now),
                "bytes": data.count, "parts": parts.count, "sections": sections.sorted().map(\.rawValue),
                "left": ["addOns": left.addOns, "history": left.history] as [String: any Sendable],
            ], client)
        let reply = reply
        Task { @MainActor in
            for (seq, part) in parts.enumerated() {
                reply(
                    ["t": "backup", "op": "part", "id": id, "seq": seq, "data": part, "last": seq == parts.count - 1],
                    client)
                await Task.yield()
            }
        }
    }

    private func failed(_ id: String, _ code: String, to client: Int, kind: String = "restore") {
        reply(["t": kind, "op": "failed", "id": id, "code": code], client)
    }

    private static func previewMessage(id: String, file: BackupFile, _ preview: [BackupSection: SectionPreview])
        -> [String: any Sendable]
    {
        [
            "t": "restore", "op": "preview", "id": id,
            "file": [
                "build": file.build, "created": file.created,
                "profile": [
                    "name": String(file.profile.name.prefix(40)), "symbol": file.profile.symbol ?? "",
                    "color": file.profile.color ?? "",
                ] as [String: any Sendable],
            ] as [String: any Sendable],
            "sections": preview.sorted { $0.key < $1.key }.map { section, item -> [String: any Sendable] in
                [
                    "id": section.rawValue,
                    "file": ["count": item.file.count, "parts": item.file.parts] as [String: any Sendable],
                    "here": ["count": item.here.count, "parts": item.here.parts] as [String: any Sendable],
                    "merge": item.merge.fields,
                    "replace": item.replace.fields,
                ]
            },
        ]
    }

    /// Sections and counts only.
    static func logLine(_ plan: RestorePlan) -> String {
        plan.report.keys.sorted().map { section in
            let fields = plan.report[section]?.fields ?? [:]
            return "\(section.rawValue) "
                + fields.keys.sorted().map { "\($0) \(fields[$0] ?? 0)" }.joined(separator: ", ")
        }.joined(separator: "; ")
    }
}
