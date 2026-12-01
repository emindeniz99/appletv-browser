// Width in points of a label in the system font, as tvOS draws it: the way to know before a build
// whether a translation fits a fixed-width row. Core Text shapes the text and falls back to the
// system's CJK fonts, which a width table read from SF Pro alone cannot do. Adapted from the pt-BR
// translator's measure.swift (docs/research/2026-12-02-localization-follow-ups.md).
//
//   swift scripts/l10n/measure.swift <points> "text" ["text" ...]
//
// Prints one line per text: the width in points, then the text. tvOS's Body is 29 pt and its Caption
// 25 pt; a page menu row is 536 pt wide (docs/localization.md, Known layout limits).

import CoreText
import Foundation

func width(_ text: String, _ size: CGFloat) -> Double {
    let font = CTFontCreateUIFontForLanguage(.system, size, nil)!
    let attributed = NSAttributedString(
        string: text, attributes: [kCTFontAttributeName as NSAttributedString.Key: font])
    return CTLineGetTypographicBounds(CTLineCreateWithAttributedString(attributed), nil, nil, nil)
}

let arguments = Array(CommandLine.arguments.dropFirst())
guard arguments.count >= 2, let size = Double(arguments[0]) else {
    FileHandle.standardError.write(Data("usage: measure.swift <points> \"text\" [\"text\" ...]\n".utf8))
    exit(2)
}
for text in arguments.dropFirst() {
    print(String(format: "%7.1f  %@", width(text, CGFloat(size)), text))
}
