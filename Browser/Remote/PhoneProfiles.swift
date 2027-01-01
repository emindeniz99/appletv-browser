//
//  PhoneProfiles.swift
//  Browser
//
//  Profiles on the phone (docs/remote.md, Profiles on the phone): create, rename, change the
//  picture, delete, and copy one profile into another. Who may do what is BrowserCore's
//  `ProfileManagement`; a copy is `ProfileCopy`, the backup's reading and the restore's plan with
//  no file between, read and written through `ProfileBackupStore` as a restore is.
//
//  - Every action on a profile with a PIN first needs that profile's PIN, typed on the phone's own
//    pad (`unlock`) and checked by `ProfilePIN` with the TV pad's attempt count and waits. The
//    right PIN lets that session act on that profile for five minutes (`ProfileGrants`); a new
//    PIN, a removed one, a switch to a profile with a PIN, Lock After and the TV's sleep end the
//    grants. The phone hears of a PIN only when it acts on the profile (`op: pin`), as it does
//    when it switches to one.
//  - A PIN, Ask at Launch and Lock After stay on the TV. Guest manages nothing.
//  - A copy into the open profile leaves it, writes and opens it again (`ProfileSwitch.reopen`),
//    as a restore does; into another profile it writes while nothing of that profile is open,
//    through a store opened for the copy alone.
//
//  The locks come before this: a session locked to the open profile's PIN never gets here
//  (`SessionLocks`), nor does any phone while the profile waits for its PIN on the TV. The
//  diagnostics log names profiles by their place in the list, never by name.
//

import BrowserCore
import BrowserRemote
import Foundation

final class PhoneProfiles {
    private var grants = ProfileGrants()
    /// Sends a message to one session.
    private let reply: ([String: any Sendable], Int) -> Void

    init(reply: @escaping ([String: any Sendable], Int) -> Void) {
        self.reply = reply
    }

    /// A switch to a profile with a PIN, Lock After or the TV's sleep locked the sessions again.
    func relock() { grants.removeAll() }

    /// The profile's PIN was set, changed or removed on the TV.
    func pinChanged(_ id: String) { grants.forget(profile: id) }

    /// Whether this phone typed profile `id`'s PIN within the grant's time; when it did not, the
    /// phone is asked for it (`op: pin`), and sends its change again once the PIN is right. For a
    /// setting the lock guards (Allowed Websites, `AllowedSitesGate`).
    func unlocked(_ id: String, for client: Int) -> Bool {
        if grants.has(client, id, now: Self.now) { return true }
        askPIN(id, client)
        return false
    }

    private func notice(_ code: String, to client: Int) {
        reply(["t": "notice", "code": code, "warn": !ProfileNotice.done.contains(code)], client)
    }

    private static var now: Double { ProcessInfo.processInfo.systemUptime }

