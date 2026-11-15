import BrowserCore
import Foundation
import Testing

/// Read Aloud's voice and speed (docs/engine.md, Read Aloud). The owner, on the Apple TV: "the
/// voice is pretty bad; are there voice options or settings?" So Read Aloud picks the best voice
/// the Apple TV has for the language, lets Settings choose another per language, and reads at a
/// chosen speed. The voices below are the tvOS 27.2 simulator's (2026-11-15): every one default
/// quality, Samantha first among 20 American English voices, 15 of them novelty sounds.
@Suite struct ReadAloudTests {
    private typealias Voice = ReadAloudVoice.Voice

    private static let samantha = Voice(
        identifier: "com.apple.voice.super-compact.en-US.Samantha", name: "Samantha", language: "en-US", quality: 1)
    private static let albert = Voice(
        identifier: "com.apple.speech.synthesis.voice.Albert", name: "Albert", language: "en-US", quality: 1,
        isNovelty: true)
    private static let fred = Voice(
        identifier: "com.apple.speech.synthesis.voice.Fred", name: "Fred", language: "en-US", quality: 1)
    private static let daniel = Voice(
        identifier: "com.apple.voice.super-compact.en-GB.Daniel", name: "Daniel", language: "en-GB", quality: 1)
    private static let yelda = Voice(
        identifier: "com.apple.voice.super-compact.tr-TR.Yelda", name: "Yelda", language: "tr-TR", quality: 1)
    private static let sinji = Voice(
        identifier: "com.apple.voice.super-compact.zh-HK.Sinji", name: "Sinji", language: "yue-HK", quality: 1)
    private static let tingting = Voice(
        identifier: "com.apple.voice.super-compact.zh-CN.Tingting", name: "Tingting", language: "zh-CN", quality: 1)
    /// Better voices the simulator has none of, as tvOS would list them once downloaded.
    private static let ava = Voice(
        identifier: "com.apple.voice.premium.en-US.Ava", name: "Ava", language: "en-US", quality: 3)
    private static let serena = Voice(
        identifier: "com.apple.voice.enhanced.en-GB.Serena", name: "Serena", language: "en-GB", quality: 2)

    private static let simulator = [samantha, albert, fred, daniel, yelda, sinji, tingting]

    // MARK: Best Available

    @Test("Best Available is premium, then enhanced, then default quality")
    func bestQuality() {
        let all = Self.simulator + [Self.serena, Self.ava]
        #expect(ReadAloudVoice.choose(for: "en-US", from: all)?.identifier == Self.ava.identifier)
        // No premium: the enhanced voice, though British, over every default American one.
        let noPremium = all.filter { $0 != Self.ava }
        #expect(ReadAloudVoice.choose(for: "en-US", from: noPremium)?.identifier == Self.serena.identifier)
    }

