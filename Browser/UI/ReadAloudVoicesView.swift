//
//  ReadAloudVoicesView.swift
//  Browser
//
//  Settings > Reading > Voices (docs/engine.md, Read Aloud): a choice row for each language the
//  Apple TV has voices for, the Apple TV's own language first. Each offers Best Available, the
//  default, and every installed voice of the language with its quality in words where it is
//  better than default. Play/Pause on a row reads a sample with that language's voice, as tvOS's
//  own VoiceOver voice list does. The list follows voices the system adds or removes.
//

import AVFoundation
import BrowserCore
import SwiftUI

struct ReadAloudVoicesView: View {
    @Bindable var settings: BrowserSettings
    /// Plays a sample in a language (its `ReadAloudVoice.key`); false when there is no voice.
    let onSample: (String) -> Bool

    @State private var voices = ReadAloudVoices.installed()
    @Environment(ChoiceStepper.self) private var stepper
    /// The language whose row has focus, for Play/Pause.
    @FocusState private var focusedLanguage: String?

    var body: some View {
        Form {
            Section {
                ForEach(ReadAloudVoices.languages(voices), id: \.key) { language in
                    row(language.key, voices: language.voices)
                }
            } footer: {
                FormNote {
                    Text(
                        "Press Play/Pause on a language to hear its voice. Only the voices on this Apple TV are listed."
                    )
                }
            }
        }
        // On the Form: a row's own handler never gets the press, which its cell takes.
        .onPlayPauseCommand {
            if let focusedLanguage { _ = onSample(focusedLanguage) }
        }
        .onMoveCommand { direction in
            switch direction {
            case .left: stepper.step?(-1)
            case .right: stepper.step?(1)
            default: break
            }
        }
        .panelPage("Voices", picture: .symbol(SettingsPage.reading.symbol))
        .onReceive(NotificationCenter.default.publisher(for: AVSpeechSynthesizer.availableVoicesDidChangeNotification))
        { _ in
            voices = ReadAloudVoices.installed()
        }
    }

    private func row(_ key: String, voices: [ReadAloudVoice.Voice]) -> some View {
        let regionShown = ReadAloudVoice.needsRegion(voices)
        let best = ReadAloudVoice.choose(
            for: key, from: voices, preferredRegion: Locale.current.region?.identifier,
            systemDefault: AVSpeechSynthesisVoice(language: key)?.identifier)
        let bestName = best.map { ReadAloudVoices.name(of: $0, regionShown: regionShown) } ?? ""
        let choices: [(String, String)] =
            [(String(localized: "Best Available", comment: "Read Aloud's voice: the best one installed"), "")]
            + voices.map { (ReadAloudVoices.name(of: $0, regionShown: regionShown), $0.identifier) }
        return ChoiceRow(
            LocalizedStringKey(ReadAloudVoices.languageName(key)), selection: selection(key, voices: voices),
            choices: choices, about: "Best Available is \(bestName). Press Play/Pause to hear the voice."
        )
        .focused($focusedLanguage, equals: key)
        .accessibilityIdentifier(SettingsCatalog.readAloudVoicePrefix + key)
    }

    /// The voice chosen for the language, "" for Best Available; a chosen voice the Apple TV no
    /// longer has reads as Best Available, as Read Aloud treats it.
    private func selection(_ key: String, voices: [ReadAloudVoice.Voice]) -> Binding<String> {
        Binding {
            let chosen = settings.readAloudVoices[key] ?? ""
            return voices.contains { $0.identifier == chosen } ? chosen : ""
        } set: { identifier in
            settings.readAloudVoices[key] = identifier.isEmpty ? nil : identifier
        }
    }
}
