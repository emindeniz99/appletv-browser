//
//  CookieBanners.swift
//  BrowserCore
//
//  Cookie banners answered by DuckDuckGo's autoconsent (MPL-2.0, vendored in
//  Browser/Resources/Autoconsent). Its content script runs in WebKit's client world in every
//  frame and talks to the app the way it talks to its extension's background worker: it asks
//  for its rules and settings (`init`), asks for a snippet to run in the page's own world
//  (`eval`), and reports what it found and did. This file holds the app's half of that
//  conversation, with no WebKit in it:
//
//  - `CookieBannerRules` picks the rules a frame needs from the compact rule set, as
//    autoconsent's own `filterCompactRules` does (lib/encoding.ts), so a frame never gets the
//    whole 600 KB set.
//  - `CookieBannerMessage` reads what the script posts, and builds the replies.
//  - `CookieBannerSheets` keeps the sheets that hide a pop-up, until it is answered or for the
//    page's life, and says when they come out.
//  - `CookieBannerMode` is the setting: off, reject, or reject and dismiss notices that offer no
//    choice (`CookieBannerNotices`, generated from the rule set).
//

import Foundation

/// Answer Cookie Banners (Settings > General). A site the user switched off in This Site is left
/// alone whatever the mode (`CookieBannerOffSites`).
public enum CookieBannerMode: String, CaseIterable, Codable, Sendable {
    case off
    /// A pop-up is answered with its reject button; a notice that offers no choice, whose only
    /// button is OK, close or accept, is left on screen: pressing it acknowledges the notice, and on
    /// some sites stores consent (docs/audits/2026-12-04-autoconsent-18.13.0.md, finding 2).
    case reject
    /// As Reject, and such a notice is dismissed with its only button, as autoconsent does by default.
    case rejectOrDismiss

    public static let `default` = CookieBannerMode.reject

    /// Whether banners are answered at all.
    public var answers: Bool { self != .off }

    /// The rules the `init` answer disables (`disabledCmps`): the notice rules under Reject.
    public var disabledRules: [String] { self == .reject ? CookieBannerNotices.names : [] }
}

/// autoconsent's compact rule set (`rules/compact-rules.json`): strings, rules that point at
/// them by index, and an index of which rules are generic, which run in frames and which are
/// for particular sites. Immutable once read.
public final class CookieBannerRules: @unchecked Sendable {
    /// The rule format version (`v`).
    let version: Int
    let strings: [String]
    /// Each rule is a JSON array: [minimum step version, name, cosmetic, URL pattern, run context,
    /// prehide string ids, detect CMP, detect popup, opt out, test, extra].
    let rules: [[Any]]
    let genericRange: Range<Int>
    let frameRange: Range<Int>
    let specificRange: Range<Int>
    let genericStringEnd: Int
    let frameStringEnd: Int
    /// Each rule's URL pattern, compiled; nil for a rule without one. A pattern ICU cannot
    /// compile never matches.
    private let patterns: [Int: NSRegularExpression?]
    /// The answer for a main frame no specific rule matches, the commonest case, built once.
    private let genericJSON: String

    /// Reads `compact-rules.json`. Nil when it is not the indexed compact format.
    public init?(json data: Data) {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
            let version = root["v"] as? Int, let strings = root["s"] as? [String],
            let rules = root["r"] as? [[Any]], let index = root["index"] as? [String: Any],
            let generic = Self.range(index["genericRuleRange"], count: rules.count),
            let frame = Self.range(index["frameRuleRange"], count: rules.count),
            let specific = Self.range(index["specificRuleRange"], count: rules.count),
            let genericStringEnd = index["genericStringEnd"] as? Int,
            let frameStringEnd = index["frameStringEnd"] as? Int,
            genericStringEnd <= strings.count, frameStringEnd <= strings.count
        else { return nil }
        self.version = version
        self.strings = strings
        self.rules = rules
        genericRange = generic
        frameRange = frame
        specificRange = specific
        self.genericStringEnd = genericStringEnd
        self.frameStringEnd = frameStringEnd
        var patterns: [Int: NSRegularExpression?] = [:]
        for index in Set(frame).union(specific) {
            guard let pattern = rules[index][safe: 3] as? String, !pattern.isEmpty else { continue }
            patterns[index] = try? NSRegularExpression(pattern: pattern)
        }
        self.patterns = patterns
        genericJSON =
            Self.json([
                "v": version, "s": Array(strings[..<genericStringEnd]), "r": Array(rules[generic]),
            ]) ?? "{}"
    }

