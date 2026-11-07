//
//  ConverterInput.swift
//  BrowserCore
//
//  The lines of a group's filter text as they go into AdGuard's converter. The converter runs in
//  the app on lists fetched from the internet, and three kinds of line crash it or its filter
//  engine (docs/audits/2026-11-07-safariconverterlib.md, findings 1 to 3); a crash there would
//  repeat at every refresh. Those lines are dropped here. No list we use has one.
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
        text.components(separatedBy: .newlines).filter { !$0.isEmpty && isSafe($0) }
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
