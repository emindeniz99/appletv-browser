//
//  CustomBlocklists.swift
//  BrowserCore
//
//  Filter lists the owner added by their address (docs/engine.md, Lists added by address), per
//  profile (`blocking.customLists` in the profile's suite, `DefaultsBudget.customBlocklists`).
//  Each becomes a `Blocklist` of the `custom` kind, so it is fetched, refreshed, checked and
//  converted on the TV as a catalog list is, with the same failure handling, in a group of its
//  own (`BlocklistGrouping.customGroup`). Its `trusted-` scriptlets run only once the TV asked
//  and the answer, kept with the list (`trustedRules`), was Allow (docs/engine.md, Trusted rules
//  from a list added by address); until then they are dropped (`ScriptletTrust`).
//

import Foundation

/// One list added by address.
public struct CustomBlocklist: Codable, Equatable, Sendable {
    public var url: URL
    public var name: String
    public var isEnabled: Bool
    /// The TV's answer to "Allow Trusted Rules?" for this list in this profile: true for Allow,
    /// false for Don't Allow, nil until it was asked. It stays through the list's updates, whatever
    /// its trusted rules become (owner, 2026-11-12), and goes with the list when it is removed.
    public var trustedRules: Bool?

    public init(url: URL, name: String, isEnabled: Bool = true, trustedRules: Bool? = nil) {
        self.url = url
        self.name = name
        self.isEnabled = isEnabled
        self.trustedRules = trustedRules
    }

    private enum CodingKeys: String, CodingKey {
        case url = "u"
        case name = "n"
        case isEnabled = "on"
        case trustedRules = "t"
    }

    /// What every custom list's id starts with.
    public static let idPrefix = "custom-"

    /// `custom-` and 12 hex digits of the address's digest: the same address in two profiles is
    /// one list on the device, fetched once.
    public var id: String { Self.id(for: url) }

    public static func id(for url: URL) -> String {
        idPrefix + RuleListIdentifier.sha256(Data(url.absoluteString.utf8)).prefix(12)
    }

    /// The list as the block list code sees it: never on by default, and not trusted as a catalog
    /// list is. Whether its trusted rules run is the profile's answer, which its group carries
    /// (`BlocklistGroup.trustedLists`), since the same list is one on the device for every profile.
    public var blocklist: Blocklist {
        Blocklist(id: id, title: name, url: url, kind: .custom, isDefault: false, isTrusted: false)
    }
}

/// One profile's lists added by address, in the order they were added.
public struct CustomBlocklists: Codable, Equatable, Sendable {
    public private(set) var lists: [CustomBlocklist]

    public init(lists: [CustomBlocklist] = []) {
        self.lists = Self.valid(lists)
    }

    public init(from decoder: any Decoder) throws {
        let lists = try decoder.singleValueContainer().decode([CustomBlocklist].self)
        self.init(lists: lists)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(lists)
    }

    /// The key in the profile's suite.
    public static let key = "blocking.customLists"
    /// At most this many lists: each is a fetch and a share of the custom group's 150,000 rules.
    public static let maxLists = 10
    /// The longest address and name.
    public static let maxAddress = 512
    public static let maxName = 60

    /// Why an address was refused. The raw value is the phone's notice after `list-`.
    public enum Refusal: String, Error, Sendable, CaseIterable {
        /// Not an http or https address with a host.
        case address
        /// A user name or password in the address: lists are fetched without credentials, and
        /// one in the address would sit in the profile's settings and its backups.
        case credentials
        /// A name longer than `maxName`, or with control characters.
        case name
        /// The address is already one of this profile's lists, or a catalog's.
        case duplicate
        /// `maxLists` lists already, or the share is full.
        case full
        /// No list of that id.
        case gone
    }

    public var enabledIDs: Set<String> { Set(lists.filter(\.isEnabled).map(\.id)) }

    /// The lists whose trusted rules the TV's answer allowed.
    public var trustedIDs: Set<String> { Set(lists.filter { $0.trustedRules == true }.map(\.id)) }

    /// Keeps the TV's answer about a list's trusted rules.
    public mutating func setTrustedRules(_ allowed: Bool, id: String) -> Refusal? {
        guard let index = lists.firstIndex(where: { $0.id == id }) else { return .gone }
        lists[index].trustedRules = allowed
        return nil
    }

    /// The address the owner typed, checked: trimmed, https (or plain http to the device's own
    /// loopback, `isSecure`), a host, no credentials.
    public static func address(_ text: String) -> Result<URL, Refusal> {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.utf8.count <= maxAddress,
            !trimmed.unicodeScalars.contains(where: { CharacterSet.whitespacesAndNewlines.contains($0) }),
            let components = URLComponents(string: trimmed), let scheme = components.scheme?.lowercased(),
            ["http", "https"].contains(scheme), let host = components.host, !host.isEmpty
        else { return .failure(.address) }
        guard components.user == nil, components.password == nil else { return .failure(.credentials) }
        var clean = components
        clean.scheme = scheme
        clean.host = host.lowercased()
        clean.fragment = nil
        guard let url = clean.url, isSecure(url) else { return .failure(.address) }
        return .success(url)
    }

