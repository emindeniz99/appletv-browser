//
//  ReadAloud.swift
//  BrowserCore
//
//  Read Aloud (DESIGN.md, The page menu; docs/engine.md, Reader): the Reader's article read out with
//  the system's voices (AVSpeechSynthesizer, in the app), a paragraph at a time, the one being read
//  marked on screen. Here: which language and voice it reads with, and what the remote's Play/Pause
//  does while it is on.
//

import Foundation

/// The language Read Aloud reads the article in, and the voice for it.
public enum ReadAloudVoice {
    /// A voice the system has, as AVSpeechSynthesisVoice describes it.
    public struct Voice: Equatable, Sendable {
        public var identifier: String
        /// The voice's own name: "Samantha", "Yelda".
        public var name: String
        /// BCP 47, as the system writes it: "en-US", "tr-TR".
        public var language: String
        /// 1 default, 2 enhanced, 3 premium (AVSpeechSynthesisVoiceQuality's raw values).
        public var quality: Int
        /// A sound effect, not a voice to read with: Bubbles, Bells, Zarvox
        /// (`AVSpeechSynthesisVoice.Traits.isNoveltyVoice`).
        public var isNovelty: Bool

        public init(identifier: String, name: String = "", language: String, quality: Int, isNovelty: Bool = false) {
            self.identifier = identifier
            self.name = name
            self.language = language
            self.quality = quality
            self.isNovelty = isNovelty
        }
    }

    /// AVSpeechSynthesisVoiceQuality's raw values.
    public enum Quality {
        public static let standard = 1
        public static let enhanced = 2
        public static let premium = 3
    }

    /// How sure the language detector must be before it overrides what the page declares. Pages
    /// copied from a template often keep `lang="en"` over text in another language; a detector this
    /// sure on a few hundred characters is right far more often than such a page.
    public static let detectionOverrides = 0.9

    /// The language to read in: the page's own `lang` (Readability's, else the root's), unless the
    /// detector is sure of another one on the article's text; the detector's when the page names
    /// none; else `fallback`, the app's language. Only the language counts, not the region: "en-GB"
    /// declared and "en" detected keeps "en-GB".
    public static func language(
        declared: String?, detected: String?, confidence: Double, fallback: String
    ) -> String {
        let declared = declared.map(clean).flatMap { $0.isEmpty ? nil : $0 }
        let detected = detected.map(clean).flatMap { $0.isEmpty ? nil : $0 }
        if let declared {
            if let detected, base(detected) != base(declared), confidence >= detectionOverrides { return detected }
            return declared
        }
        return detected ?? clean(fallback)
    }

    /// The voice to read `language` with: the one the viewer chose for the language in Settings
    /// (`chosen`, a voice identifier) while the Apple TV still has it, else the best one. The best
    /// is premium, then enhanced, then default quality, and among equals one for the same region
    /// ("tr-TR"), then the viewer's region (`preferredRegion`), then the system's own default for
    /// the language (`systemDefault`, Samantha for English). Quality comes before region: an
    /// enhanced British voice reads an American page far better than a compact American one.
    /// Novelty voices are never picked by themselves. A voice of another language would read the
    /// text as gibberish, so there is none then.
    public static func choose(
        for language: String, from voices: [Voice], preferredRegion: String? = nil, systemDefault: String? = nil,
        chosen: String? = nil
    ) -> Voice? {
        let wanted = clean(language)
        let wantedKey = key(wanted)
        if let chosen, let voice = voices.first(where: { $0.identifier == chosen && key($0.language) == wantedKey }) {
            return voice
        }
        let region = preferredRegion?.uppercased()
        func rank(_ voice: Voice) -> (Int, Int, Int, Int) {
            let tag = clean(voice.language)
            let exact = tag == wanted ? 1 : 0
            let regional = region.map { tag.hasSuffix("-" + $0) } == true ? 1 : 0
            return (voice.quality, exact, regional, voice.identifier == systemDefault ? 1 : 0)
        }
        return readingVoices(voices).filter { key($0.language) == wantedKey }.max { rank($0) < rank($1) }
    }

    /// The key a viewer's choice of voice is kept under in Settings: the language without its
    /// region ("en" for "en-GB"), so one choice covers every English page. Cantonese is its own
    /// language to the system ("yue-HK"), so it keeps its own choice.
    public static func key(_ language: String) -> String { base(language) }

