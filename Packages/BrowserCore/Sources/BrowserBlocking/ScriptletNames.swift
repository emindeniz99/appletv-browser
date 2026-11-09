//
//  ScriptletNames.swift
//  BrowserBlocking
//
//  Every scriptlet call of the advanced rules, written one way. uBO and AdGuard pair a scriptlet
//  exception with its rule by the scriptlet and its arguments, whatever alias or quotes either is
//  written with. The vendored engine pairs them by text (`RuleFactory.filterOutExceptions`), and
//  the converter keeps each rule's own alias: `#@#+js(set, a, b)` became
//  `//scriptlet("ubo-set", "a", "b")` and its rule `+js(set-constant, a, b)`
//  `//scriptlet("ubo-set-constant", "a", "b")`, so the scriptlet still ran on the excepted site
//  (docs/bugs/2026-11-08-scriptlet-exception-alias.md). The converter's output is rewritten here,
//  so the vendored code stays as it is.
//

import BrowserCore
import ContentBlockerConverter

public enum ScriptletNames {
    /// `text` (the converter's advanced rules, one per line) with each line through `canonical`.
    public static func canonical(text: String, library: ScriptletLibrary) -> String {
        text.components(separatedBy: "\n").map { canonical($0, library: library) }.joined(separator: "\n")
    }

    /// `line` (one rule as the converter writes it) with its scriptlet call written
    /// `//scriptlet("<name>", "<argument>", …)`: the name is the library's first one for that
    /// scriptlet (`ScriptletLibrary.canonicalName`), each argument quoted as the converter quotes
    /// uBO's. Unchanged when the line is no scriptlet rule, the library does not have the name, or
    /// the call written that way would not parse back to the same arguments.
    public static func canonical(_ line: String, library: ScriptletLibrary) -> String {
        guard
            let marker = ["#%#", "#@%#"].lazy.compactMap({ line.range(of: $0 + ScriptletParser.SCRIPTLET_MASK) })
                .first
        else { return line }
        let start = line.index(marker.upperBound, offsetBy: -ScriptletParser.SCRIPTLET_MASK.count)
        let content = String(line[start...])
        // The parser traps on a bare "//scriptlet(" (audit finding 2); check first.
        guard ConverterInput.isWellFormedScriptlet(content),
            let call = try? ScriptletParser.parse(cosmeticRuleContent: content),
            let name = library.canonicalName(call.name)
        else { return line }
        let rewritten = "//scriptlet(" + ([name] + call.args).map(quoted).joined(separator: ", ") + ")"
        guard rewritten != content, let check = try? ScriptletParser.parse(cosmeticRuleContent: rewritten),
            check.name == name, check.args == call.args
        else { return line }
        return line[..<start] + rewritten
    }

    /// `value` quoted as the vendored converter quotes a uBO argument
    /// (`RuleConverter.quotedScriptletArgument`, our local change there, internal to it): in double
    /// quotes unless it has double quotes and no single ones, each quote of that kind escaped.
    static func quoted(_ value: String) -> String {
        let quote: Character = value.contains("\"") && !value.contains("'") ? "'" : "\""
        var result = String(quote)
        for character in value {
            if character == quote { result.append("\\") }
            result.append(character)
        }
        result.append(quote)
        return result
    }
}
