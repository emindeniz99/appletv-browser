//
//  SearchEngines.swift
//  BrowserCore
//
//  The search engines a profile has (docs/engine.md, Search engines and keywords): the built-in
//  ones (`SearchEngine`) and the user's own, a name and an address with `%s` where the words go.
//  Any of them can be the default, and each may have a keyword: `yt cats` in the address bar
//  searches the engine whose keyword is `yt` for "cats". The built-in engines come with keywords
//  the user can change or clear.
//
//  What is stored (`records`) is only what differs from the built-in list: the user's engines,
//  and a built-in engine's keyword when it was changed. It lives in the profile's defaults within
//  `DefaultsBudget.searchEngines`; the default engine's id stays under the old Search Engine key,
//  so a built-in one is still its `SearchEngine` raw value.
//

import Foundation

/// An engine the address bar can search: a built-in one or the user's own.
public protocol WebSearch: Sendable {
    var name: String { get }
    /// The results page for `query`.
    func searchURL(for query: String) -> URL
    /// The engine's suggestion endpoint for `query`, or nil when it has none.
    func suggestionURL(for query: String) -> URL?
}

extension WebSearch {
    /// Whether the engine has a suggestion endpoint at all; Settings says so when it has none.
    public var offersSuggestions: Bool { suggestionURL(for: "a") != nil }
}

extension SearchEngine: WebSearch {
    /// The keyword a built-in engine has until the user changes it: short, and none of them a
    /// word one would search for alone.
    public var defaultKeyword: String {
        switch self {
        case .google: "g"
        case .duckDuckGo: "ddg"
        case .bing: "b"
        case .brave: "br"
        case .ecosia: "eco"
        case .yahoo: "y"
        case .startpage: "sp"
        }
    }
}

/// One engine as the user sees it: its id (a built-in raw value, or `custom-` and 8 hex digits),
/// name, keyword and where its searches go.
public struct SearchEngineEntry: WebSearch, Hashable, Identifiable, Sendable {
    public enum Source: Hashable, Sendable {
        case builtIn(SearchEngine)
        /// An address with exactly one `%s` (`SearchTemplate`).
        case custom(template: String)
    }

    public let id: String
    public let name: String
    /// Lowercased; nil when the engine has none.
    public let keyword: String?
    public let source: Source

    public init(id: String, name: String, keyword: String?, source: Source) {
        self.id = id
        self.name = name
        self.keyword = keyword
        self.source = source
    }

    public var isBuiltIn: Bool {
        if case .builtIn = source { return true }
        return false
    }

    /// The custom engine's address, with `%s`; nil for a built-in one.
    public var template: String? {
        if case .custom(let template) = source { return template }
        return nil
    }

    public func searchURL(for query: String) -> URL {
        switch source {
        case .builtIn(let engine):
            return engine.searchURL(for: query)
        case .custom(let template):
            let q = query.addingPercentEncoding(withAllowedCharacters: .browserQueryAllowed) ?? query
            return URL(string: template.replacingOccurrences(of: SearchTemplate.placeholder, with: q))
                ?? SearchEngine.default.searchURL(for: query)
        }
    }

    /// Only the built-in engines have suggestions: a custom address says nothing about one.
    public func suggestionURL(for query: String) -> URL? {
        if case .builtIn(let engine) = source { return engine.suggestionURL(for: query) }
        return nil
    }
}

/// A custom engine's address: `http` or `https`, exactly one `%s` outside the host, no user name
/// or password in it.
public enum SearchTemplate {
    public static let placeholder = "%s"
    /// Longest address kept, so the longest record stays within the share's item limit.
    public static let maxLength = 300

