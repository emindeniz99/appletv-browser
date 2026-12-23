//
//  DeclarativeNetRequest.swift
//  BrowserCore
//
//  An extension's `declarativeNetRequest` rules (its static rulesets, plus the rules it adds at
//  run time) as one WebKit content rule list. WebKit decides by rule order where Chrome decides by
//  priority, so the rules are sorted by priority and, within one priority, by Chrome's precedence
//  (allow before allowAllRequests before block before upgradeScheme), the strongest last:
//  `allow` becomes `ignore-previous-rules`, which cancels what came before it in the same list
//  only, never the browser's own block lists. What WebKit cannot express is skipped with a
//  reason, which the app logs once per extension. `redirect` and `modifyHeaders` are skipped:
//  WebKit compiles its own `redirect` and `modify-headers` actions in a list made this way but
//  does not apply them (tvOS 27.2 simulator, 2026-11-08). Rules in docs/engine.md (Extensions).
//
//  The `||` and `^` translations follow the regular expressions Apple recommends for content
//  blockers (webkit.org/blog/4062) as AdGuard's SafariConverterLib uses them (`SimpleRegex`,
//  Vendor/SafariConverterLib, GPL-3.0); the code here is written for DNR's syntax.
//

import Foundation

public enum DeclarativeNetRequest {
    /// Chrome's guaranteed minimum of static rules; rules past it are skipped.
    public static let maxStaticRules = 30_000
    /// The most rules `updateDynamicRules` and `updateSessionRules` keep, each.
    public static let maxDynamicRules = 5_000
    /// The most regular-expression rules, as Chrome.
    public static let maxRegexRules = 1_000
    /// The most WebKit rules one list gets: a DNR rule may become several (one per request domain,
    /// and a second for frames). Safari's own ceiling for one content blocker; uBlock Origin Lite's
    /// default rulesets alone come to about 200,000 (docs/extension-compat.md).
    public static let maxWebKitRules = 150_000

    /// A ruleset named in the manifest (`declarative_net_request.rule_resources`).
    public struct Ruleset: Equatable, Sendable {
        public var id: String
        public var path: String
        public var enabled: Bool

        public init(id: String, path: String, enabled: Bool) {
            self.id = id
            self.path = path
            self.enabled = enabled
        }
    }

    /// A rule left out of the list, and why.
    public struct Skipped: Equatable, Sendable {
        public var id: Int?
        public var reason: String

        public init(id: Int?, reason: String) {
            self.id = id
            self.reason = reason
        }
    }

    public struct Conversion: Sendable {
        /// The content rule list's JSON; nil when no rule converted.
        public var json: String?
        /// DNR rules that became WebKit rules.
        public var converted: Int
        public var skipped: [Skipped]
    }

    /// A rules file: a JSON array of rule objects; nil when it is not one.
    public static func rules(in data: Data) -> [[String: Any]]? {
        guard let array = (try? JSONSerialization.jsonObject(with: data)) as? [Any] else { return nil }
        return array.compactMap { $0 as? [String: Any] }
    }

    /// Why `updateDynamicRules` or `updateSessionRules` refused, in Chrome's words where it has them.
    public struct UpdateError: Error, Equatable {
        public var message: String

        public init(message: String) { self.message = message }
    }

    /// `updateDynamicRules` and `updateSessionRules`: the rules without `removeIds`, then `add`. A rule
    /// without an id of 1 or more or an action, an id used twice, or more than `maxDynamicRules`
    /// refuses the whole update, as Chrome does. Rules WebKit cannot express are kept (the extension
    /// reads them back) and skipped when the list is made.
    public static func update(_ existing: [[String: Any]], add: [[String: Any]], removeIds: [Int]) -> Result<
        [[String: Any]], UpdateError
    > {
        let removed = Set(removeIds)
        var rules = existing.filter { !removed.contains((($0["id"] as? NSNumber)?.intValue) ?? 0) }
        var ids = Set(rules.compactMap { ($0["id"] as? NSNumber)?.intValue })
        for rule in add {
            guard let id = (rule["id"] as? NSNumber)?.intValue, id >= 1 else {
                return .failure(UpdateError(message: "Rule with id 0 is invalid: the id must be 1 or more."))
            }
            guard (rule["action"] as? [String: Any])?["type"] is String else {
                return .failure(UpdateError(message: "Rule with id \(id) does not have an action."))
            }
            guard ids.insert(id).inserted else {
                return .failure(UpdateError(message: "Rule with id \(id) does not have a unique ID."))
            }
            rules.append(rule)
        }
        guard rules.count <= maxDynamicRules else {
            return .failure(UpdateError(message: "Rule count exceeds the maximum of \(maxDynamicRules)."))
        }
        return .success(rules)
    }

