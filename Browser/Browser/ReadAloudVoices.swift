//
//  ReadAloudVoices.swift
//  Browser
//
//  Read Aloud's voices as the Apple TV has them (docs/engine.md, Read Aloud): the system's list
//  as BrowserCore's `ReadAloudVoice` reads it, the voice for a language by the viewer's choice in
//  Settings > Reading > Voices or else the best one, and the names Settings gives voices and
//  languages. On tvOS 27.2 the simulator lists 68 voices, all of default quality
//  ("super-compact"); a voice's quality is named only when it is better than that.
//

import AVFoundation
import BrowserCore
import Foundation
import Observation
import UIKit

enum ReadAloudVoices {
    /// Every voice the system offers apps. Observable: what reads it follows the voices the system adds
    /// or removes.
    static func installed() -> [ReadAloudVoice.Voice] { InstalledVoices.shared.voices }

    /// The voice to read `language` with: the one chosen for it in Settings while the Apple TV
    /// still has it, else the best (`ReadAloudVoice.choose`).
    static func voice(
        for language: String, among voices: [ReadAloudVoice.Voice], settings: BrowserSettings
    ) -> ReadAloudVoice.Voice? {
        ReadAloudVoice.choose(
            for: language, from: voices, preferredRegion: Locale.current.region?.identifier,
            systemDefault: AVSpeechSynthesisVoice(language: language)?.identifier,
            chosen: settings.readAloudVoices[ReadAloudVoice.key(language)])
    }

    /// Settings > Reading > Voices' languages: the Apple TV's own first, then the others by name.
    static func languages(_ voices: [ReadAloudVoice.Voice]) -> [(key: String, voices: [ReadAloudVoice.Voice])] {
        ReadAloudVoice.languages(voices, own: ownLanguage, name: languageName)
    }

    /// The Apple TV's language, as Read Aloud keeps choices for it ("en").
    static var ownLanguage: String {
        ReadAloudVoice.key(Locale.current.language.languageCode?.identifier ?? "en")
    }

    /// The quality in words, when it is better than default: "Enhanced", "Premium".
    static func qualityName(_ quality: Int) -> String? {
        switch quality {
        case ReadAloudVoice.Quality.premium...: String(localized: "Premium", comment: "A speech voice's quality")
        case ReadAloudVoice.Quality.enhanced: String(localized: "Enhanced", comment: "A speech voice's quality")
        default: nil
        }
    }

    /// A voice as Settings lists it: "Samantha", "Daniel, United Kingdom" where the language has
    /// voices of several regions, "Ava (Premium)".
    static func name(of voice: ReadAloudVoice.Voice, regionShown: Bool) -> String {
        var name = voice.name
        if regionShown, let code = ReadAloudVoice.region(of: voice),
            let region = Locale.current.localizedString(forRegionCode: code)
        {
            name = String(localized: "\(name), \(region)", comment: "A speech voice and its region")
        }
        if let quality = qualityName(voice.quality) {
            name = String(localized: "\(name) (\(quality))", comment: "A speech voice and its quality")
        }
        return name
    }

    /// A language by its key ("tr"), in the Apple TV's language: "Turkish".
    static func languageName(_ key: String) -> String {
        Locale.current.localizedString(forLanguageCode: key)?.localizedCapitalized ?? key
    }

    /// What Play Sample says in the language of `key`: a sentence in the app's own languages, the
    /// language's own name and the voice's elsewhere, since the app has no other translations.
    static func sample(for key: String, voice: ReadAloudVoice.Voice) -> String {
        if let path = Bundle.main.path(forResource: key, ofType: "lproj"), let bundle = Bundle(path: path) {
            return String(
                localized: "This is how Read Aloud reads an article to you.", bundle: bundle,
                comment: "Read Aloud's sample, read in the voice's language")
        }
        let language = Locale(identifier: key).localizedString(forLanguageCode: key) ?? key
        return "\(language). \(voice.name)."
    }
}

/// The system's list of voices, which takes an Apple TV 120 ms to answer: asked once, and again after
/// the system says that it changed, or the app comes back from where it may have changed. Its voices are
/// named and sorted by the Apple TV's region and language, so a change of those counts too.
@Observable private final class InstalledVoices {
    static let shared = InstalledVoices()

    private var changes = 0
    @ObservationIgnored private var kept: [ReadAloudVoice.Voice]?

    private init() {
        Self.observe([
            AVSpeechSynthesizer.availableVoicesDidChangeNotification, UIApplication.willEnterForegroundNotification,
            NSLocale.currentLocaleDidChangeNotification,
        ])
    }

    /// Notification Center calls back outside the main actor as far as Swift knows, so the closure is
    /// made in a `nonisolated` function.
    nonisolated private static func observe(_ names: [Notification.Name]) {
        for name in names {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { shared.changed() }
            }
        }
    }

    private func changed() {
        kept = nil
        changes += 1
    }

    var voices: [ReadAloudVoice.Voice] {
        _ = changes
        if let kept { return kept }
        let voices = AVSpeechSynthesisVoice.speechVoices().map {
            ReadAloudVoice.Voice(
                identifier: $0.identifier, name: $0.name, language: $0.language, quality: $0.quality.rawValue,
                isNovelty: $0.voiceTraits.contains(.isNoveltyVoice))
        }
        kept = voices
        return voices
    }
}
