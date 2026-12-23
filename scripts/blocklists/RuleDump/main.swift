//
//  main.swift
//  rule-dump
//
//  What the app's conversion pipeline makes of each rule of one group's text, for
//  scripts/blocklists/compare.mts, which holds it against an independent reading of the same
//  rules (scripts/blocklists/reference.mts). One JSON line per distinct rule line, in the order
//  the group has them:
//
//  1. `ConverterInput` and `Badfilter`, which run before the converter (`drop`, also for
//     a `$removeparam` rule for pages, set aside for the app, and `routed` for a hiding rule
//     `ConverterInput.hidingRule` rewrote);
//  2. the converter's rewrite into AdGuard syntax (`RuleConverter.convertRule`), with each
//     scriptlet call written with the library's name for it (`ScriptletNames`, as
//     `SafariListConverter` writes the advanced rules), and its parse (`RuleFactory.createRule`),
//     per line (`out`);
//  3. for an advanced rule: whether the whole group's conversion (`SafariListConverter`) wrote it
//     to the advanced rules (`inAdvanced`), and what the app's engine reads back from that text
//     (`engine`: `FilterRuleStorage` parses it a second time), down to the scriptlet name and
//     arguments `AdvancedRulesEngine.rules(for:)` hands the page and whether AdGuard's scriptlet
//     library has that name (`known`).
//
//  usage: rule-dump --group <group.txt> --library <scriptlets.corelibs.json> --out <file.jsonl>
//         [--json <file>]   (also writes the group's WebKit JSON, as the app would compile it)
//

import BrowserBlocking
import BrowserCore
import ContentBlockerConverter
import FilterEngine
import Foundation

struct Failure: Error, CustomStringConvertible {
    var description: String
}

func argument(_ name: String) throws -> String {
    let arguments = CommandLine.arguments
    guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else {
        throw Failure(description: "missing \(name)")
    }
    return arguments[index + 1]
}

/// Safari 26, as `SafariListConverter` converts.
nonisolated(unsafe) let version = SafariVersion(SafariListConverter.safariVersion)

/// The marker of a cosmetic rule as the converter names it.
func markerName(_ rule: CosmeticRule) -> String {
    if rule.isScriptlet { return "scriptlet" }
    if rule.isScript { return "script" }
    if rule.isInjectCss { return rule.isExtendedCss ? "css-extended" : "css" }
    return rule.isExtendedCss ? "hide-extended" : "hide"
}

/// What the engine reads back from one line of the advanced rules, as `FilterRuleStorage` and
/// `AdvancedRulesEngine.rules(for:)` do.
func engineReading(_ line: String, library: ScriptletLibrary) -> [String: Any] {
    // FilterRuleStorage then applies the group's exceptions (`filterOutExceptions`) by matching
    // their content exactly; compare.mts checks that match for scriptlets across the group.
    let rules = RuleFactory.createRules(lines: [line], for: version)
    guard let first = rules.first else { return ["error": "the engine's parse made no rule"] }
    var result: [String: Any]
    var scriptletContent: String?
    if let cosmetic = first as? CosmeticRule, cosmetic.isWhiteList {
        // An exception is not stored: it takes its domains off the rules with the same content.
        result = ["exception": true, "content": cosmetic.content]
        if cosmetic.isScriptlet { scriptletContent = cosmetic.content }
    } else {
        guard let filterRule = try? FilterRule(from: first) else {
            return ["error": "the engine does not take this rule"]
        }
        result = [
            "action": filterRule.action.rawValue, "domains": filterRule.permittedDomains,
            "notDomains": filterRule.restrictedDomains,
        ]
        if let content = filterRule.cosmeticContent { result["content"] = content }
        if filterRule.action == .scriptlet { scriptletContent = filterRule.cosmeticContent }
    }
    if let content = scriptletContent {
        if !ConverterInput.isWellFormedScriptlet(content) {
            result["scriptletError"] = "not a well-formed scriptlet call"
        } else {
            do {
                let parsed = try ScriptletParser.parse(cosmeticRuleContent: content)
                result["name"] = parsed.name
                result["args"] = parsed.args
                result["known"] = library.function(named: parsed.name) != nil
            } catch {
                result["scriptletError"] = "\(error)"
            }
        }
    }
    return result
}

