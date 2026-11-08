//
//  ConverterInput.swift
//  BrowserCore
//
//  The lines of a group's filter text as they go into AdGuard's converter. The converter runs in
//  the app on lists fetched from the internet, and three kinds of line crash it or its filter
//  engine (docs/audits/2026-11-07-safariconverterlib.md, findings 1 to 3); a crash there would
//  repeat at every refresh. Those lines are dropped here. No list we use has one.
//
//  A hiding rule whose selector WebKit cannot parse is routed here too (`hidingRule`): the
//  converter sends a `##` rule to WebKit's JSON unless it spots an Extended CSS operator at the
//  top level, joins up to 250 selectors of the same sites into one JSON rule, and WebKit drops a
//  rule whose selector list does not parse, with every selector joined into it. On the 2026-11-08
//  lists 344 such selectors took 520 valid ones with them (scripts/blocklists/compare.mts).
//

import Foundation

public enum ConverterInput {
    /// Longer lines are dropped: the engine recurses once per character of a domain or a
    /// shortcut, and fails on a string over 65,535 bytes. The longest line in the lists today
    /// is about 17,500 bytes.
    public static let maxLineBytes = 32 * 1024

    /// The scriptlet prefix of an AdGuard rule's content.
    static let scriptletPrefix = "//scriptlet("

    /// The non-empty lines of `text`, split on every kind of newline (as ConverterTool splits
    /// its input), without the lines the converter cannot take safely.
    public static func lines(from text: String) -> [String] {
        text.components(separatedBy: .newlines).compactMap { line in
            guard !line.isEmpty, isSafe(line) else { return nil }
            return hidingRule(line)
        }
    }

    /// uBO's operators that neither WebKit nor AdGuard's Extended CSS (2.3) has: a rule with one
    /// cannot work here.
    static let unsupportedOperators: Set<String> = [
        "if", "if-not", "matches-media", "matches-path", "matches-prop", "min-text-length", "others",
        "remove-attr", "remove-class", "shadow", "spath", "watch-attr", "-abp-properties",
    ]

    /// Extended CSS's operators, which WebKit's selector parser rejects wherever they appear.
    static let extendedOperators: Set<String> = [
        "has-text", "contains", "-abp-contains", "-abp-has", "matches-css", "matches-css-before",
        "matches-css-after", "matches-attr", "matches-property", "xpath", "nth-ancestor", "upward", "remove",
    ]

    /// `line` as it should reach the converter when it is an element hiding rule (`##`, `#@#`)
    /// whose selector WebKit cannot parse. With the Extended CSS marker (`#?#`, `#@?#`) when its
    /// operators are Extended CSS's, even nested (`:has(span:matches-css-before(…))`), or it nests
    /// `:has()` (CSS does not allow that; Extended CSS does it itself). As a CSS rule (`#$#`, or
    /// `#$?#` for Extended CSS and `remove: true`) when it is Adblock Plus's `##selector { style }`,
    /// which uBO reads that way too. Nil when it uses an operator only uBO has, or is uBO's HTML
    /// filtering (`##^`). Every other line comes back unchanged.
    public static func hidingRule(_ line: String) -> String? {
        guard line.contains("#"), let marker = hidingMarker(in: line) else { return line }
        let content = line[marker.upperBound...]
        if content.hasPrefix("+js(") || content.contains(":style(") { return line }
        if content.hasPrefix("^") { return nil }
        let scan = scanSelector(content)
        if !scan.operators.isDisjoint(with: unsupportedOperators) { return nil }
        let extended = !scan.operators.isDisjoint(with: extendedOperators) || scan.nestedHas
        let exception = line[marker] == "#@#"
        if let style = scan.style {
            let remove = content[style...].replacingOccurrences(of: " ", with: "").contains("remove:true")
            let replacement = (exception ? "#@$" : "#$") + (extended || remove ? "?#" : "#")
            return line.replacingCharacters(in: marker, with: replacement)
        }
        guard extended else { return line }
        return line.replacingCharacters(in: marker, with: exception ? "#@?#" : "#?#")
    }

