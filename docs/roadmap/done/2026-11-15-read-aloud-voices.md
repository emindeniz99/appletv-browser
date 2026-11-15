# Read Aloud voices and speed

The owner, on the Apple TV, the day Read Aloud merged (2026-11-15): "the
voice is pretty bad; are there voice options or settings?" Branch
`feat/read-aloud-voices`. The rules are in [`engine.md`](../../engine.md)
(Read Aloud), the phone's items in [`remote.md`](../../remote.md)
(Settings on the phone).

- **What the Apple TV has.** In the tvOS 27.2 simulator `speechVoices()`
  lists 68 voices, every one default quality ("super-compact"): 25
  English, 15 of them novelty sounds, and one Turkish (Yelda). Read Aloud
  took the first one listed among equals, Samantha for English. tvOS has
  no Spoken Content page; Apple's tvOS guide downloads voices in Settings >
  Accessibility > VoiceOver > Voice. No Siri or neural voice is open to
  apps.
- **Best Available** is now premium, then enhanced, then default quality,
  before the region; among equals the system's own default for the
  language. Novelty voices are never picked or listed. The log names the
  voice, its quality, whether it was chosen, and the speed.
- **Settings > Reading > Read Aloud**: Voices (a choice row per language,
  the Apple TV's own first, Best Available or any installed voice with its
  region and quality named where they tell voices apart; Play/Pause on a
  row plays its sample), Speed (0.8× to 1.5×, from rates measured in the
  simulator, since the rate is not proportional to the speed) and Play
  Sample. The footer names VoiceOver > Voice for a better voice.
- **The phone** has Read Aloud Speed under Reading and a Read Aloud
  Voices section, one choice per language. A backup carries the speed, not
  the voices.

Code: `ReadAloud.swift` (`ReadAloudVoice.choose`, `languages`,
`ReadAloudSpeed`), `SettingsCatalog`, `BackupSettings` in BrowserCore;
`ReadAloudVoices`, `ReadAloudVoicesView`, `ReadAloudPlayer`,
`SettingsView` (`readAloudSection`), `SettingsDescription`,
`BrowserSettings` in the app.

Tests: package `ReadAloudTests` (11) and the voice test in `ReaderTests`;
UI `ReaderTests/testReadAloudSettings`.

Not verified: whether a voice downloaded in VoiceOver > Voice on a real
Apple TV reaches apps (the simulator has no VoiceOver page); the Voices
list shows it either way. The speed steps were measured with the
simulator's compact voices; an enhanced voice may run a little
differently. The phone remote's e2e was not run for this branch: the
description gained items, and the panel draws any section it is sent.

Commits: `ae83d033` (the voice, the settings and the phone), `a9f70dab`
(the UI test), and the docs.
