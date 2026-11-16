# The subtitle delay UI test finds no subtitle line

Status: closed

`PlaybackHardening.testSubtitleDelayMovesTheShownCue` fails with "no
subtitle line in the native player". The seeking branch's agent saw it on
2026-11-15 in the tvOS 27.2 simulator, and it failed the same way on
unchanged main `5f684c17` (the agent's work stashed), so it was broken
before that branch. The test came with the subtitle delay in `45c3a73`
(2026-11-10). The milestone check of 2026-11-15 runs it with every other
`PlaybackHardening` test.

## Not reproduced (2026-11-16)

On main `d7da213f` in a pool simulator (tvOS 27.2), each class on a fresh
install, it passed every way it ran:

- alone in Release, as the milestone check builds it;
- alone in Debug;
- in Debug with the whole class, 29 of 29, after
  `testChosenSubtitleLanguageIsRemembered`, which leaves a remembered
  subtitle language behind;
- in Debug launched with a remembered "subtitles off"
  (`-settings.playerChoices {"t":"off"}`): a track the page shows wins over
  that.

It also passed with the whole class in a milestone check at 16:04 on
2026-11-15 and in the Release one on `603e148`. The only commit
between `5f684c17` and `603e148` is the extension permissions merge, which
does not touch the player. Neither Debug against Release, nor the order of
the class, nor a remembered choice explains it. What is left is the state
of the seeking agent's simulator, and that state is gone.

## What it depended on

The native player starts page subtitles only with the track the page
shows (`PageVideo.startingSubtitleIndex`), unless the TV's captions are
always on. `/subtitle-delay` marked its track `default` and left the rest
to WebKit. Whether WebKit shows a `default` track depends on the device's
caption settings. A simulator whose settings made WebKit leave it hidden
would open the player with subtitles off and fail this way. That is not
confirmed for the failing run.

The page now sets the track's mode to `showing` itself and reports the
track's state to the test server. Both subtitle delay tests wait for that
report before Play Video, so the test no longer depends on the device's
caption settings. When the page does not show the track, the failure says
so instead of "no subtitle line".

Closed: not a bug in the app. The test no longer has that dependence.
Reopen this with the failing run's screenshot if it comes back.