    /// Why `template` is refused, or nil when it can be kept as it is (trimmed).
    public static func refusal(_ template: String) -> SearchEngines.Refusal? {
        let text = template.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= maxLength,
            text.unicodeScalars.allSatisfy({ !CharacterSet.whitespacesAndNewlines.contains($0) && $0.value >= 32 })
        else { return .address }
        guard text.components(separatedBy: placeholder).count == 2 else { return .placeholder }
        guard let url = URL(string: text.replacingOccurrences(of: placeholder, with: "test")) else { return .address }
        guard let scheme = url.scheme?.lowercased() else { return .scheme }
        guard scheme == "http" || scheme == "https" else { return .scheme }
        guard url.user == nil, url.password == nil else { return .credentials }
        guard let host = url.host(), !host.isEmpty else { return .address }
        // The words go in the path or the query, never in the host they would choose.
        let afterScheme = text[text.index(text.startIndex, offsetBy: scheme.count + 1)...].drop { $0 == "/" }
        let authority = afterScheme.prefix { !"/?#".contains($0) }
        guard !authority.contains(placeholder) else { return .address }
        return nil
    }
}

/// A keyword: what goes before the words, compared without case.
public enum SearchKeyword {
    public static let maxLength = 24
    private static let marks = Set(".-_!@".unicodeScalars)

    /// The keyword as it is kept (lowercased), nil for an empty one (no keyword), or `.keyword`
    /// for one that could not be told apart from an address or the words: letters, digits and
    /// `. - _ ! @` only, at most `maxLength`.
    public static func normalized(_ text: String) -> Result<String?, SearchEngines.Refusal> {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed.isEmpty { return .success(nil) }
        guard trimmed.count <= maxLength,
            trimmed.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) || marks.contains($0) })
        else { return .failure(.keyword) }
        return .success(trimmed)
    }
}

/// What the profile stores for its engines, one record each, one-letter keys.
public struct SearchEngineRecord: Codable, Equatable, Sendable {
    /// A built-in raw value, or a custom engine's id.
    public var id: String
    /// A custom engine's name and address; nil for a built-in one.
    public var name: String?
    public var template: String?
    /// The keyword; for a built-in engine "" is none, and no record at all its default.
    public var keyword: String?

    enum CodingKeys: String, CodingKey {
        case id = "i"
        case name = "n"
        case template = "u"
        case keyword = "k"
    }

    public init(id: String, name: String? = nil, template: String? = nil, keyword: String? = nil) {
        self.id = id
        self.name = name
        self.template = template
        self.keyword = keyword
    }
}

/// A profile's engines and which one is the default.
public struct SearchEngines: Equatable, Sendable {
    /// Why an edit was refused; the phone hears it as a notice (`engine-<raw value>`).
    public enum Refusal: String, Error, Sendable, CaseIterable {
        /// The name is empty or longer than `maxName`.
        case name
        /// The address is not `http` or `https`.
        case scheme
        /// The address has no `%s`, or more than one.
        case placeholder
        /// The address carries a user name or password.
        case credentials
        /// The address does not parse, is too long, or puts `%s` in the host.
        case address
        /// The keyword has characters a keyword may not (`SearchKeyword`).
        case keyword
        /// Another engine has the keyword.
        case keywordTaken = "keyword-taken"
        /// `maxCustom` engines, or the share of the defaults budget, is used up.
        case full
        /// No engine has the id (any more).
        case gone
        /// A built-in engine keeps its name and address, and cannot be deleted.
        case builtIn = "built-in"
    }

    /// One press adds a well-known engine (Settings > Search Engines, and the phone).
    public struct Preset: Sendable, Equatable {
        public let name: String
        public let template: String
        public let keyword: String
    }

    public static let presets = [
        Preset(name: "YouTube", template: "https://www.youtube.com/results?search_query=%s", keyword: "yt"),
        Preset(name: "Wikipedia", template: "https://en.wikipedia.org/w/index.php?search=%s", keyword: "w"),
        Preset(name: "IMDb", template: "https://www.imdb.com/find/?q=%s", keyword: "imdb"),
        Preset(name: "Vimeo", template: "https://vimeo.com/search?q=%s", keyword: "vimeo"),
    ]