    func perform(_ command: ProfileCommand, from client: Int, in browser: BrowserViewController) {
        guard !ProfileSwitch.isSwitching else { return notice("busy", to: client) }
        let profiles = Profiles.shared
        let action: ProfileManagement.Action
        switch command {
        case .unlock(let id, let pin):
            return unlock(id, pin: pin, from: client)
        case .add: action = .add
        case .edit(let id, _, _, _): action = .edit(id)
        case .delete(let id): action = .delete(id)
        case .preview(let from, let to), .copy(let from, let to, _, _): action = .copy(from: from, to: to)
        }
        switch ProfileManagement.decide(
            action, list: profiles.list, activeID: profiles.activeID, client: client, grants: grants, now: Self.now)
        {
        case .refused(let refusal):
            return notice(refusal.rawValue, to: client)
        case .needsPIN(let id):
            return askPIN(id, client)
        case .allowed:
            break
        }
        switch command {
        case .add(let name, let symbol, let color):
            guard let avatar = Self.avatar(symbol: symbol, color: color) else {
                return notice(ProfileNotice.invalid, to: client)
            }
            switch profiles.add(name: name) {
            case .success(let added):
                profiles.setAvatar(avatar, for: added.id)
                Diagnostics.log(.remote, "A phone added \(ProfileManagement.logName(added.id, in: profiles.list))")
                notice(ProfileNotice.added, to: client)
            case .failure(.limit): notice(ProfileManagement.Refusal.full.rawValue, to: client)
            case .failure(.name(let problem)): notice(Self.code(problem), to: client)
            }
        case .edit(let id, let name, let symbol, let color):
            guard let profile = profiles.list.profile(id) else { return notice("profile-gone", to: client) }
            let avatar = Self.avatar(
                symbol: symbol ?? profile.avatar.symbolName, color: color ?? profile.avatar.colorHex)
            guard let avatar else { return notice(ProfileNotice.invalid, to: client) }
            if let name, let problem = profiles.list.problem(with: name, for: id) {
                return notice(Self.code(problem), to: client)
            }
            if let name { profiles.rename(id, to: name) }
            if avatar != profile.avatar { profiles.setAvatar(avatar, for: id) }
            Diagnostics.log(.remote, "A phone edited \(ProfileManagement.logName(id, in: profiles.list))")
            notice(ProfileNotice.saved, to: client)
        case .delete(let id):
            let place = ProfileManagement.logName(id, in: profiles.list)
            // The active profile is left for the first other one, the default, as on the TV; from here
            // on, not when the task runs.
            let deletion = ProfileActions.delete(id)
            Task { @MainActor [weak self] in
                await deletion.value
                self?.grants.forget(profile: id)
                Diagnostics.log(.remote, "A phone deleted \(place)")
                self?.notice(ProfileNotice.deleted, to: client)
            }
        case .preview(let from, let to):
            saveIfOpen(from, browser)
            let preview = ProfileCopy.preview(
                from: Self.store(from), into: Self.store(to), context: PhoneBackup.restoreContext)
            reply(
                [
                    "t": "prof", "op": "preview", "from": from, "to": to,
                    "sections": BackupSection.allCases.map { section -> [String: any Sendable] in
                        let item = preview[section]
                        return [
                            "id": section.rawValue, "on": section.isOnByDefault,
                            "source": ["count": item?.file.count ?? 0, "parts": item?.file.parts ?? [:]]
                                as [String: any Sendable],
                            "here": ["count": item?.here.count ?? 0, "parts": item?.here.parts ?? [:]]
                                as [String: any Sendable],
                            "merge": item?.merge.fields ?? [:], "replace": item?.replace.fields ?? [:],
                        ]
                    },
                ], client)
        case .copy(let from, let to, let names, let replace):
            let sections = Set(names.compactMap(BackupSection.init(rawValue:)))
            guard sections.count == Set(names).count else { return notice(ProfileNotice.sections, to: client) }
            copy(from: from, to: to, sections: sections, mode: replace ? .replace : .merge, client: client, browser)
        case .unlock:
            break
        }
    }

    // MARK: The PIN

    /// Asks the phone for profile `id`'s PIN, or its pattern with the pattern's length, on the
    /// phone's own pad; `msg` says why it asks again.
    private func askPIN(_ id: String, _ client: Int, msg: String? = nil) {
        var message: [String: any Sendable] = ["t": "prof", "op": "pin", "id": id]
        if let msg { message["msg"] = msg }
        if let lock = ProfilePIN.lock(of: id), lock.kind == .pattern {
            message["kind"] = "pattern"
            message["of"] = lock.length
        }
        reply(message, client)
    }

    /// The PIN of `id` from the phone's pad. The right one lets this session act on the profile;
    /// a wrong one counts as on the TV's pad, and a wait is a wait.
    private func unlock(_ id: String, pin: String, from client: Int) {
        let profiles = Profiles.shared
        guard !profiles.isGuest, id != Profile.guestID else { return notice("guest-profiles", to: client) }
        guard let profile = profiles.list.profile(id) else { return notice("profile-gone", to: client) }
        guard profile.hasPIN else {
            grants.grant(client, id, now: Self.now)
            return reply(["t": "prof", "op": "unlocked", "id": id], client)
        }
        if ProfilePIN.waitRemaining(for: id) != nil {
            return askPIN(id, client, msg: "wait")
        }
        switch ProfilePIN.check(pin, for: id) {
        case .right:
            grants.grant(client, id, now: Self.now)
            Diagnostics.log(.remote, "A phone typed the PIN of \(ProfileManagement.logName(id, in: profiles.list))")
            reply(["t": "prof", "op": "unlocked", "id": id], client)
        case .wrong(let wait):
            askPIN(id, client, msg: wait == nil ? "wrong" : "wait")
        case .waiting:
            askPIN(id, client, msg: "wait")
        }
    }

