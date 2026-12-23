//
//  ReadAloudPlayer.swift
//  Browser
//
//  Read Aloud (docs/engine.md, Reader): the Reader's article read out with the system's voices, one
//  utterance per paragraph, the paragraph being read marked on screen (`ReaderScript.mark`). It
//  reads in the article's language when the Apple TV has a voice for it, with the voice and speed
//  chosen in Settings > Reading, else the best voice (`ReadAloudVoices`). One reading at a time,
//  for the tab on screen: it stops when Reader closes, the tab shows another page, another tab is
//  shown or the tab closes.
//  The synthesizer keeps its own audio session, so the page media's session never cuts it off.
//

import AVFoundation
import BrowserCore
import NaturalLanguage
import Observation

@Observable
final class ReadAloudPlayer: NSObject {
    enum State: Equatable {
        case off, reading, paused
    }

    /// What happened when the reading was asked to start.
    enum Start: Equatable {
        case started
        /// Reader shows no blocks of text to read.
        case nothingToRead
        /// The Apple TV has no voice for the article's language (a BCP 47 tag).
        case noVoice(String)
    }

    private(set) var state = State.off
    /// The tab whose article is being read.
    @ObservationIgnored private(set) weak var tab: BrowserTab?
    /// Called after every change of `state`, for the page menu.
    @ObservationIgnored var onChange: (() -> Void)?

    @ObservationIgnored private let synthesizer = AVSpeechSynthesizer()
    /// Each paragraph's utterance, by its identity, and the utterances themselves, kept while they
    /// are queued so an identity is never reused for another one.
    @ObservationIgnored private var indexes: [ObjectIdentifier: Int] = [:]
    @ObservationIgnored private var queued: [AVSpeechUtterance] = []

    override init() {
        super.init()
        synthesizer.delegate = self
        synthesizer.usesApplicationAudioSession = false
    }

    /// Reads `tab`'s Reader article from its first block.
    func start(in tab: BrowserTab) async -> Start {
        stop()
        // A sample from Settings may still be speaking.
        _ = synthesizer.stopSpeaking(at: .immediate)
        guard let article = await tab.readerParagraphs(), !article.texts.isEmpty else { return .nothingToRead }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(String(article.texts.joined(separator: " ").prefix(2000)))
        let guess = recognizer.languageHypotheses(withMaximum: 1).first
        let language = ReadAloudVoice.language(
            declared: article.lang, detected: guess?.key.rawValue, confidence: guess?.value ?? 0,
            fallback: Locale.current.language.languageCode?.identifier ?? "en")
        let voices = ReadAloudVoices.installed()
        let settings = BrowserSettings.shared
        guard let chosen = ReadAloudVoices.voice(for: language, among: voices, settings: settings),
            let voice = AVSpeechSynthesisVoice(identifier: chosen.identifier)
        else {
            Diagnostics.log(.navigation, "Read Aloud: no voice for \(language) among \(voices.count)")
            return .noVoice(language)
        }
        let picked = settings.readAloudVoices[ReadAloudVoice.key(language)] == chosen.identifier
        Diagnostics.log(
            .navigation,
            "Read Aloud: \(article.texts.count) blocks in \(language), voice \(chosen.name) (\(chosen.language), quality \(chosen.quality), \(picked ? "chosen in Settings" : "best available")), speed \(settings.readAloudSpeed)%"
        )
        self.tab = tab
        for (index, text) in article.texts.enumerated() {
            let utterance = utterance(text, voice: voice, followsVoiceOver: !picked, settings: settings)
            utterance.postUtteranceDelay = 0.2
            indexes[ObjectIdentifier(utterance)] = index
            queued.append(utterance)
            synthesizer.speak(utterance)
        }
        set(.reading)
        return .started
    }

    /// Settings' Play Sample: a sentence in the language of `key` (`ReadAloudVoice.key`), with the
    /// voice and speed Read Aloud would read it with. It ends a reading first: two voices at once
    /// would be noise. False when the Apple TV has no voice for the language.
    func playSample(language key: String) -> Bool {
        stop()
        _ = synthesizer.stopSpeaking(at: .immediate)
        let settings = BrowserSettings.shared
        guard let chosen = ReadAloudVoices.voice(for: key, among: ReadAloudVoices.installed(), settings: settings),
            let voice = AVSpeechSynthesisVoice(identifier: chosen.identifier)
        else { return false }
        Diagnostics.log(
            .navigation,
            "Read Aloud: sample in \(key), voice \(chosen.name) (\(chosen.language), quality \(chosen.quality))")
        let picked = settings.readAloudVoices[key] == chosen.identifier
        synthesizer.speak(
            utterance(
                ReadAloudVoices.sample(for: key, voice: chosen), voice: voice, followsVoiceOver: !picked,
                settings: settings))
        return true
    }

    /// One block's utterance at the speed chosen in Settings. While VoiceOver is on, its voice and
    /// rate win over the app's defaults (`prefersAssistiveTechnologySettings`), but not over a
    /// voice or speed chosen in Settings > Reading.
    private func utterance(
        _ text: String, voice: AVSpeechSynthesisVoice, followsVoiceOver: Bool, settings: BrowserSettings
    ) -> AVSpeechUtterance {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.rate = ReadAloudSpeed.rate(settings.readAloudSpeed)
        if TestMode.muteMedia { utterance.volume = 0 }
        utterance.prefersAssistiveTechnologySettings =
            followsVoiceOver && settings.readAloudSpeed == ReadAloudSpeed.normal
        return utterance
    }

    /// Pauses a reading, or resumes a paused one.
    func toggle() {
        switch state {
        case .reading:
            _ = synthesizer.pauseSpeaking(at: .word)
            set(.paused)
        case .paused:
            _ = synthesizer.continueSpeaking()
            set(.reading)
        case .off:
            break
        }
    }

    /// Ends the reading and takes the mark away.
    func stop() {
        guard state != .off else { return }
        _ = synthesizer.stopSpeaking(at: .immediate)
        finish()
    }

    private func finish() {
        tab?.markReaderParagraph(-1)
        tab = nil
        indexes = [:]
        queued = []
        set(.off)
    }

    private func set(_ new: State) {
        guard new != state else { return }
        state = new
        onChange?()
    }

    private func started(_ id: ObjectIdentifier) {
        guard let index = indexes[id] else { return }
        tab?.markReaderParagraph(index)
    }

    private func finished(_ id: ObjectIdentifier) {
        guard let index = indexes[id], index == queued.count - 1 else { return }
        finish()
    }
}

extension ReadAloudPlayer: AVSpeechSynthesizerDelegate {
    // The synthesizer gives no queue for its delegate: each call hops to the main actor.
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in self?.started(id) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in self?.finished(id) }
    }
}