    public static let maxCustom = 20
    public static let maxName = 40
    static let customPrefix = "custom-"

    /// The default engine's id: a built-in raw value or a custom id.
    public var defaultID: String
    public private(set) var records: [SearchEngineRecord]

    public init(defaultID: String = SearchEngine.default.rawValue, records: [SearchEngineRecord] = []) {
        self.defaultID = defaultID
        self.records = records
    }

    /// What the profile stored: records that no longer read (another build's, a hand edit) are
    /// left out, and a default whose engine is gone becomes Google.
    public init(defaultID: String?, stored: Data?) {
        let decoded = stored.flatMap { try? JSONDecoder().decode([SearchEngineRecord].self, from: $0) } ?? []
        var kept: [SearchEngineRecord] = []
        var keywords = Set<String>()
        for record in decoded {
            let keyword = record.keyword.flatMap { try? SearchKeyword.normalized($0).get() }
            if let keyword, keywords.contains(keyword) { continue }
            if SearchEngine(rawValue: record.id) != nil {
                guard record.name == nil, record.template == nil, kept.allSatisfy({ $0.id != record.id }) else {
                    continue
                }
                kept.append(SearchEngineRecord(id: record.id, keyword: keyword ?? ""))
            } else {
                guard record.id.hasPrefix(Self.customPrefix), kept.allSatisfy({ $0.id != record.id }),
                    let name = record.name.flatMap(Self.cleanName), let template = record.template,
                    SearchTemplate.refusal(template) == nil
                else { continue }
                kept.append(
                    SearchEngineRecord(
                        id: record.id, name: name,
                        template: template.trimmingCharacters(in: .whitespacesAndNewlines), keyword: keyword))
            }
            if let keyword { keywords.insert(keyword) }
        }
        self.records = kept
        self.defaultID = defaultID ?? SearchEngine.default.rawValue
        if entry(id: self.defaultID) == nil { self.defaultID = SearchEngine.default.rawValue }
    }

    /// The records as the profile stores them.
    public var encoded: Data? { try? JSONEncoder().encode(records) }

    // MARK: Reading

    /// Every engine: the built-in ones in their order, then the user's in the order added.
    public var entries: [SearchEngineEntry] {
        SearchEngine.allCases.map(builtIn) + records.filter { SearchEngine(rawValue: $0.id) == nil }.compactMap(custom)
    }

    public func entry(id: String) -> SearchEngineEntry? {
        if let engine = SearchEngine(rawValue: id) { return builtIn(engine) }
        return records.first { $0.id == id }.flatMap(custom)
    }

    /// The engine the address bar searches.
    public var defaultEngine: SearchEngineEntry {
        entry(id: defaultID) ?? builtIn(.default)
    }

    public var customCount: Int { records.count(where: { SearchEngine(rawValue: $0.id) == nil }) }

    /// The presets not added yet: none of the user's engines has the preset's address.
    public var availablePresets: [Preset] {
        let templates = Set(entries.compactMap(\.template))
        return Self.presets.filter { !templates.contains($0.template) }
    }