func dump(group: URL, library: ScriptletLibrary, out: URL, json: URL?) throws {
    let text = try String(contentsOf: group, encoding: .utf8)
    let all = text.components(separatedBy: .newlines).filter { !$0.isEmpty }
    let safe = ConverterInput.lines(from: text)
    let afterBadfilter = Badfilter.apply(safe, version: version)
    // A line can appear in several lists; one of its copies surviving is what counts.
    let keptSet = Set(afterBadfilter)

    let converted = SafariListConverter.convertNow(text, library: library)
    if let json { try Data(converted.json.utf8).write(to: json) }
    var advanced: [String: Int] = [:]
    for line in converted.advanced.components(separatedBy: "\n") where !line.isEmpty {
        advanced[line, default: 0] += 1
    }

    FileManager.default.createFile(atPath: out.path, contents: nil)
    let handle = try FileHandle(forWritingTo: out)
    defer { try? handle.close() }
    var seen = Set<String>()
    var buffer = Data()
    func write(_ object: [String: Any]) throws {
        buffer.append(try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]))
        buffer.append(0x0A)
        if buffer.count > 1 << 20 {
            handle.write(buffer)
            buffer.removeAll(keepingCapacity: true)
        }
    }

    // The group's totals, from the real conversion.
    try write([
        "summary": [
            "json": converted.rules, "advanced": converted.advancedRules, "errors": converted.errors,
            "discarded": converted.discarded,
        ]
    ])

    for raw in all {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("!"), seen.insert(raw).inserted else { continue }
        var record: [String: Any] = ["t": raw]
        guard ConverterInput.isSafe(raw) else {
            record["drop"] = "converter-input"
            try write(record)
            continue
        }
        // A hiding rule WebKit cannot parse is routed to Extended CSS or CSS, or dropped.
        guard let routed = ConverterInput.hidingRule(raw) else {
            record["drop"] = "hiding-rule"
            try write(record)
            continue
        }
        if routed != raw { record["routed"] = routed }
        // The app applies it to a page's address itself (`RemoveParamRules`).
        if RemoveParamRules.isRule(routed) {
            record["drop"] = "removeparam"
            record["inAdvanced"] = advanced[routed] != nil
            try write(record)
            continue
        }
        if !keptSet.contains(routed) {
            record["drop"] = "badfilter"
            try write(record)
            continue
        }
        var outputs: [[String: Any]] = []
        let input = routed.trimmingCharacters(in: .whitespacesAndNewlines)
        for convertedLine in RuleConverter.convertRule(ruleText: input) {
            guard let convertedLine = convertedLine.map({ ScriptletNames.canonical($0, library: library) }) else {
                outputs.append(["error": "the converter's rewrite returned nothing"])
                continue
            }
            var output: [String: Any] = ["c": convertedLine]
            do {
                guard let rule = try RuleFactory.createRule(ruleText: convertedLine, for: version) else {
                    output["comment"] = true
                    outputs.append(output)
                    continue
                }
                output["allow"] = rule.isWhiteList
                output["domains"] = rule.permittedDomains
                output["notDomains"] = rule.restrictedDomains
                if let cosmetic = rule as? CosmeticRule {
                    output["type"] = "cosmetic"
                    output["marker"] = markerName(cosmetic)
                    output["content"] = cosmetic.content
                    if let path = cosmetic.pathModifier { output["path"] = path }
                    let isAdvanced = cosmetic.isScript || cosmetic.isExtendedCss || cosmetic.isInjectCss
                    output["dest"] = isAdvanced ? "advanced" : "json"
                    if isAdvanced {
                        output["inAdvanced"] = advanced[cosmetic.ruleText] != nil
                        output["engine"] = engineReading(cosmetic.ruleText, library: library)
                    }
                } else if let network = rule as? NetworkRule {
                    output["type"] = "network"
                    output["important"] = network.isImportant
                    output["badfilter"] = network.isBadfilter
                    output["options"] = network.enabledOptions.rawValue
                    output["notOptions"] = network.disabledOptions.rawValue
                    output["contentTypes"] = network.permittedContentType.rawValue
                    output["notContentTypes"] = network.restrictedContentType.rawValue
                    output["pattern"] = network.urlRuleText
                    output["regex"] = network.urlRegExpSource != nil
                    if network.isCheckThirdParty { output["thirdParty"] = network.isThirdParty }
                    if !network.requestMethods.isEmpty { output["methods"] = network.requestMethods }
                    if network.isWhiteList {
                        output["inAdvanced"] = advanced[network.ruleText] != nil
                    }
                }
            } catch {
                output["error"] = "\(error)"
            }
            outputs.append(output)
        }
        record["out"] = outputs
        try write(record)
    }
    handle.write(buffer)
}

let group = URL(fileURLWithPath: try argument("--group"))
let out = URL(fileURLWithPath: try argument("--out"))
let json = (try? argument("--json")).map { URL(fileURLWithPath: $0) }
let libraryData = try Data(contentsOf: URL(fileURLWithPath: try argument("--library")))
guard let library = ScriptletLibrary(corelibsJSON: libraryData) else {
    throw Failure(description: "the scriptlet library is not AdGuard's corelibs JSON")
}

// The converter and its engine recurse once per character in places; give them the stack the
// app gives them (`LargeStack`, 64 MB).
final class Outcome: @unchecked Sendable { var failure: Error? }
let outcome = Outcome()
let done = DispatchSemaphore(value: 0)
let thread = Thread { [group, library, out, json] in
    do { try dump(group: group, library: library, out: out, json: json) } catch { outcome.failure = error }
    done.signal()
}
thread.stackSize = 64 << 20
thread.start()
done.wait()
if let failure = outcome.failure { throw failure }
