//
//  PhoneFilters.swift
//  Browser
//
//  My Filters on the phone (docs/remote.md, My Filters on the phone): the active profile's rules
//  and its lists added by address, answered to the phone that asked, and each change made through
//  `BlocklistLibrary` as Settings > Ad Blocking makes it. The state carries `filters`, a number
//  that changes with what the page shows (the rules, a switch, a conversion that ended, a list
//  fetched), so an open page asks again.
//
//  The phone is not the TV's owner: `trusted-` rules it adds to My Filters wait for the TV's "Allow
//  Trusted Rules?" (`BlocklistLibrary.saveMyFilters(_:fromPhone:)`), as a list added by address
//  does, and while the question is open the phones' commands answer `busy`.
//
//  The diagnostics log gets counts and list ids, never the rules or an address: both may name
//  sites.
//

import BrowserCore
import BrowserRemote
import Foundation

final class PhoneFilters {
    /// Sends a message to one session.
    private let reply: ([String: any Sendable], Int) -> Void

    init(reply: @escaping ([String: any Sendable], Int) -> Void) {
        self.reply = reply
    }

    private var library: BlocklistLibrary { .shared }

    func perform(_ command: FiltersCommand, from client: Int) {
        switch command {
        case .read:
            var message = Self.description(library)
            message["t"] = "filters"
            message["op"] = "get"
            reply(message, client)
        case .part:
            break  // the server puts the parts together
        case .save(let text):
            if let failure = library.saveMyFilters(text, fromPhone: true) {
                notice(failure.code, to: client)
            } else {
                Diagnostics.log(.remote, "A phone saved My Filters (\(library.mine.ruleCount) rules)")
                notice(FiltersNotice.saved, to: client)
            }
        case .enable(let on):
            library.setMyFiltersEnabled(on)
            Diagnostics.log(.remote, "A phone turned My Filters \(on ? "on" : "off")")
        case .addList(let url, let name):
            if let refusal = library.addCustomList(address: url, name: name) {
                notice(FiltersNotice.list(refusal.rawValue), to: client)
            } else {
                notice(FiltersNotice.listAdded, to: client)
            }
        case .setList(let id, let on):
            if let refusal = library.setCustomList(id, enabled: on) {
                notice(FiltersNotice.list(refusal.rawValue), to: client)
            }
        case .removeList(let id):
            if let refusal = library.removeCustomList(id) { notice(FiltersNotice.list(refusal.rawValue), to: client) }
        }
    }

    /// The number the state carries: a hash of what the page shows, without the text itself (its
    /// digest stands for it).
    static func revision() -> Int {
        let library = BlocklistLibrary.shared
        var parts = [
            library.mine.digest, MyFilters.digest(library.mine.text), "\(library.mine.waiting?.count ?? 0)",
            "\(library.mine.isEnabled)", library.mine.applied ?? "-",
            "\(library.isConvertingMyFilters)", library.myFiltersFailure.map { "\($0)" } ?? "-",
            "\(BrowserSettings.shared.blockAds)", library.customFailure.map { "\($0)" } ?? "-",
            ProfileStorage.current.id,
        ]
        for list in library.custom.lists {
            parts.append(
                "\(list.id) \(list.isEnabled) \(list.name) \(library.lastFetch(of: list)?.timeIntervalSince1970 ?? 0)")
        }
        var hash: UInt32 = 2_166_136_261
        for byte in parts.joined(separator: "\n").utf8 { hash = (hash ^ UInt32(byte)) &* 16_777_619 }
        return Int(hash & 0x7FFF_FFFF)
    }

    /// `{"text", "on", "status", "lists": [...]}` (docs/remote.md, My Filters on the phone).
    static func description(_ library: BlocklistLibrary) -> [String: any Sendable] {
        let mine = library.mine
        let status: String
        if library.isConvertingMyFilters {
            status = "converting"
        } else if library.myFiltersFailure != nil {
            status = "failed"
        } else if mine.ruleCount == 0 {
            status = "empty"
        } else if mine.applied == mine.digest {
            status = "ok"
        } else {
            status = "waiting"
        }
        var message: [String: any Sendable] = [
            "text": mine.text, "on": mine.isEnabled, "rules": mine.ruleCount, "status": status,
            "max": MyFilters.maxTextBytes, "maxLists": CustomBlocklists.maxLists,
            "blocking": BrowserSettings.shared.blockAds && ContentBlocker.isSupported,
        ]
        // How many of the rules wait for the TV's "Allow Trusted Rules?" (they do not convert yet).
        if let waiting = mine.waiting { message["waiting"] = waiting.count }
        if let failure = library.myFiltersFailure {
            var entry: [String: any Sendable] = ["code": failure.code]
            switch failure {
            case .badRule(let problem, let more):
                entry["line"] = problem.line
                entry["rule"] = problem.text
                entry["reason"] = problem.reason
                entry["more"] = more
            case .notConverted(let reason):
                entry["reason"] = reason.reason
            case .tooLarge:
                break
            }
            message["failure"] = entry
        }
        message["lists"] = library.custom.lists.map { list -> [String: any Sendable] in
            var entry: [String: any Sendable] = [
                "id": list.id, "name": list.name, "url": list.url.absoluteString, "on": list.isEnabled,
            ]
            if let date = library.lastFetch(of: list) { entry["fetched"] = Int(date.timeIntervalSince1970) }
            if let reason = library.customListProblem(list) { entry["problem"] = reason }
            return entry
        }
        return message
    }

    private func notice(_ code: String, to client: Int) {
        reply(["t": "notice", "code": code, "warn": !FiltersNotice.done.contains(code)], client)
    }
}