    @Test("Among voices of one quality, the system's own default wins over the first one listed")
    func systemDefault() {
        // The simulator lists Albert, a novelty voice, and Fred, an old MacinTalk voice, beside
        // Samantha, all of default quality. The order the system lists them in is no ranking.
        let listed = [Self.fred, Self.albert, Self.samantha]
        #expect(
            ReadAloudVoice.choose(for: "en-US", from: listed, systemDefault: Self.samantha.identifier)?.identifier
                == Self.samantha.identifier)
        #expect(
            ReadAloudVoice.choose(for: "en-US", from: listed, systemDefault: Self.fred.identifier)?.identifier
                == Self.fred.identifier)
    }

    @Test("A novelty voice is never picked by itself, even when it is the only one of the language")
    func novelty() {
        #expect(ReadAloudVoice.choose(for: "en-US", from: [Self.albert, Self.yelda]) == nil)
        #expect(ReadAloudVoice.choose(for: "en", from: [Self.albert, Self.fred])?.identifier == Self.fred.identifier)
    }

    @Test("Cantonese is its own language: its voice never reads Mandarin, nor a Mandarin voice Cantonese")
    func cantonese() {
        #expect(ReadAloudVoice.choose(for: "zh-CN", from: Self.simulator)?.identifier == Self.tingting.identifier)
        #expect(ReadAloudVoice.choose(for: "yue", from: Self.simulator)?.identifier == Self.sinji.identifier)
        #expect(ReadAloudVoice.choose(for: "zh-TW", from: [Self.sinji]) == nil)
    }

    // MARK: The voice chosen in Settings

    @Test("A voice chosen for the language is read with, while the Apple TV has it")
    func chosen() {
        let all = Self.simulator + [Self.serena, Self.ava]
        // Chosen for English: it reads every English page, whatever its region.
        #expect(
            ReadAloudVoice.choose(for: "en-US", from: all, chosen: Self.daniel.identifier)?.identifier
                == Self.daniel.identifier)
        #expect(
            ReadAloudVoice.choose(for: "en-AU", from: all, chosen: Self.daniel.identifier)?.identifier
                == Self.daniel.identifier)
        // Gone from the Apple TV (a removed download, a backup from another one): Best Available.
        #expect(
            ReadAloudVoice.choose(
                for: "en-US", from: Self.simulator, systemDefault: Self.samantha.identifier,
                chosen: Self.ava.identifier)?.identifier == Self.samantha.identifier)
        // A voice of another language is never used, even if a stored choice names it.
        #expect(
            ReadAloudVoice.choose(for: "tr", from: all, chosen: Self.daniel.identifier)?.identifier
                == Self.yelda.identifier)
    }

    @Test("Choices are kept per language, not per region")
    func key() {
        #expect(ReadAloudVoice.key("en-GB") == "en")
        #expect(ReadAloudVoice.key("EN_us") == "en")
        #expect(ReadAloudVoice.key("tr-TR") == "tr")
        #expect(ReadAloudVoice.key("yue-HK") == "yue")
    }

    // MARK: The list Settings shows

    @Test("Voices lists the Apple TV's language first, then the rest by name, each best voice first")
    func languages() {
        let names = ["en": "English", "tr": "Turkish", "zh": "Chinese", "yue": "Cantonese"]
        let all = Self.simulator + [Self.serena, Self.ava]
        let turkishTV = ReadAloudVoice.languages(all, own: "tr", name: { names[$0] ?? $0 })
        #expect(turkishTV.map(\.key) == ["tr", "yue", "zh", "en"])
        let english = ReadAloudVoice.languages(all, own: "en-US", name: { names[$0] ?? $0 })
        #expect(english.map(\.key) == ["en", "yue", "zh", "tr"])
        // Premium, enhanced, then default by name; the novelty voice is not offered at all.
        #expect(english[0].voices.map(\.name) == ["Ava", "Serena", "Daniel", "Fred", "Samantha"])
    }

    @Test("A voice's region is named only where its language has voices of several regions")
    func region() {
        #expect(ReadAloudVoice.needsRegion([Self.samantha, Self.daniel]))
        #expect(!ReadAloudVoice.needsRegion([Self.samantha, Self.fred]))
        #expect(!ReadAloudVoice.needsRegion([Self.yelda]))
        #expect(ReadAloudVoice.region(of: Self.daniel) == "GB")
        #expect(ReadAloudVoice.region(of: Voice(identifier: "ar", language: "ar-001", quality: 1)) == "001")
        #expect(ReadAloudVoice.region(of: Voice(identifier: "x", language: "tr", quality: 1)) == nil)
    }

    // MARK: Speed

    @Test("Speed steps around the natural speed, and each rate is the one measured closest to it")
    func speed() {
        #expect(ReadAloudSpeed.levels.contains(ReadAloudSpeed.normal))
        #expect(ReadAloudSpeed.rate(ReadAloudSpeed.normal) == 0.5, "AVSpeechUtteranceDefaultSpeechRate")
        #expect(
            ReadAloudSpeed.levels.first! < ReadAloudSpeed.normal && ReadAloudSpeed.levels.last! > ReadAloudSpeed.normal)
        // Faster always means a higher rate, and every rate stays in AVSpeechUtterance's 0...1.
        let rates = ReadAloudSpeed.levels.map(ReadAloudSpeed.rate)
        #expect(rates == rates.sorted() && Set(rates).count == rates.count)
        #expect(rates.allSatisfy { (0...1).contains($0) })
        // Above 0.5 the rate climbs steeply: 1.5 times the speed is 0.59, not 0.75.
        #expect(ReadAloudSpeed.rate(150) < 0.6)
        // A stored value from another build reads as its nearest step.
        #expect(ReadAloudSpeed.nearest(97) == 100)
        #expect(ReadAloudSpeed.nearest(84) == 80)
        #expect(ReadAloudSpeed.nearest(0) == ReadAloudSpeed.levels.first)
        #expect(ReadAloudSpeed.nearest(400) == ReadAloudSpeed.levels.last)
    }

    // MARK: Settings, the phone and backups

    @Test("Speed is a Reading setting the phone steps; voices are items per language; Guest has neither")
    func catalog() {
        #expect(SettingID.readAloudSpeed.section == .reading)
        #expect(SettingID.readAloudSpeed.kind == .number)
        #expect(!SettingID.readAloudSpeed.inGuest)
        #expect(SettingID.readAloudSpeed.key == "settings.readAloudSpeed")
        // The prefix can never be mistaken for a setting's id.
        #expect(SettingID.allCases.allSatisfy { !$0.rawValue.hasPrefix(SettingsCatalog.readAloudVoicePrefix) })
        #expect(SettingsCatalog.readAloudVoicePrefix != SettingsCatalog.blockListPrefix)
        #expect(SettingsCatalog.leftOutKeys["settings.readAloudVoices"] != nil)
    }

    @Test("A backup carries the speed but not the voices, which name this Apple TV's downloads")
    func backup() {
        let rule = BackupSettings.rules["settings.readAloudSpeed"]
        #expect(rule == .integer(ReadAloudSpeed.levels))
        #expect(BackupSettings.validated(.number(125), rule!) == .number(125))
        #expect(BackupSettings.validated(.number(95), rule!) == nil, "a speed Settings does not offer")
        #expect(BackupSettings.rules["settings.readAloudVoices"] == nil)
    }
}