    // MARK: Copying

    private func copy(
        from: String, to: String, sections: Set<BackupSection>, mode: RestoreMode, client: Int,
        _ browser: BrowserViewController
    ) {
        let route = ProfileCopy.route(from: from, to: to, active: Profiles.shared.activeID)
        if route.savesSourceFirst { saveIfOpen(from, browser) }
        let list = Profiles.shared.list
        let line = "\(ProfileManagement.logName(from, in: list)) into \(ProfileManagement.logName(to, in: list))"
        let sourceName = list.profile(from)?.name ?? ""
        let done = { [weak self] (plan: RestorePlan) in
            Diagnostics.log(.remote, "A phone copied \(line) (\(mode.rawValue)): \(PhoneBackup.logLine(plan))")
            self?.reply(
                [
                    "t": "prof", "op": "copied", "from": from, "to": to, "mode": mode.rawValue,
                    "sections": plan.report.keys.sorted().map { section in
                        ["id": section.rawValue, "report": plan.report[section]?.fields ?? [:]]
                            as [String: any Sendable]
                    },
                ], client)
            self?.notice(ProfileNotice.copied, to: client)
        }
        guard route.reopensTarget else {
            let target = Self.store(to)
            let plan = ProfileCopy.plan(
                from: Self.store(from), into: target, sections: sections, mode: mode,
                context: PhoneBackup.restoreContext)
            ProfileBackup.write(plan, to: target)
            return done(plan)
        }
        // Opening the profile again would close the picker.
        guard let window = SceneDelegate.window, !browser.isChoosingProfile else {
            return notice("busy", to: client)
        }
        let source = Self.store(from)
        Task { @MainActor [weak self] in
            let plan = await ProfileSwitch.reopen(in: window) {
                let target = ProfileBackupStore()
                let plan = ProfileCopy.plan(
                    from: source, into: target, sections: sections, mode: mode, context: PhoneBackup.restoreContext)
                ProfileBackup.write(plan, to: target)
                return plan
            }
            guard let plan else {
                // A switch was running; nothing was written.
                self?.notice("busy", to: client)
                return
            }
            done(plan)
            (window.rootViewController as? BrowserViewController)?.toast.show(
                String(localized: "Copied from \(sourceName)", comment: "Toast after a profile copy from the phone"))
        }
    }

    /// The open profile's tabs and library saved, so a copy or preview reads what the TV shows.
    private func saveIfOpen(_ id: String, _ browser: BrowserViewController) {
        guard id == Profiles.shared.activeID else { return }
        browser.tabManager.saveSession()
        LibraryStore.shared.saveNow()
    }

    /// The places of profile `id`: the open profile's own, or, for another, a store opened for this
    /// copy alone and closed with it.
    private static func store(_ id: String) -> ProfileBackupStore {
        id == ProfileContext.current.id ? ProfileBackupStore() : ProfileBackupStore(context: .detached(id))
    }

    // MARK: Pictures and names

    /// The TV's own picture for an SF Symbols name and a colour, or nil for one it does not offer.
    private static func avatar(symbol: String, color: String) -> ProfileAvatar? {
        guard let symbolIndex = ProfileAvatar.symbols.firstIndex(of: symbol),
            let colorIndex = ProfileAvatar.colors.firstIndex(where: { $0.caseInsensitiveCompare(color) == .orderedSame }
            )
        else { return nil }
        return ProfileAvatar(symbol: symbolIndex, color: colorIndex)
    }

    private static func code(_ problem: ProfileList.NameProblem) -> String {
        switch problem {
        case .empty: ProfileNotice.nameEmpty
        case .taken: ProfileNotice.nameTaken
        }
    }
}
