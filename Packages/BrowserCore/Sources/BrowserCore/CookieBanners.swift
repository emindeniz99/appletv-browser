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
//    whole 470 KB set.
//  - `CookieBannerMessage` reads what the script posts, and builds the replies.
//

import Foundation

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
        default:
            self = .other
        }
    }

    /// The settings the app answers `init` with: opt out on its own, hide what cannot be answered,
    /// and on a popup no rule knows, click only a button that reads as "reject" (never "accept",
    /// which autoconsent's heuristic tiers 1 and 2 would). Logs stay off.
    static var configJSON: String {
        CookieBannerRules.json(config) ?? "{}"
    }

    private static var config: [String: Any] {
        [
            "enabled": true,
            "autoAction": "optOut",
            "disabledCmps": [String](),
            "enablePrehide": true,
            "enableCosmeticRules": true,
            "enableGeneratedRules": true,
            "enableHeuristicDetection": true,
            "heuristicMode": "reject",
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
    /// `CookieBannerRules.rulesJSON`.
    public static func initResponse(rulesJSON: String) -> String {
        "window.autoconsentReceiveMessage && window.autoconsentReceiveMessage("
            + "{type: 'initResp', config: \(configJSON), rules: {autoconsent: [], compact: \(rulesJSON)}});"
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

extension Array {
    fileprivate subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
