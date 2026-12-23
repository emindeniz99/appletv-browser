# Silent test launches

`-WBMuteMedia YES` makes a launch silent, so a check on the Apple TV plays
nothing aloud in the owner's home (owner, 2026-12-22, after a test page's
tone played there). It mutes every web view through WebKit's page mute before
the first load, the native player (`AVPlayer.isMuted`, a replaced player
too), and Read Aloud (volume 0). It stores nothing, changes no setting, and
is left out of the distribution build like the other testing flags. How to
use it: [`testing.md`](../../testing.md#silent-by-default).

| Way to mute a page | For | Against |
| --- | --- | --- |
| WebKit's page mute, `_setPageMuted:` (chosen) | One call per web view, before any load; covers every frame, shadow root, detached `Audio()` and Web Audio; the page cannot see it | Private, so the log says when it is missing |
| `muted = true` on each element from a script | Public | The page sees it and may undo it; an element outside the document sends the script no event; Web Audio is not covered |
| Test pages with a silent audio track | No change to the app | Real sites still play aloud |

Measured in the simulator (tvOS 27.2): WebKit's log shows its player muted
before it plays (`setMuted(…) true`, `updateIsAudible(…) false`, `play`), and
no such line without the flag. `_isPlayingAudio` stayed true on the muted
page, so it cannot stand in for a sound check.

`PlaybackHardening.testMuteFlagMutesThePageAndTheNativePlayer` and
`testWithoutTheMuteFlagNothingIsMuted` guard it.