    /// Settings > Reading > Voices: each language the Apple TV has a voice for (by `key`), the
    /// Apple TV's own (`own`) first and the others by `name` (the language's name on screen), each
    /// with its voices best first (quality, then name). Novelty voices are left out: they are
    /// sound effects, not voices to read an article with.
    public static func languages(
        _ voices: [Voice], own: String, name: (String) -> String
    ) -> [(key: String, voices: [Voice])] {
        let own = key(own)
        return Dictionary(grouping: readingVoices(voices)) { key($0.language) }
            .map { language, voices in
                let sorted = voices.sorted { a, b in
                    if a.quality != b.quality { return a.quality > b.quality }
                    return (a.name, a.language) < (b.name, b.language)
                }
                return (key: language, voices: sorted)
            }
            .sorted { a, b in
                if (a.key == own) != (b.key == own) { return a.key == own }
                return name(a.key).localizedStandardCompare(name(b.key)) == .orderedAscending
            }
    }

    /// Whether a language's voices are of more than one region, so each needs its region named
    /// ("Daniel, United Kingdom") to be told apart.
    public static func needsRegion(_ voices: [Voice]) -> Bool {
        Set(voices.map { clean($0.language) }).count > 1
    }

    /// The region of a voice's language ("GB" for "en-GB"; "001" for Arabic's world region), if any.
    public static func region(of voice: Voice) -> String? {
        let parts = clean(voice.language).split(separator: "-")
        return parts.count > 1 ? String(parts[1]) : nil
    }

    private static func readingVoices(_ voices: [Voice]) -> [Voice] {
        voices.filter { !$0.isNovelty }
    }

    /// "en_us" and "EN-us" as "en-US": the language in lower case, a region in upper case.
    static func clean(_ tag: String) -> String {
        let parts = tag.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "_", with: "-")
            .split(separator: "-").map(String.init)
        guard let first = parts.first else { return "" }
        let rest = parts.dropFirst().map { $0.count == 2 ? $0.uppercased() : $0 }
        return ([first.lowercased()] + rest).joined(separator: "-")
    }

    static func base(_ tag: String) -> String {
        String(clean(tag).split(separator: "-").first ?? "")
    }
}

/// Settings > Read Aloud > Speed: a few steps around the voice's natural speed, kept as a
/// percentage of it. AVSpeechUtterance's rate is not a speed: it runs from 0 to 1 with 0.5 the
/// natural one, slows little below it and speeds up steeply above it. Rendered with `write` in the
/// tvOS 27.2 simulator (Samantha, super-compact; Yelda alike), one sentence took 6.81 s at 0.5,
/// 8.16 s at 0.30 (0.83 times the speed), 7.48 s at 0.40 (0.91), 6.31 s at 0.52 (1.08), 5.51 s at
/// 0.54 (1.24) and 4.53 s at 0.59 (1.50). So each step names the speed and keeps the rate that
/// measured closest to it.
public enum ReadAloudSpeed {
    public static let normal = 100

    /// Each step: its speed in percent of the natural one, and the utterance rate that gives it.
    public static let steps: [(percent: Int, rate: Float)] = [
        (80, 0.30), (90, 0.40), (100, 0.50), (110, 0.52), (125, 0.54), (150, 0.59),
    ]

    public static var levels: [Int] { steps.map(\.percent) }

    /// The utterance rate for `percent` (its nearest step).
    public static func rate(_ percent: Int) -> Float {
        let level = nearest(percent)
        return steps.first { $0.percent == level }?.rate ?? 0.5
    }

    /// The step closest to `percent`: a stored value from a build with other steps, a backup.
    public static func nearest(_ percent: Int) -> Int {
        levels.min { abs($0 - percent) < abs($1 - percent) } ?? normal
    }
}

/// What the remote's Play/Pause does while Read Aloud is on (reading or paused): it pauses and
/// resumes the reading, as it does a video playing in the page, and as every audio app on the TV
/// does; pressed twice within half a second it raises the toolbar instead, with the reading as it
/// was, as two presses over page media do (`MediaDoublePress`). With Read Aloud off, Play/Pause is
/// the toolbar's cycle as on any page.
public struct ReadAloudPress: Sendable {
    public enum Outcome: Equatable, Sendable {
        /// Pause the reading, or resume it.
        case toggle
        /// The second press of two: put back what the first did, and take the Play/Pause cycle's
        /// next step.
        case undoAndToolbar
    }

    /// The same half second as over page media.
    public static let window = MediaDoublePress.window

    private var last: Double?

    public init() {}

    /// A Play/Pause press at `time` (seconds) while Read Aloud is on.
    public mutating func press(at time: Double) -> Outcome {
        if let last, time - last >= 0, time - last <= Self.window {
            self.last = nil
            return .undoAndToolbar
        }
        last = time
        return .toggle
    }
}