    /// The first `##` or `#@#` that follows a cosmetic rule's domain list (nothing, or hostnames
    /// with `~`, `*`, `.`, `-` and `,`; after AdGuard's `[$…]` modifiers, if any), so a `#` in a
    /// network rule's address is not taken for one.
    static func hidingMarker(in line: String) -> Range<String.Index>? {
        var start = line.startIndex
        if line.hasPrefix("[$") {
            guard let close = line.firstIndex(of: "]") else { return nil }
            start = line.index(after: close)
        }
        guard let hash = line[start...].firstIndex(of: "#"),
            line[start..<hash].allSatisfy({ $0.isLetter || $0.isNumber || ".-_~*,".contains($0) })
        else { return nil }
        for marker in ["##", "#@#"] where line[hash...].hasPrefix(marker) {
            return hash..<line.index(hash, offsetBy: marker.count)
        }
        return nil
    }

    /// What a selector uses, outside attribute selectors and strings: the names of its functional
    /// pseudo-classes (`:name(`), whether one `:has()` sits inside another, and where a trailing
    /// `{ style }` block starts.
    static func scanSelector<S: StringProtocol>(_ selector: S) -> (
        operators: Set<String>, nestedHas: Bool, style: S.Index?
    ) {
        var names: Set<String> = []
        var nestedHas = false
        var style: S.Index?
        var open: [String?] = []  // the pseudo-class each open parenthesis belongs to
        var quote: Character?
        var brackets = 0
        var index = selector.startIndex
        while index < selector.endIndex {
            let character = selector[index]
            if character == "\\" {
                index = selector.index(after: index)
                if index < selector.endIndex { index = selector.index(after: index) }
                continue
            }
            if let current = quote {
                if character == current { quote = nil }
            } else if character == "\"" || character == "'" {
                quote = character
            } else if character == "[" {
                brackets += 1
            } else if character == "]" {
                brackets = max(0, brackets - 1)
            } else if brackets == 0, character == "(" {
                open.append(nil)
            } else if brackets == 0, character == ")" {
                _ = open.popLast()
            } else if brackets == 0, open.isEmpty, character == "{", style == nil {
                style = index
            } else if character == ":", brackets == 0 {
                var end = selector.index(after: index)
                while end < selector.endIndex, selector[end] == ":" { end = selector.index(after: end) }
                let start = end
                while end < selector.endIndex, selector[end].isLetter || selector[end].isNumber || selector[end] == "-"
                {
                    end = selector.index(after: end)
                }
                if end > start, end < selector.endIndex, selector[end] == "(" {
                    let name = String(selector[start..<end]).lowercased()
                    names.insert(name)
                    if name == "has", open.contains("has") { nestedHas = true }
                    open.append(name)
                    index = selector.index(after: end)
                    continue
                }
            }
            index = selector.index(after: index)
        }
        let trimmed = selector.trimmingCharacters(in: .whitespaces)
        return (names, nestedHas, trimmed.hasSuffix("}") ? style : nil)
    }

    /// False for a line the converter or its engine would crash on:
    /// - one longer than `maxLineBytes`;
    /// - one starting with `[` but not `[$`: the converter reads a cosmetic rule's
    ///   `[$domain=…]` options two bytes in before checking the length, so `[##.ad` traps
    ///   (an `[Adblock Plus 2.0]` banner goes too; it is not a rule);
    /// - an AdGuard scriptlet rule whose content does not end with `)`: the parser takes the
    ///   arguments up to the last byte, so a bare `#%#//scriptlet(` makes an inverted range.
    public static func isSafe(_ line: String) -> Bool {
        guard line.utf8.count <= maxLineBytes else { return false }
        if line.hasPrefix("["), !line.hasPrefix("[$") { return false }
        for marker in ["#%#", "#@%#"] {
            if let range = line.range(of: marker + scriptletPrefix) {
                let content = line[range.lowerBound...].dropFirst(marker.count)
                guard isWellFormedScriptlet(content) else { return false }
            }
        }
        return true
    }

    /// True when `content` (a rule's content after `#%#`) is a scriptlet call the parser can
    /// read: the prefix, at least one character, and a closing `)`.
    public static func isWellFormedScriptlet<S: StringProtocol>(_ content: S) -> Bool {
        content.hasPrefix(scriptletPrefix) && content.utf8.count > scriptletPrefix.utf8.count
            && content.hasSuffix(")")
    }
}