    /// The rules for a frame at `url`, as the JSON autoconsent's `initResp` carries
    /// (`{v, s, r}`). A main frame gets every generic rule and the site rules whose pattern
    /// matches; a subframe gets the frame rules that match. Strings no chosen rule uses are
    /// blanked, keeping every other string at its index.
    public func rulesJSON(url: String, isMainFrame: Bool) -> String {
        if !isMainFrame {
            let chosen = frameRange.filter { runs(rule: $0, isMainFrame: false, url: url) }.map { rules[$0] }
            return Self.json(cleared(rules: chosen, strings: Array(strings[..<frameStringEnd]))) ?? "{}"
        }
        let specific = specificRange.filter { runs(rule: $0, isMainFrame: true, url: url) }
        guard !specific.isEmpty else { return genericJSON }
        let chosen = Array(rules[genericRange]) + specific.map { rules[$0] }
        return Self.json(cleared(rules: chosen, strings: strings)) ?? "{}"
    }

    /// autoconsent's `shouldRunRuleInContext`: run context 1 is frames only; 20, 22, 10 and 12 are
    /// main frame only; a URL pattern must match.
    private func runs(rule index: Int, isMainFrame: Bool, url: String) -> Bool {
        let context = rules[index][safe: 4] as? Int ?? 0
        if isMainFrame && context == 1 { return false }
        if !isMainFrame && [20, 22, 10, 12].contains(context) { return false }
        guard let compiled = patterns[index] else { return true }
        guard let compiled else { return false }
        return compiled.firstMatch(in: url, range: NSRange(url.startIndex..., in: url)) != nil
    }

    /// autoconsent's `clearUnusedStrings`: the strings up to the highest one the rules use, with
    /// the unused ones blanked.
    private func cleared(rules chosen: [[Any]], strings: [String]) -> [String: Any] {
        var used = Set<Int>()
        func collect(_ steps: Any?) {
            for case let step as [String: Any] in steps as? [Any] ?? [] {
                for key in ["e", "v", "c", "k", "w", "wv", "h", "cc"] {
                    if let id = step[key] as? Int { used.insert(id) }
                }
                if let condition = step["if"] { collect([condition]) }
                collect(step["then"])
                collect(step["else"])
                collect(step["any"])
            }
        }
        for rule in chosen {
            for slot in 6...9 { collect(rule[safe: slot]) }
            for case let id as Int in rule[safe: 5] as? [Any] ?? [] { used.insert(id) }
        }
        let end = min(strings.count, (used.max() ?? -1) + 1)
        let kept = (0..<end).map { used.contains($0) ? strings[$0] : "" }
        return ["v": version, "s": kept, "r": chosen]
    }

    private static func range(_ value: Any?, count: Int) -> Range<Int>? {
        guard let pair = value as? [Int], pair.count == 2, pair[0] >= 0, pair[0] <= pair[1], pair[1] <= count
        else { return nil }
        return pair[0]..<pair[1]
    }

