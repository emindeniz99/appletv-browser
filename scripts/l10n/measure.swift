// Width in points of a label in the system font, as tvOS draws it: the way to know before a build
// whether a translation fits a fixed-width row. Core Text shapes the text and falls back to the
// system's CJK fonts, which a width table read from SF Pro alone cannot do. Adapted from the pt-BR
// translator's measure.swift (docs/research/2026-12-02-localization-follow-ups.md).
//
//   swift scripts/l10n/measure.swift <points> "text" ["text" ...]
//   swift scripts/l10n/measure.swift - < lines        one "<points><tab><text>" per line (l10n.py)
//
// Prints one line per text: the width in points, then the text. The font is SF at Medium, the weight
// of every tvOS text style (DESIGN.md, Typography): Body 29 pt, Callout 31, Caption 1 25, Caption 2 23.

import AppKit
import CoreText

func width(_ text: String, _ size: CGFloat) -> Double {
    let font = NSFont.systemFont(ofSize: size, weight: .medium)
    let attributed = NSAttributedString(string: text, attributes: [.font: font])
    return CTLineGetTypographicBounds(CTLineCreateWithAttributedString(attributed), nil, nil, nil)
}

let arguments = Array(CommandLine.arguments.dropFirst())
if arguments == ["-"] {
    // A batch from standard input, so a lint measures every label with one start of Swift. A text's
    // tabs and newlines are written as \t and \n.
    while let line = readLine() {
        let parts = line.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2, let size = Double(parts[0]) else { continue }
        let text = String(parts[1]).replacingOccurrences(of: "\\n", with: "\n")
            .replacingOccurrences(of: "\\t", with: "\t")
        print(String(format: "%.1f", width(text, CGFloat(size))))
    }
    exit(0)
}
guard arguments.count >= 2, let size = Double(arguments[0]) else {
    FileHandle.standardError.write(Data("usage: measure.swift <points> \"text\" [\"text\" ...]\n".utf8))
    exit(2)
}
for text in arguments.dropFirst() {
    print(String(format: "%7.1f  %@", width(text, CGFloat(size)), text))
}