    /// The rulesets that are on: those the manifest enables, changed by `updateEnabledRulesets`
    /// (`enabled` and `disabled` hold the ids it turned on and off, the latest call last).
    public static func enabledRulesets(_ rulesets: [Ruleset], enabled: Set<String>, disabled: Set<String>) -> [String] {
        rulesets.filter { ($0.enabled || enabled.contains($0.id)) && !disabled.contains($0.id) }.map(\.id)
    }

    // MARK: Converting

    /// Chrome's resource types, and what WebKit calls each (frames are handled apart).
    static let resourceTypes: [String: String] = [
        "stylesheet": "style-sheet", "script": "script", "image": "image", "font": "font", "object": "other",
        "xmlhttprequest": "fetch", "ping": "ping", "csp_report": "ping", "media": "media", "websocket": "websocket",
        "webtransport": "other", "webbundle": "other", "other": "other",
    ]
    static let allResourceTypes = Set(resourceTypes.keys).union(["main_frame", "sub_frame"])

    /// Chrome's precedence within one priority, weakest first: WebKit lets a later rule win.
    static func rank(_ action: String) -> Int {
        switch action {
        case "upgradeScheme": 0
        case "block": 1
        case "allowAllRequests": 2
        default: 3  // allow
        }
    }

    /// The rules as one content rule list. `rules` are in the order the extension gave them. When
    /// they pass the limits, the exceptions (`allow`, `allowAllRequests`) are kept and the blocks
    /// past the limit go: a block without its exceptions breaks sites the extension means to let be.
    public static func convert(_ rules: [[String: Any]]) -> Conversion {
        var units: [(priority: Int, rank: Int, order: Int, rules: [[String: Any]])] = []
        var skipped: [Skipped] = []
        var regexRules = 0
        var total = 0
        let isException = { (rule: [String: Any]) -> Bool in
            let type = (rule["action"] as? [String: Any])?["type"] as? String
            return type == "allow" || type == "allowAllRequests"
        }
        let ordered =
            rules.enumerated().filter { isException($0.element) }
            + rules.enumerated().filter { !isException($0.element) }
        for (order, rule) in ordered {
            let id = (rule["id"] as? NSNumber)?.intValue
            if units.count >= maxStaticRules {
                skipped.append(Skipped(id: id, reason: "too many rules"))
                continue
            }
            if (rule["condition"] as? [String: Any])?["regexFilter"] != nil {
                regexRules += 1
                if regexRules > maxRegexRules {
                    skipped.append(Skipped(id: id, reason: "too many regexFilter rules"))
                    continue
                }
            }
            switch convert(rule) {
            case .failure(let reason):
                skipped.append(Skipped(id: id, reason: reason.text))
            case .success(let converted):
                // WebKit refuses the whole list past its limit (WKErrorDomain 6 in the simulator at
                // 150,001), so a rule that would pass it is skipped; smaller ones after it still fit.
                guard total + converted.count <= maxWebKitRules else {
                    skipped.append(Skipped(id: id, reason: "too many rules"))
                    continue
                }
                let action = ((rule["action"] as? [String: Any])?["type"] as? String) ?? ""
                let priority = (rule["priority"] as? NSNumber)?.intValue ?? 1
                units.append((priority, rank(action), order, converted))
                total += converted.count
            }
        }
        units.sort { ($0.priority, $0.rank, $0.order) < ($1.priority, $1.rank, $1.order) }
        let list = units.flatMap(\.rules)
        let json =
            list.isEmpty
            ? nil
            : (try? JSONSerialization.data(withJSONObject: list, options: [.sortedKeys])).map {
                String(decoding: $0, as: UTF8.self)
            }
        return Conversion(json: json, converted: units.count, skipped: skipped)
    }