    /// `<keyword> <words>`: the engine with that keyword and the words, which keep their case. A
    /// keyword alone, or followed only by spaces, is not one: it is searched or opened as typed.
    public func keywordSearch(_ input: String) -> (engine: SearchEngineEntry, words: String)? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let space = text.firstIndex(where: \.isWhitespace) else { return nil }
        let first = text[..<space].lowercased()
        let words = text[space...].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty, let engine = entries.first(where: { $0.keyword == first }) else { return nil }
        return (engine, words)
    }

    private func builtIn(_ engine: SearchEngine) -> SearchEngineEntry {
        let stored = records.first { $0.id == engine.rawValue }?.keyword
        let keyword = stored.map { $0.isEmpty ? nil : $0 } ?? engine.defaultKeyword
        return SearchEngineEntry(id: engine.rawValue, name: engine.name, keyword: keyword, source: .builtIn(engine))
    }

    private func custom(_ record: SearchEngineRecord) -> SearchEngineEntry? {
        guard let name = record.name, let template = record.template else { return nil }
        return SearchEngineEntry(
            id: record.id, name: name, keyword: record.keyword.flatMap { $0.isEmpty ? nil : $0 },
            source: .custom(template: template))
    }

    // MARK: Editing

    /// Adds an engine of the user's; its id is returned. Refused past `maxCustom`, past the share,
    /// or for a name, address or keyword that cannot be kept.
    @discardableResult
    public mutating func add(name: String, template: String, keyword: String, id: String? = nil) -> Result<
        String, Refusal
    > {
        guard customCount < Self.maxCustom else { return .failure(.full) }
        let newID = id ?? Self.newID(avoiding: Set(records.map(\.id)))
        let record: SearchEngineRecord
        switch checked(id: newID, name: name, template: template, keyword: keyword) {
        case .success(let made): record = made
        case .failure(let refusal): return .failure(refusal)
        }
        return commit(records + [record]).map { newID }
    }

    /// A custom engine's new name, address or keyword; a built-in engine's keyword only (`name`
    /// and `template` nil). Nil keeps what the engine has, so the phone sends only what it changed.
    public mutating func edit(id: String, name: String?, template: String?, keyword: String?) -> Refusal? {
        if let engine = SearchEngine(rawValue: id) {
            guard name == nil, template == nil else { return .builtIn }
            guard let keyword else { return nil }
            let normalized: String?
            switch SearchKeyword.normalized(keyword) {
            case .success(let value): normalized = value
            case .failure(let refusal): return refusal
            }
            if let normalized, isTaken(normalized, except: id) { return .keywordTaken }
            var next = records.filter { $0.id != id }
            if normalized != engine.defaultKeyword {
                next.append(SearchEngineRecord(id: id, keyword: normalized ?? ""))
            }
            return commit(next).failure
        }
        guard let index = records.firstIndex(where: { $0.id == id }),
            let name = name ?? records[index].name, let template = template ?? records[index].template
        else { return .gone }
        switch checked(id: id, name: name, template: template, keyword: keyword ?? records[index].keyword ?? "") {
        case .success(let record):
            var next = records
            next[index] = record
            return commit(next).failure
        case .failure(let refusal):
            return refusal
        }
    }

    /// Deletes a custom engine; the default becomes Google when it was this one.
    public mutating func delete(id: String) -> Refusal? {
        if SearchEngine(rawValue: id) != nil { return .builtIn }
        guard records.contains(where: { $0.id == id }) else { return .gone }
        records.removeAll { $0.id == id }
        if defaultID == id { defaultID = SearchEngine.default.rawValue }
        return nil
    }

    public mutating func setDefault(id: String) -> Refusal? {
        guard entry(id: id) != nil else { return .gone }
        defaultID = id
        return nil
    }

    private func checked(id: String, name: String, template: String, keyword: String) -> Result<
        SearchEngineRecord, Refusal
    > {
        guard let clean = Self.cleanName(name) else { return .failure(.name) }
        if let refusal = SearchTemplate.refusal(template) { return .failure(refusal) }
        let normalized: String?
        switch SearchKeyword.normalized(keyword) {
        case .success(let value): normalized = value
        case .failure(let refusal): return .failure(refusal)
        }
        if let normalized, isTaken(normalized, except: id) { return .failure(.keywordTaken) }
        return .success(
            SearchEngineRecord(
                id: id, name: clean, template: template.trimmingCharacters(in: .whitespacesAndNewlines),
                keyword: normalized))
    }

    /// Whether an engine other than `id` has `keyword`.
    private func isTaken(_ keyword: String, except id: String) -> Bool {
        entries.contains { $0.id != id && $0.keyword == keyword }
    }

    /// The records, if they fit the share.
    private mutating func commit(_ next: [SearchEngineRecord]) -> Result<Void, Refusal> {
        guard DefaultsBudget.fits(next, in: DefaultsBudget.searchEngines) else { return .failure(.full) }
        records = next
        return .success(())
    }

    /// One line, white space collapsed, 1 to `maxName` characters.
    static func cleanName(_ text: String) -> String? {
        let words = text.split { $0.isWhitespace || $0.isNewline || ($0.unicodeScalars.first?.value ?? 32) < 32 }
        let clean = words.joined(separator: " ")
        return clean.isEmpty || clean.count > maxName ? nil : clean
    }

    /// Whether `id` names an engine the way they are named: a built-in raw value, or `custom-` and
    /// 8 lowercase hex digits.
    public static func isEngineID(_ id: String) -> Bool {
        if SearchEngine(rawValue: id) != nil { return true }
        guard id.hasPrefix(customPrefix) else { return false }
        let digits = id.dropFirst(customPrefix.count)
        return digits.count == 8 && digits.allSatisfy { $0.isHexDigit && !$0.isUppercase }
    }

    static func newID(avoiding used: Set<String>) -> String {
        var generator = SystemRandomNumberGenerator()
        while true {
            let id = customPrefix + String(format: "%08x", UInt32.random(in: 0...UInt32.max, using: &generator))
            if !used.contains(id) { return id }
        }
    }
}