    /// Whether a list added by address, or a list it includes, may be fetched from `url`: https,
    /// or plain http to the device's own loopback, which never leaves it. A list's rules reach
    /// every page and its trusted scriptlets run as page code, so nobody on the network path may
    /// write them (docs/engine.md, Lists added by address).
    public static func isSecure(_ url: URL) -> Bool {
        switch url.scheme?.lowercased() {
        case "https": true
        case "http": UpdateCheck.isLoopback(url)
        default: false
        }
    }

    /// A name the owner gave, checked: trimmed, one line; empty names the list after its host.
    public static func name(_ text: String, url: URL) -> Result<String, Refusal> {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count <= maxName,
            !trimmed.unicodeScalars.contains(where: { $0.properties.generalCategory == .control })
        else { return .failure(.name) }
        return .success(trimmed.isEmpty ? (url.host() ?? url.absoluteString) : trimmed)
    }

    /// Adds a list, on. `catalog` holds the catalogs' lists: an address one of them has is that
    /// list, which has its own switch.
    public mutating func add(address: String, name: String, catalog: [Blocklist] = []) -> Result<
        CustomBlocklist, Refusal
    > {
        let url: URL
        switch Self.address(address) {
        case .success(let value): url = value
        case .failure(let refusal): return .failure(refusal)
        }
        let title: String
        switch Self.name(name, url: url) {
        case .success(let value): title = value
        case .failure(let refusal): return .failure(refusal)
        }
        let list = CustomBlocklist(url: url, name: title)
        let normalized = url.normalizedForComparison
        guard !lists.contains(where: { $0.id == list.id || $0.url.normalizedForComparison == normalized }),
            !catalog.contains(where: { $0.url.normalizedForComparison == normalized })
        else { return .failure(.duplicate) }
        guard lists.count < Self.maxLists else { return .failure(.full) }
        var next = self
        next.lists.append(list)
        guard next.fits() else { return .failure(.full) }
        self = next
        return .success(list)
    }

    /// Turns a list on or off.
    public mutating func setEnabled(_ on: Bool, id: String) -> Refusal? {
        guard let index = lists.firstIndex(where: { $0.id == id }) else { return .gone }
        lists[index].isEnabled = on
        return nil
    }

    public mutating func remove(id: String) -> Refusal? {
        guard lists.contains(where: { $0.id == id }) else { return .gone }
        lists.removeAll { $0.id == id }
        return nil
    }

    /// Whether the lists fit their share as the app writes them, each measured with an answer
    /// about its trusted rules: answering later must never push the lists past the share, where a
    /// load would drop the last ones (`valid`).
    public func fits(_ share: DefaultsBudget.Share = DefaultsBudget.customBlocklists) -> Bool {
        let answered = lists.map { list in
            var list = list
            list.trustedRules = list.trustedRules ?? false
            return list
        }
        return DefaultsBudget.fits(answered, in: share) && lists.count <= Self.maxLists
    }

    /// The lists a load or a restore keeps: each one whose address and name pass the checks an
    /// add makes, once, while they fit. Nothing else from storage or a file gets in.
    public static func valid(_ lists: [CustomBlocklist]) -> [CustomBlocklist] {
        var kept = CustomBlocklists(validated: [])
        for list in lists {
            guard case .success(let url) = address(list.url.absoluteString), url == list.url,
                case .success(let name) = name(list.name, url: url), name == list.name,
                !kept.lists.contains(where: { $0.id == list.id }), kept.lists.count < maxLists
            else { continue }
            var next = kept
            next.lists.append(list)
            guard next.fits() else { break }
            kept = next
        }
        return kept.lists
    }

    private init(validated: [CustomBlocklist]) {
        lists = validated
    }
}

/// What a profile's suite says about blocking, read together: which catalog lists are on, the
/// lists added by address and My Filters.
public struct ProfileBlocklists: Equatable, Sendable {
    public var choices: BlocklistChoices
    public var custom: CustomBlocklists
    public var mine: MyFilters

    public init(
        choices: BlocklistChoices = BlocklistChoices(), custom: CustomBlocklists = CustomBlocklists(),
        mine: MyFilters = MyFilters()
    ) {
        self.choices = choices
        self.custom = custom
        self.mine = mine
    }

    /// A list added by address is on when it is this profile's and its switch is on; a catalog
    /// list as the choices say.
    public func isEnabled(_ list: Blocklist) -> Bool {
        list.kind == .custom ? custom.enabledIDs.contains(list.id) : choices.isEnabled(list)
    }

    /// The groups this profile's lists make (`BlocklistGrouping`), My Filters' last: its
    /// exceptions are also appended after every other group's rules (`ExceptionTail`). `rules`
    /// gives a list's expected rule count; `mineRules` My Filters' converted count.
    /// A group of lists added by address names those whose trusted rules this profile allowed
    /// (`BlocklistGroup.trustedLists`), so profiles with other answers get other JSON.
    public func groups(from lists: [Blocklist], rules: (Blocklist) -> Int, mineRules: Int = 0) -> [BlocklistGroup] {
        let trusted = custom.trustedIDs
        return BlocklistGrouping.groups(for: lists.filter(isEnabled).map { ($0, rules($0)) }).map { group in
            guard BlocklistGrouping.isCustom(group.name) else { return group }
            var group = group
            group.trustedLists = group.listIDs.filter(trusted.contains)
            return group
        } + [mine.group(estimatedRules: mineRules)].compactMap { $0 }
    }
}
