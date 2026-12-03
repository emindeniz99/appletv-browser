import Foundation
import JavaScriptCore
import Testing

@testable import BrowserCore

/// The words the app matches on pages come from one file per language, and the page scripts
/// compare them with what the page says after folding both the same way. A file that does not
/// load, a fold in the page that differs from the one here, or a word that folds to nothing would
/// each make a language silently stop matching, or match every empty label.
@Suite struct PageWordsTests {
    private static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appending(path: "Sources/BrowserCore/PageWords")

    private static var lists: [(String, KeyPath<PageWords, [String]>)] {
        [
            ("skipIntro", \.skipIntro), ("skipRecap", \.skipRecap), ("skipAd", \.skipAd),
            ("nextEpisode", \.nextEpisode),
            ("countdownBefore", \.countdownBefore), ("seconds", \.seconds), ("playLabels", \.playLabels),
            ("notPlayLabels", \.notPlayLabels), ("spokenDot", \.spokenDot), ("favoritesFolders", \.favoritesFolders),
            ("privacyWords", \.privacyWords),
        ]
    }

    @Test("Every file in the folder loads, each named for its language: one that does not would drop a language")
    func everyFileLoads() throws {
        let files = try FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
        #expect(files.count >= 12)
        #expect(PageWords.all.count == files.count)
        #expect(Set(PageWords.all.map(\.language)) == Set(files.map { $0.deletingPathExtension().lastPathComponent }))
    }

    @Test("Each list says where its words come from, or why it is empty")
    func sources() {
        for words in PageWords.all {
            for (key, _) in Self.lists {
                #expect(!(words.sources[key] ?? "").isEmpty, "\(words.language) gives no source for \(key)")
            }
            #expect(Set(words.sources.keys) == Set(Self.lists.map(\.0)), "\(words.language) has stray sources")
        }
    }

    @Test("No word folds to nothing: an empty word would match every empty label or every text")
    func noEmptyWords() {
        // The spoken dot and the privacy words are matched as written, not folded: Chinese
        // dictation's "。" is a mark, and folds to nothing on purpose.
        let asWritten: Set<String> = ["spokenDot", "privacyWords"]
        for words in PageWords.all {
            for (key, list) in Self.lists {
                for word in words[keyPath: list] {
                    let compared =
                        asWritten.contains(key) ? word.trimmingCharacters(in: .whitespaces) : PageWords.fold(word)
                    #expect(!compared.isEmpty, "\(words.language) \(key): \(word)")
                }
            }
        }
    }

    @Test("A name means one kind only: no phrase is listed for two kinds in any two languages")
    func kindsDoNotOverlap() {
        var seen: [String: PageControl.Kind] = [:]
        for (kind, phrases) in PageControl.phrases {
            for phrase in phrases {
                #expect(seen[phrase] == nil || seen[phrase] == kind, "\(phrase) is both \(seen[phrase]!) and \(kind)")
                seen[phrase] = kind
            }
        }
    }

    @Test(
        "The page's fold is this fold, so a name the page lets through is the name compared here",
        arguments: [
            "İntroyu Atla", "Intro'yu atla", "Passer l’intro", "SKIP INTRO (5)", "Skip Ads ›", "Nächste Folge",
            "Пропустить заставку", "イントロをスキップ", "ビデオを再生する", "광고 건너뛰기", "跳过 片头", "Строка «Избранное»",
            "  Favoriler Çubuğu ", "Reproducir Vídeo", "Sıradaki Bölüm 5 sn",
        ])
    func foldMatchesThePage(text: String) throws {
        #expect(
            try Self.js("(\(PageWords.foldScript))(\(JavaScript.stringLiteral(text)))").toString()
                == PageWords.fold(text))
    }

    @Test("Every word of every list folds the same in the page")
    func everyWordFoldsTheSame() throws {
        let words = Self.lists.flatMap { PageWords.union($0.1) }
        let script = "\(PageWords.jsonArray(words)).map(\(PageWords.foldScript))"
        let folded = try #require(Self.js(script).toArray() as? [String])
        #expect(folded == words.map(PageWords.fold))
    }

    @Test("The page's first pass lets through every phrase the app takes, and leaves a sentence alone")
    func nameFilterKeepsEveryPhrase() throws {
        let phrases = PageControl.phrases.flatMap(\.1)
        let script = "\(PageWords.jsonArray(phrases)).map(\(PageControl.nameFilter))"
        let passed = try #require(Self.js(script).toArray() as? [Bool])
        #expect(passed.count == phrases.count && passed.allSatisfy { $0 })
        // A countdown passes here; the app reads it (`kind(named:)`).
        #expect(try Self.js("(\(PageControl.nameFilter))('Werbung überspringen 5 Sek.')").toBool())
        #expect(try !Self.js("(\(PageControl.nameFilter))('Saltar al contenido')").toBool())
        #expect(try !Self.js("(\(PageControl.nameFilter))('Überspringen')").toBool())
    }

    static func js(_ script: String) throws -> JSValue {
        let context = try #require(JSContext())
        let value = try #require(context.evaluateScript(script))
        #expect(context.exception == nil, "script threw: \(String(describing: context.exception))")
        return value
    }
}
