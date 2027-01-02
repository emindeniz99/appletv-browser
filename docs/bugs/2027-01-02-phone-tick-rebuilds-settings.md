# With a phone connected, every page stands still twice a second

Status: fixed on `fix/phone-tick-cost`

Found on 2027-01-02 in a sample of the main thread while the userscripts were
tried in a simulator.

While a phone remote is connected, the app looks twice a second whether there is
something new to tell it (`PhoneRemote.tick`). To know whether a setting
changed, it wrote the description of every setting anew and hashed it
(`PhoneSettings.revision`), on the main thread. Most of that time was one
question to the system: which voices it has
(`AVSpeechSynthesisVoice.speechVoices()`), for the Read Aloud Voices section.

Pages get their animation frames through the main thread, so each tick is a gap
in every animation. Measured with a page that moves a box, 20 seconds each, twice:

| Apple TV 4K (2nd generation), tvOS 27.3.1, Release | Before | After |
| --- | --- | --- |
| A tick, median | 135 to 153 ms | 1.5 to 1.7 ms |
| of it the list of voices | 116 to 133 ms | 0 |
| Frames in 20 s, a phone connected | 737 and 750 | 1,004 and 1,002 |
| The same without a phone | 1,009 and 1,003 | 1,008 and 1,003 |
| Longest gap between two frames | 175 and 176 ms | 27 and 26 ms |
| Gaps over 50 ms | 40 and 40 | 0 and 0 |

Without a phone the longest gap is 25 to 28 ms. In a simulator a tick took 19 to
37 ms before. All numbers are in
[`results.txt`](../research/2027-01-02-phone-tick-cost/results.txt).

**Fix.** The number is kept and made again only after something it was made from
has changed (`KeptValue`, by Observation). The voices are asked for once, and
again when the system says that they changed, the region changes, or the app
comes back to the front. A change still costs one making, about 20 ms on the TV,
and 120 ms more when the voices are asked for again.

Tests: `KeptValueTests` (an unchanged value is not made again; a change shows at
the next one). In `e2e-settings.mts` nearly every setting is changed and the
phone must hear of each within a second: the slowest took 309 ms before the fix
and 210 ms after it. With `KeptValue` made deaf to changes the check fails.
Not tried: a voice added to or removed from an Apple TV while a phone is connected.

To measure again: apply
[`tick-cost.patch`](../research/2027-01-02-phone-tick-cost/tick-cost.patch), build
Release and run `measure.mts` beside it.
