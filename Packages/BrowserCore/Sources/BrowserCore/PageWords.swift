//
//  PageWords.swift
//  BrowserCore
//
//  The words the app matches on web pages, in an imported bookmarks file and in what Siri hands it,
//  one file per language in `PageWords/<lang>.json` (docs/localization.md, Words matched on
//  pages; where each word comes from: docs/research/2026-12-03-page-words-per-language.md). They
//  follow the page's, the file's or Siri's language, not the app's, so every list is read in every
//  language at once: a German site says "Intro überspringen" whatever the app's language is.
//  `lint:strings` fails while a shipped language has no file, or a file lacks a list or its source.
//

import Foundation

/// One language's words. Every list is in every file; an empty one says why in `sources`.
public struct PageWords: Decodable, Sendable, Equatable {
    /// The catalogs' code for the language ("de", "pt-BR", "zh-Hans").
    public var language: String
    /// A site's own Skip Intro, Skip Recap, Skip Ad and Next Episode controls (`PageControl`).
    public var skipIntro: [String]
    public var skipRecap: [String]
    public var skipAd: [String]
    public var nextEpisode: [String]
    /// A countdown after such a control's name: a word before the number ("in 5"), and the units
    /// after it ("5 s", "5 Sekunden").
    public var countdownBefore: [String]
    public var seconds: [String]
    /// A player's play control, and controls near one that are not it, by a whole `aria-label`
    /// or `title` (`PageFunctions.looksLikePlayControl`).
    public var playLabels: [String]
    public var notPlayLabels: [String]
    /// How dictation writes the dot of a spoken address: the word, or the mark it becomes
    /// (`SpokenInput.address`).
    public var spokenDot: [String]
    /// Safari's names for its Favorites folder in an exported bookmarks file (`BookmarkFile`).
    public var favoritesFolders: [String]
    /// Words in the text of a consent banner, matched inside the text: a bar that has one stays
    /// when Reading hides fixed bars (`ReadingScript.mustKeep`).
    public var privacyWords: [String]
    /// Where each list's words come from, or why it is empty, by the list's key.
    public var sources: [String: String]
}

extension PageWords {
    /// Every language's words, read once from the package's `PageWords` folder, in the order of the
    /// files' names.
    public static let all: [PageWords] = load()

    static func load() -> [PageWords] {
        guard let folder = Bundle.module.url(forResource: "PageWords", withExtension: nil),
            let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        else { return [] }
        return files.filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
            .compactMap { url in
                (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(PageWords.self, from: $0) }
            }
    }

    /// One list in every language, each word once, in the files' order.
    static func union(_ list: KeyPath<PageWords, [String]>) -> [String] {
        var seen = Set<String>()
        return all.flatMap { $0[keyPath: list] }.filter { seen.insert($0).inserted }
    }

    /// Text as the lists compare it: lowercased, without accents or other combining marks, with
    /// Turkish's dotless ı read as i, apostrophes dropped ("Intro'yu", "l’intro") and every run of
    /// characters that are not letters or digits as one space. `foldScript` does the same in a page.
    public static func fold(_ text: String) -> String {
        let mapped = text.replacingOccurrences(of: "ı", with: "i").replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "’", with: "")
        let decomposed = mapped.decomposedStringWithCanonicalMapping.lowercased().decomposedStringWithCanonicalMapping
        var out = ""
        var space = false
        for scalar in decomposed.unicodeScalars {
            switch scalar.properties.generalCategory {
            case .nonspacingMark, .spacingMark, .enclosingMark:
                continue
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter, .decimalNumber,
                .letterNumber, .otherNumber:
                if space, !out.isEmpty { out.append(" ") }
                out.unicodeScalars.append(scalar)
                space = false
            default:
                space = true
            }
        }
        return out
    }

    /// `function(text) -> string`: `fold` in JavaScript, for the page scripts that compare a
    /// control's name with the folded lists.
    public static let foldScript = #"""
        function(s) {
          return String(s || '').replace(/ı/g, 'i').replace(/['’]/g, '').normalize('NFD').toLowerCase()
            .normalize('NFD').replace(/\p{M}/gu, '').replace(/[^\p{L}\p{N}]+/gu, ' ').trim();
        }
        """#

    /// `words` as a JavaScript array literal.
    static func jsonArray(_ words: [String]) -> String {
        guard let data = try? JSONEncoder().encode(words), let text = String(data: data, encoding: .utf8) else {
            return "[]"
        }
        return text
    }
}