    struct Reason: Error, Equatable {
        var text: String
        init(_ text: String) { self.text = text }
    }

    /// One DNR rule as WebKit rules, or why it cannot be.
    static func convert(_ rule: [String: Any]) -> Result<[[String: Any]], Reason> {
        guard let id = (rule["id"] as? NSNumber)?.intValue, id >= 1 else { return .failure(Reason("no valid id")) }
        guard let action = rule["action"] as? [String: Any], let type = action["type"] as? String else {
            return .failure(Reason("no action"))
        }
        let condition = rule["condition"] as? [String: Any] ?? [:]
        let strings = { (key: String) -> [String] in (condition[key] as? [Any])?.compactMap { $0 as? String } ?? [] }
        for key in [
            "requestMethods", "excludedRequestMethods", "tabIds", "excludedTabIds", "responseHeaders",
            "excludedResponseHeaders",
        ]
        where !((condition[key] as? [Any]) ?? []).isEmpty {
            return .failure(Reason("\(key) is not supported"))
        }
        if condition["requestMethods"] != nil || condition["tabIds"] != nil {
            // An empty list is invalid in Chrome too.
            return .failure(Reason("an empty condition list"))
        }

        // The address.
        let caseSensitive = condition["isUrlFilterCaseSensitive"] as? Bool ?? false
        let urlFilter = condition["urlFilter"] as? String
        let regexFilter = condition["regexFilter"] as? String
        if urlFilter != nil, regexFilter != nil { return .failure(Reason("both urlFilter and regexFilter")) }
        var filter: String
        var filterIsAnchored = false
        if let regexFilter {
            if let problem = regexProblem(regexFilter) { return .failure(Reason("regexFilter: \(problem)")) }
            filter = regexFilter
            filterIsAnchored = regexFilter.hasPrefix("^")
        } else if let urlFilter {
            guard !urlFilter.isEmpty, let regex = urlFilterRegex(urlFilter) else {
                return .failure(Reason("urlFilter is empty or not ASCII"))
            }
            filter = regex
            filterIsAnchored = urlFilter.hasPrefix("|")
        } else {
            filter = ".*"
        }
        guard let requestDomains = lowercasedDomains(strings("requestDomains")),
            let excludedRequestDomains = lowercasedDomains(strings("excludedRequestDomains")),
            let initiatorDomains = lowercasedDomains(strings("initiatorDomains") + strings("domains")),
            let excludedInitiatorDomains = lowercasedDomains(
                strings("excludedInitiatorDomains") + strings("excludedDomains"))
        else { return .failure(Reason("a domain that is not ASCII")) }
        var addresses = [filter]
        if !requestDomains.isEmpty {
            if filterIsAnchored || regexFilter != nil {
                return .failure(Reason("requestDomains with an anchored filter"))
            }
            let rest = filter == ".*" ? "" : ".*" + filter
            addresses = requestDomains.map { domainPrefix($0) + rest }
        }

        // Where it applies.
        var base: [String: Any] = [:]
        if caseSensitive { base["url-filter-is-case-sensitive"] = true }
        switch condition["domainType"] as? String {
        case "firstParty": base["load-type"] = ["first-party"]
        case "thirdParty": base["load-type"] = ["third-party"]
        case nil: break
        default: return .failure(Reason("unknown domainType"))
        }
        var initiatorExclusions: [String] = []
        if !initiatorDomains.isEmpty {
            base["if-domain"] = initiatorDomains.map { "*" + $0 }
            initiatorExclusions = excludedInitiatorDomains
        } else if !excludedInitiatorDomains.isEmpty {
            base["unless-domain"] = excludedInitiatorDomains.map { "*" + $0 }
        }

        // What it loads.
        var chromeTypes: Set<String>
        if let types = condition["resourceTypes"] as? [Any] {
            chromeTypes = Set(types.compactMap { $0 as? String })
            if chromeTypes.isEmpty { return .failure(Reason("an empty condition list")) }
        } else if let excluded = condition["excludedResourceTypes"] as? [Any] {
            chromeTypes = allResourceTypes.subtracting(excluded.compactMap { $0 as? String })
        } else {
            chromeTypes = allResourceTypes.subtracting([type == "allowAllRequests" ? "" : "main_frame"])
        }
        if let unknown = chromeTypes.subtracting(allResourceTypes).sorted().first {
            return .failure(Reason("unknown resource type \(unknown)"))
        }

        // What it does.
        let webKitAction: [String: Any]
        switch type {
        case "block":
            webKitAction = ["type": "block"]
        case "allow":
            webKitAction = ["type": "ignore-previous-rules"]
        case "upgradeScheme":
            webKitAction = ["type": "make-https"]
        case "allowAllRequests":
            // WebKit cannot allow every load of a frame; a site's own documents and everything
            // they load is the part it can, through the document's domain.
            guard chromeTypes.isSubset(of: ["main_frame", "sub_frame"]) else {
                return .failure(Reason("allowAllRequests applies to frames only"))
            }
            let domains = requestDomains.isEmpty ? urlFilter.flatMap(anchoredDomain).map { [$0] } ?? [] : requestDomains
            guard !domains.isEmpty, excludedRequestDomains.isEmpty, initiatorDomains.isEmpty else {
                return .failure(Reason("allowAllRequests needs a site here (requestDomains or a ||site^ urlFilter)"))
            }
            var trigger = base
            trigger["url-filter"] = ".*"
            trigger["if-domain"] = domains.map { "*" + $0 }
            trigger["unless-domain"] = nil
            return .success([["trigger": trigger, "action": ["type": "ignore-previous-rules"]]])
        case "redirect", "modifyHeaders":
            return .failure(Reason("\(type) is not applied by WebKit here"))
        default:
            return .failure(Reason("unknown action \(type)"))
        }

        // One WebKit trigger per kind of load: WebKit's load context applies to a whole trigger.
        var groups: [(types: [String], context: [String]?)] = []
        let others = Set(chromeTypes.compactMap { resourceTypes[$0] }).sorted()
        if !others.isEmpty { groups.append((others, nil)) }
        switch (chromeTypes.contains("main_frame"), chromeTypes.contains("sub_frame")) {
        case (true, true): groups.append((["document"], nil))
        case (true, false): groups.append((["document"], ["top-frame"]))
        case (false, true): groups.append((["document"], ["child-frame"]))
        case (false, false): break
        }
        // An exclusion after a rule cancels it for those loads; WebKit's ignore-previous-rules also
        // cancels the extension's weaker rules there, which is the closest it comes.
        let exclusions =
            excludedRequestDomains.map { (address: domainPrefix($0), domain: nil as String?) }
            + initiatorExclusions.map { (address: ".*", domain: $0 as String?) }
        if !exclusions.isEmpty, type == "allow" {
            return .failure(Reason("allow with excluded domains"))
        }
        var made: [[String: Any]] = []
        for group in groups {
            for address in addresses {
                var trigger = base
                trigger["url-filter"] = address
                trigger["resource-type"] = group.types
                if let context = group.context { trigger["load-context"] = context }
                made.append(["trigger": trigger, "action": webKitAction])
            }
            for exclusion in exclusions {
                var trigger = base
                trigger["url-filter"] = exclusion.address
                trigger["resource-type"] = group.types
                if let context = group.context { trigger["load-context"] = context }
                if let domain = exclusion.domain {
                    trigger["if-domain"] = ["*" + domain]
                }
                made.append(["trigger": trigger, "action": ["type": "ignore-previous-rules"]])
            }
        }
        return .success(made)
    }