    static func json(_ object: Any) -> String? {
        guard let data = try? JSONSerialization.data(withJSONObject: object) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

/// One message from autoconsent's content script (`lib/messages.ts`).
public enum CookieBannerMessage: Equatable, Sendable {
    /// The script started in a frame and asks for its rules and settings.
    case initialize(url: String)
    /// Run `code`, an expression, in the page's own world and answer `id` with its truth.
    case evaluate(id: String, code: String)
    /// A consent manager's popup is on screen.
    case popupFound(cmp: String)
    /// The opt-out ran; `succeeded` is false when its steps failed.
    case optOutResult(cmp: String, succeeded: Bool)
    /// The popup was dealt with: answered, or only hidden (`isCosmetic`).
    case done(cmp: String, isCosmetic: Bool, milliseconds: Int, clicks: Int)
    /// Hide `css` until the prehide ends: the local change to the bundle sends it where autoconsent
    /// would add `style#autoconsent-prehide` to the page (`CookieBannerSheets`).
    case prehide(css: String)
    /// The prehide ends: where autoconsent would remove that element.
    case endPrehide
    /// Hide `css` for the page's life (a cosmetic rule's `hide` step): where autoconsent would add
    /// it to `style#autoconsent-css-rules`.
    case hide(css: String)
    /// Add `css` for the page's life (a rule's `stylesheet` step), once per `key` when it has one.
    case stylesheet(css: String, key: String?)
    /// Take out every `hide` and `stylesheet` rule: where autoconsent would remove that element.
    case unhideAll
    /// Detection, reports and anything newer: nothing to do.
    case other

    /// Reads a posted message, a dictionary; nil for anything else.
    public init?(body: Any) {
        guard let message = body as? [String: Any], let type = message["type"] as? String else { return nil }
        let cmp = message["cmp"] as? String ?? ""
        switch type {
        case "init":
            self = .initialize(url: message["url"] as? String ?? "")
        case "eval":
            guard let id = message["id"] as? String, let code = message["code"] as? String else { return nil }
            self = .evaluate(id: id, code: code)
        case "popupFound":
            self = .popupFound(cmp: cmp)
        case "optOutResult":
            self = .optOutResult(cmp: cmp, succeeded: message["result"] as? Bool ?? false)
        case "autoconsentDone":
            self = .done(
                cmp: cmp, isCosmetic: message["isCosmetic"] as? Bool ?? false,
                milliseconds: Int(saturating: (message["duration"] as? Double ?? 0).rounded()),
                clicks: message["totalClicks"] as? Int ?? 0)
        case "wbPrehide":
            guard let css = message["css"] as? String, !css.isEmpty else { return nil }
            self = .prehide(css: CookieBannerPrehide.ruleForEachSelector(css))
        case "wbUndoPrehide":
            self = .endPrehide
        case "wbHide":
            guard let css = message["css"] as? String, !css.isEmpty else { return nil }
            self = .hide(css: css)
        case "wbStylesheet":
            guard let css = message["css"] as? String, !css.isEmpty else { return nil }
            self = .stylesheet(css: css, key: message["key"] as? String)
        case "wbUnhideAll":
            self = .unhideAll
        default:
            self = .other
        }
    }

    /// The settings the app answers `init` with: opt out on its own, hide what cannot be answered,
    /// and on a popup no rule knows, click only a button that reads as "reject" (never "accept",
    /// which autoconsent's heuristic tiers 1 and 2 would). Under Reject the notice rules are
    /// disabled (`CookieBannerMode.disabledRules`). Logs stay off. Only a main frame prehides: the
    /// app's sheet for it reaches the top document alone (`CookieBannerSheets`).
    static func configJSON(prehides: Bool, mode: CookieBannerMode) -> String {
        CookieBannerRules.json(config(prehides: prehides, mode: mode)) ?? "{}"
    }

    private static func config(prehides: Bool, mode: CookieBannerMode) -> [String: Any] {
        [
            "enabled": true,
            "autoAction": "optOut",
            "disabledCmps": mode.disabledRules,
            "enablePrehide": prehides,
            "enableCosmeticRules": true,
            "enableGeneratedRules": true,
            // Only a scan of the whole page's text for the `report` message, which the app drops
            // (`.other`); `heuristicMode` is what finds and answers a pop-up no rule knows.
            "enableHeuristicDetection": false,
            "heuristicMode": "reject",
            // Google's Funding Choices dialog can come seconds after the site's own banner. Since 19.4.0
            // the rules of such sites leave it to this check, which waits 5 s and rejects it.
            "detectMultipleCmps": true,
            "detectRetries": 20,
            "isMainWorld": false,
            "prehideTimeout": 2000,
            "logs": [
                "lifecycle": false, "rulesteps": false, "detectionsteps": false, "evals": false, "errors": false,
                "messages": false, "waits": false,
            ],
        ]
    }

    /// The script that answers `init` in the frame's client world, with `rulesJSON` from
    /// `CookieBannerRules.rulesJSON`; `isMainFrame` decides whether the frame prehides, `mode`
    /// whether notices that offer no choice are dismissed.
    public static func initResponse(rulesJSON: String, isMainFrame: Bool, mode: CookieBannerMode) -> String {
        "window.autoconsentReceiveMessage && window.autoconsentReceiveMessage("
            + "{type: 'initResp', config: \(configJSON(prehides: isMainFrame, mode: mode)), "
            + "rules: {autoconsent: [], compact: \(rulesJSON)}});"
    }

    /// The script to run in the page's world for `.evaluate`: '1' when `code` is truthy, else '0'
    /// (a throw counts as false, as in autoconsent's own main-world path).
    public static func evaluation(code: String) -> String {
        "(function(){ try { return (\(code)) ? '1' : '0'; } catch (err) { return '0'; } })();"
    }

    /// The script that hands the result of `.evaluate(id:)` back in the client world.
    public static func evaluationResponse(id: String, result: Bool) -> String {
        "window.autoconsentReceiveMessage && window.autoconsentReceiveMessage("
            + "{type: 'evalResp', id: \(JavaScript.stringLiteral(id)), result: \(result)});"
    }

    /// The diagnostics line for a message worth one, or nil. `page` is already redacted
    /// (`DiagnosticsLog.page`), so a private tab's address never reaches it.
    public func logLine(page: String) -> String? {
        switch self {
        case .optOutResult(let cmp, false):
            "Cookie banner on \(page): \(cmp) could not be answered"
        case .done(let cmp, let isCosmetic, let milliseconds, let clicks):
            "Cookie banner on \(page): \(cmp) \(isCosmetic ? "hidden" : "rejected") in \(milliseconds) ms, "
                + "\(clicks) clicks"
        default:
            nil
        }
    }
}

/// The prehide's CSS as WebKit matches it cheapest.
public enum CookieBannerPrehide {
    /// Autoconsent sends one rule, `:is(<1,042 selectors>) { … }`. WebKit files a rule under the id,
    /// class or tag its selector ends in and tries it only on elements that have it; an `:is()` list
    /// ends in none, so every selector was tried on every element of the page, 178 of them with
    /// `:has()` (docs/bugs/2026-12-24-cookie-prehide-rule-keeps-the-page-busy.md). One rule for each
    /// selector hides the same elements, and a selector WebKit cannot parse still drops only itself,
    /// which is what the `:is()` is for. CSS of any other form comes back as it is.
    public static func ruleForEachSelector(_ css: String) -> String {
        let text = Array(css.utf8)
        let open = Array(":is(".utf8)
        guard text.starts(with: open) else { return css }
        var selectors: [ArraySlice<UInt8>] = []
        var start = open.count
        var depth = 0
        var quote: UInt8?
        var index = start
        while index < text.count {
            let byte = text[index]
            switch byte {
            case UInt8(ascii: "\\"): index += 1
            case _ where quote != nil: if byte == quote { quote = nil }
            case UInt8(ascii: "\""), UInt8(ascii: "'"): quote = byte
            case UInt8(ascii: "("), UInt8(ascii: "["): depth += 1
            case UInt8(ascii: ")") where depth == 0:
                selectors.append(text[start..<index])
                let block = text[(index + 1)...].drop { $0 == UInt8(ascii: " ") }
                // Only a declaration block after the list: anything else is not autoconsent's rule.
                guard block.first == UInt8(ascii: "{") else { return css }
                return selectors.map { String(decoding: $0 + block, as: UTF8.self) }.joined(separator: "\n")
            case UInt8(ascii: ")"), UInt8(ascii: "]"): depth -= 1
            case UInt8(ascii: ",") where depth == 0:
                selectors.append(text[start..<index])
                start = index + 1
            default: break
            }
            index += 1
        }
        return css
    }
}

/// What Answer Cookie Banners hides in the page one web view shows, as user style sheets where
/// autoconsent would put style elements in the page, which any page could watch for
/// (docs/bugs/2026-11-21-cookie-answerer-prehide-visible.md). Each sheet is bound to the web view,
/// so it goes into the top document open at that moment and no later one. `Sheet` is WebKit's
/// object for a sheet, kept to remove it. Two kinds, with the lifetimes of autoconsent's two
/// elements:
///
/// - The prehide hides a pop-up from the load until it is answered; autoconsent says when it ends.
///   None must stay in a page left in the back-forward cache, where nothing would take it out, so
///   it comes out when the page is left (before the old document is cached) and again when the
///   next one commits, and a prehide that arrives in between is dropped: it is the old page's.
/// - The hiding (a cosmetic rule's `hide` and `stylesheet` steps) lasts the page's life, through
///   the back-forward cache too, so it stays while the page is being left and comes out only when
///   the next document commits. WebKit keeps it in a cached page of the same site and takes it out
///   of one of another site; the content script gives it again when that page comes back.
public struct CookieBannerSheets<Sheet> {
    public private(set) var prehide: [Sheet] = []
    public private(set) var hiding: [Sheet] = []
    private var hidingKeys: Set<String> = []
    private var isLeaving = false
    private var made = 0

    public init() {}

    /// Whether a prehide may go in now: not while the page is being left.
    public var acceptsPrehide: Bool { !isLeaving }

    /// The address WebKit knows the next sheet by: one per sheet, as WebKit takes a sheet out of a
    /// document by its address.
    public mutating func nextBaseURL() -> URL? {
        made += 1
        return URL(string: "about:blank#wb-cookie-banners-\(made)")
    }

    public mutating func addPrehide(_ sheet: Sheet) {
        prehide.append(sheet)
    }

    /// Autoconsent ended the prehide: every sheet of it, to take out.
    public mutating func endPrehide() -> [Sheet] {
        defer { prehide = [] }
        return prehide
    }

    /// Whether the hiding rule `key` is new to this document: each goes in once, as autoconsent's
    /// own `stylesheet` step does by its key.
    public mutating func takesHiding(key: String) -> Bool {
        hidingKeys.insert(key).inserted
    }

    public mutating func addHiding(_ sheet: Sheet) {
        hiding.append(sheet)
    }

    /// Autoconsent took every hiding rule out: every sheet of them, to take out.
    public mutating func endHiding() -> [Sheet] {
        hidingKeys = []
        defer { hiding = [] }
        return hiding
    }

    /// The main frame is about to load `url` while it shows `current`: unless that only moves
    /// within the document (`isSameDocument`), the page is being left, and its prehide comes out
    /// now. Its hiding stays for the back-forward cache.
    public mutating func willLoad(_ url: URL?, from current: URL?) -> [Sheet] {
        guard !Self.isSameDocument(url, current) else { return [] }
        isLeaving = true
        return endPrehide()
    }

    /// The next document committed: everything of the last one comes out, and its own may come.
    public mutating func didCommit() -> [Sheet] {
        isLeaving = false
        return endPrehide() + endHiding()
    }

    /// Whether a load of `url` over `current` is a move to a fragment of the same document, which
    /// keeps it (WebKit asks about those too): the same address but for the fragment, with one.
    /// A reload of the same address is a new document.
    static func isSameDocument(_ url: URL?, _ current: URL?) -> Bool {
        func withoutFragment(_ url: URL) -> String? {
            var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            components?.fragment = nil
            return components?.string
        }
        guard let url, let current, url.fragment() != nil, let target = withoutFragment(url) else { return false }
        return target == withoutFragment(current)
    }
}

extension Array {
    fileprivate subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
