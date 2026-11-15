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
        /// BCP 47, as the system writes it: "en-US", "tr-TR".
        public var language: String
        /// 1 default, 2 enhanced, 3 premium (AVSpeechSynthesisVoiceQuality's raw values).
        public var quality: Int

        public init(identifier: String, language: String, quality: Int) {
            self.identifier = identifier
            self.language = language
            self.quality = quality
        }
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

    /// The best voice for `language` among `voices`, or nil when the system has none for it: one for
    /// the same language and region first ("tr-TR"), then the same language ("en-GB" for "en-US",
    /// preferring `preferredRegion`, the viewer's own), and among equals the better quality. A
    /// voice of another language would read the text as gibberish, so none is given instead.
    public static func choose(for language: String, from voices: [Voice], preferredRegion: String? = nil) -> Voice? {
        let wanted = clean(language)
        let wantedBase = base(wanted)
        let region = preferredRegion?.uppercased()
        func rank(_ voice: Voice) -> (Int, Int, Int)? {
            let tag = clean(voice.language)
            guard base(tag) == wantedBase else { return nil }
            let exact = tag == wanted ? 2 : 0
            let regional = region.map { tag.hasSuffix("-" + $0) } == true ? 1 : 0
            return (exact, regional, voice.quality)
        }
        return voices.compactMap { voice in rank(voice).map { (voice, $0) } }
            .max { $0.1 < $1.1 }?.0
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