    // MARK: Addresses

    /// The start of an address on `domain` or a subdomain, up to its port or path.
    static func domainPrefix(_ domain: String) -> String {
        #"^[^:]+://+([^:/]+\.)?"# + escape(domain) + ThirdPartyRules.hostEnd
    }

    /// Lowercased domains, or nil when one is not ASCII (WebKit takes punycode only).
    static func lowercasedDomains(_ domains: [String]) -> [String]? {
        var result: [String] = []
        for domain in domains {
            guard !domain.isEmpty, domain.allSatisfy(\.isASCII) else { return nil }
            result.append(domain.lowercased())
        }
        return result
    }

    /// The site of a urlFilter that names only one (`||example.com^`, `||example.com/`), else nil.
    static func anchoredDomain(_ filter: String) -> String? {
        guard filter.hasPrefix("||") else { return nil }
        var rest = filter.dropFirst(2)
        while let last = rest.last, last == "^" || last == "/" || last == "*" { rest = rest.dropLast() }
        guard !rest.isEmpty, rest.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" }),
            rest.allSatisfy(\.isASCII)
        else { return nil }
        return rest.lowercased()
    }

    static func escape(_ text: String) -> String {
        var out = ""
        for character in text {
            if ".+?$^{}()[]\\|*/".contains(character) { out.append("\\") }
            out.append(character)
        }
        return out
    }

