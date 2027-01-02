// Usage: repro [--lookup] <cases.txt>
// cases.txt: one rule per line, "<key><TAB><rule>"; lines starting with "!" are skipped.
// Prints one JSON object per rule: the converter's error count, the advanced rule text it
// wrote, and the scriptlets (name, then arguments) that come out of it.
// Default: ScriptletParser.parse on each advanced rule the converter wrote, which is what
// WebExtension.lookup runs on the stored rule. With --lookup the key is a page address and
// the scriptlets are the ones WebExtension.lookup returns for it from a built engine.
import ContentBlockerConverter
import FilterEngine
import Foundation

var arguments = Array(CommandLine.arguments.dropFirst())
let lookup = arguments.first == "--lookup"
if lookup { arguments.removeFirst() }
let lines = try String(contentsOfFile: arguments[0], encoding: .utf8).split(separator: "\n")

for line in lines where !line.hasPrefix("!") {
    let parts = line.split(separator: "\t", maxSplits: 1).map(String.init)
    guard parts.count == 2 else { continue }
    let rule = parts[1]

    let result = ContentBlockerConverter().convertArray(
        rules: [rule],
        safariVersion: .safari16_4,
        advancedBlocking: true
    )
    let advanced = result.advancedRulesText ?? ""
    var scriptlets: [[String]] = []

    if lookup, let page = URL(string: parts[0]) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let webExtension = try WebExtension(containerURL: dir, version: .safari16_4)
        _ = try webExtension.buildFilterEngine(rules: advanced)
        let conf = webExtension.lookup(pageUrl: page, topUrl: nil)
        scriptlets = (conf?.scriptlets ?? []).map { [$0.name] + $0.args }
    } else {
        for converted in advanced.split(separator: "\n") {
            // The content starts after `#%#`, or `#@%#` in an exception.
            guard let marker = converted.range(of: "%#//scriptlet(") else { continue }
            let content = converted[converted.index(marker.lowerBound, offsetBy: 2)...]
            if let parsed = try? ScriptletParser.parse(cosmeticRuleContent: String(content)) {
                scriptlets.append([parsed.name] + parsed.args)
            }
        }
    }

    let out: [String: Any] = [
        "key": parts[0],
        "rule": rule,
        "errors": result.errorsCount,
        "advanced": advanced,
        "scriptlets": scriptlets,
    ]
    let data = try JSONSerialization.data(
        withJSONObject: out,
        options: [.sortedKeys, .withoutEscapingSlashes]
    )
    print(String(data: data, encoding: .utf8)!)
}
