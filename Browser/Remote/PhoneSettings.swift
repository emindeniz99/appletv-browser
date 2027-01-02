//
//  PhoneSettings.swift
//  Browser
//
//  The Settings page on the phone (docs/remote.md, Settings on the phone): the description of
//  every setting the phone may change (`SettingsDescription`), answered to the phone that asked,
//  one setting changed at a time through the same property the TV's Settings screen binds to, and
//  the search engines, edited through `SearchEngines` as Settings > Search Engines does.
//
//  The state carries `settings`, a number that changes with the description (a value, what is
//  dimmed, the engines, the profile, the TV's language), so an open page asks again. The locks
//  come before this: a locked session never gets here (`SessionLocks`), nor does any phone while
//  the profile waits for its PIN (`PhoneRemote.perform`). Guest gets Guest's settings only, and
//  keeps no engines of its own.
//
//  The diagnostics log gets the setting's id, never a value: a home page is an address.
//

import BrowserCore
import BrowserRemote
import Foundation

final class PhoneSettings {
    /// Sends a message to one session.
    private let reply: ([String: any Sendable], Int) -> Void
    /// Whether the phone typed a profile's PIN (`PhoneProfiles.unlocked`), asking it when not.
    private let unlocked: (String, Int) -> Bool

    init(unlocked: @escaping (String, Int) -> Bool, reply: @escaping ([String: any Sendable], Int) -> Void) {
        self.unlocked = unlocked
        self.reply = reply
    }

    private var settings: BrowserSettings { .shared }
    private var isGuest: Bool { Profiles.shared.isGuest }

    func perform(_ command: SettingsCommand, from client: Int) {
        switch command {
        case .read:
            var message = Self.description(settings, guest: isGuest)
            message["t"] = "set"
            message["op"] = "get"
            reply(message, client)
        case .change(let id, let value):
            let input: SettingsDescription.Value
            switch value {
            case .toggle(let on): input = .toggle(on)
            case .text(let text): input = .text(text)
            }
            // Allowed Websites: loosening it while it is on needs the lock, as on the TV. The
            // phone sends the change again once the PIN is right, and hears it was saved.
            let locked = SettingID(rawValue: id)?.isLocked == true && !isGuest
            if locked,
                let lock = AllowedSitesLock.lockProfile(
                    for: settings, turningOff: input == .toggle(false),
                    changingList: id == SettingID.allowedSites.rawValue),
                !unlocked(lock, client)
            {
                return
            }
            if let code = SettingsDescription.change(id, to: input, settings, guest: isGuest) {
                notice(code, to: client)
            } else {
                Diagnostics.log(.remote, "A phone changed the setting \(id)")
                if locked { notice(SettingsNotice.saved, to: client) }
            }
        case .addEngine(let name, let template, let keyword):
            guard !isGuest else { return notice(SettingsNotice.guest, to: client) }
            switch settings.searchEngines.add(name: name, template: template, keyword: keyword) {
            case .success:
                Diagnostics.log(.remote, "A phone added a search engine (\(settings.searchEngines.customCount) now)")
                notice(SettingsNotice.engineAdded, to: client)
            case .failure(let refusal):
                notice(SettingsNotice.engine(refusal.rawValue), to: client)
            }
        case .editEngine(let id, let name, let template, let keyword):
            guard !isGuest else { return notice(SettingsNotice.guest, to: client) }
            if let refusal = settings.searchEngines.edit(id: id, name: name, template: template, keyword: keyword) {
                notice(SettingsNotice.engine(refusal.rawValue), to: client)
            }
        case .deleteEngine(let id):
            guard !isGuest else { return notice(SettingsNotice.guest, to: client) }
            if let refusal = settings.searchEngines.delete(id: id) {
                notice(SettingsNotice.engine(refusal.rawValue), to: client)
            }
        }
    }

    /// The number the state carries: a hash of the description, which changes with it. It is asked for
    /// twice a second while a phone is connected, and making it holds up every page's animation
    /// (docs/bugs/2027-01-02-phone-tick-rebuilds-settings.md), so it is made again only after something in
    /// it changed: a setting, the block lists, the favorites, a profile, the voices.
    static func revision() -> Int {
        // Which profile's settings and library `.shared` means is not observable.
        if revisionContext !== ProfileContext.current {
            revisionContext = .current
            keptRevision.forget()
        }
        return keptRevision.value
    }
    private static let keptRevision = KeptValue(makeRevision)
    private static weak var revisionContext: ProfileContext?

    private static func makeRevision() -> Int {
        let object = description(.shared, guest: Profiles.shared.isGuest)
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) else { return 0 }
        // FNV-1a, so the number is the same for the same description within a run and across them.
        var hash: UInt32 = 2_166_136_261
        for byte in data { hash = (hash ^ UInt32(byte)) &* 16_777_619 }
        return Int(hash & 0x7FFF_FFFF)
    }

    /// `{"sections": [...], "engines": {...}}` (docs/remote.md, Settings on the phone).
    static func description(_ settings: BrowserSettings, guest: Bool) -> [String: any Sendable] {
        let sections: [[String: any Sendable]] = SettingsDescription.sections(settings, guest: guest).map { section in
            [
                "id": section.id, "title": section.title,
                "items": section.items.map { item in
                    var entry: [String: any Sendable] = [
                        "id": item.id, "kind": item.kind.rawValue, "title": item.title,
                    ]
                    switch item.value {
                    case .toggle(let on): entry["value"] = on
                    case .text(let text): entry["value"] = text
                    }
                    if let about = item.about { entry["about"] = about }
                    if !item.choices.isEmpty {
                        entry["choices"] = item.choices.map {
                            ["v": $0.value, "name": $0.name] as [String: any Sendable]
                        }
                    }
                    if item.hidden { entry["hidden"] = true }
                    // The panel sends a change of these through the PIN's round trip (`act`).
                    if SettingID(rawValue: item.id)?.isLocked == true { entry["locked"] = true }
                    if !item.enabled { entry["enabled"] = false }
                    return entry
                },
            ]
        }
        let engines = settings.searchEngines
        var list: [[String: any Sendable]] = []
        for engine in engines.entries {
            var entry: [String: any Sendable] = ["id": engine.id, "name": engine.name, "builtIn": engine.isBuiltIn]
            if let keyword = engine.keyword { entry["keyword"] = keyword }
            if let template = engine.template { entry["url"] = template }
            list.append(entry)
        }
        let presets: [[String: any Sendable]] = engines.availablePresets.map {
            ["name": $0.name, "url": $0.template, "keyword": $0.keyword]
        }
        return [
            "sections": sections,
            "engines": [
                "list": list, "default": engines.defaultID, "presets": presets, "max": SearchEngines.maxCustom,
                "editable": !guest,
            ] as [String: any Sendable],
        ]
    }

    private func notice(_ code: String, to client: Int) {
        reply(["t": "notice", "code": code, "warn": !SettingsNotice.done.contains(code)], client)
    }
}