    /// A DNR `urlFilter` as a WebKit url-filter: `||` the start of a domain, `|` an end of the
    /// address, `*` anything, `^` a separator (a character that cannot be in a name, or the end).
    /// Nil when it is not ASCII.
    public static func urlFilterRegex(_ filter: String) -> String? {
        guard filter.allSatisfy(\.isASCII) else { return nil }
        var rest = Substring(filter)
        var out = ""
        var inDomain = false
        if rest.hasPrefix("||") {
            out = #"^[^:]+://+([^:/]+\.)?"#
            rest = rest.dropFirst(2)
            inDomain = true
        } else if rest.hasPrefix("|") {
            out = "^"
            rest = rest.dropFirst()
        }
        var anchoredEnd = false
        if rest.hasSuffix("|") {
            anchoredEnd = true
            rest = rest.dropLast()
        }
        let characters = Array(rest)
        for (index, character) in characters.enumerated() {
            switch character {
            case "*":
                out += ".*"
                inDomain = false
            case "^":
                if inDomain {
                    // A user name that looks like the domain does not end here (`hostEnd`).
                    out += ThirdPartyRules.hostEnd
                    inDomain = false
                } else if index == characters.count - 1, !anchoredEnd {
                    out += "([/:&?=].*)?$"
                } else {
                    out += "[/:&?=]"
                }
            default:
                if character == "/" || character == ":" { inDomain = false }
                out += escape(String(character))
            }
        }
        if anchoredEnd { out += "$" }
        while out.hasPrefix(".*") { out.removeFirst(2) }
        while out.hasSuffix(".*"), !out.hasSuffix("\\.*") { out.removeLast(2) }
        return out.isEmpty ? ".*" : out
    }

    /// Why WebKit cannot run `regex` as a url-filter, or nil when it can. WebKit takes `.`, `*`,
    /// `+`, `?`, character classes, groups, `^` first and `$` last; not alternation, counted
    /// repeats, shorthand classes, lookaround or back-references.
    public static func regexProblem(_ regex: String) -> String? {
        guard !regex.isEmpty else { return "empty" }
        guard regex.allSatisfy(\.isASCII) else { return "not ASCII" }
        let characters = Array(regex)
        var index = 0
        var inClass = false
        while index < characters.count {
            let character = characters[index]
            if character == "\\" {
                guard index + 1 < characters.count else { return "a trailing backslash" }
                let next = characters[index + 1]
                if next.isLetter || next.isNumber { return "\\\(next) is not supported" }
                index += 2
                continue
            }
            if inClass {
                if character == "]" { inClass = false }
            } else {
                switch character {
                case "[": inClass = true
                case "|": return "alternation (|) is not supported"
                case "{": return "counted repeats ({n}) are not supported"
                case "(":
                    if index + 1 < characters.count, characters[index + 1] == "?" {
                        return "(? groups are not supported"
                    }
                case "^" where index != 0: return "^ only at the start"
                case "$" where index != characters.count - 1: return "$ only at the end"
                default: break
                }
            }
            index += 1
        }
        return inClass ? "an unclosed character class" : nil
    }
}