extension Result {
    /// The failure, or nil for a success.
    fileprivate var failure: Failure? {
        if case .failure(let failure) = self { return failure }
        return nil
    }
}

extension URLResolver {
    /// What the address bar opens for typed input: `<keyword> <words>` searches that keyword's
    /// engine, anything else goes as `resolve(_:engine:)` with the default engine.
    public static func resolve(_ input: String, engines: SearchEngines) -> Resolution {
        if let match = engines.keywordSearch(input) {
            return Resolution(url: match.engine.searchURL(for: match.words), httpFallback: nil)
        }
        return resolve(input, engine: engines.defaultEngine)
    }
}

extension SearchSuggestions {
    /// The suggestion request for what the address bar holds. Only the default engine is ever
    /// asked: for the words after its own keyword, or for the whole text; another engine's
    /// keyword asks nothing, so typing never goes to an engine the user did not choose in Settings.
    public static func request(for input: String, engines: SearchEngines, enabled: Bool, isPrivate: Bool)
        -> URLRequest?
    {
        if let match = engines.keywordSearch(input) {
            guard match.engine.id == engines.defaultEngine.id else { return nil }
            return request(for: match.words, engine: match.engine, enabled: enabled, isPrivate: isPrivate)
        }
        return request(for: input, engine: engines.defaultEngine, enabled: enabled, isPrivate: isPrivate)
    }
}

// `engine: .google` keeps working where an engine is now `some WebSearch`: these take a built-in
// engine by name and hand it on as any engine.
extension URLResolver {
    public static func url(from input: String, engine: SearchEngine) -> URL {
        url(from: input, engine: engine as any WebSearch)
    }

    public static func resolve(_ input: String, engine: SearchEngine) -> Resolution {
        resolve(input, engine: engine as any WebSearch)
    }

    public static func searchOffer(for input: String, engine: SearchEngine, errorDomain: String, code: Int)
        -> String?
    {
        searchOffer(for: input, engine: engine as any WebSearch, errorDomain: errorDomain, code: code)
    }
}

extension SearchSuggestions {
    public static func request(for query: String, engine: SearchEngine, enabled: Bool, isPrivate: Bool)
        -> URLRequest?
    {
        request(for: query, engine: engine as any WebSearch, enabled: enabled, isPrivate: isPrivate)
    }
}

extension SpokenInput {
    public static func address(_ spoken: String, engine: SearchEngine) -> URL? {
        address(spoken, engine: engine as any WebSearch)
    }

    public static func search(_ spoken: String, engine: SearchEngine) -> URL? {
        search(spoken, engine: engine as any WebSearch)
    }
}
