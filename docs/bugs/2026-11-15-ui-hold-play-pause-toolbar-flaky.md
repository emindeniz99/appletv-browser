# Holding Play/Pause over playing audio sometimes leaves focus on the page

Status: fixed (467ede5)

Found by the milestone check on main at `12c9ce0` (2026-11-15, Release,
tvOS 27.2 simulator `WB-Pool-tv1`). FocusTransitions passed 63 of 64.
`testHoldPlayPauseRaisesTheToolbarWhileMediaPlays`
(FocusTransitions.swift:1543) failed with "Focus is wrong on the toolbar
after holding Play/Pause over playing audio:
browser.surface|127.0.0.1, Not secure, Pointer mode holds it".

Run alone, it failed once and then passed on a fresh install. So it is a
flake or depends on an earlier test. Focus stayed on the page's surface
in Pointer mode while the toolbar should have taken it, the same shape as
`docs/bugs/2026-11-15-toolbar-focus-held-on-surface.md`, which the
browser fixed for the phone's Menu with `releaseFocusFromSurface`. The
held Play/Pause path in Pointer mode may not reach that release.

Next: run the test several times in a row after the class's earlier
tests, check whether the held Play/Pause path calls the release, and fix
the app if it does not.

Cause: not the app's hold path, and not the order of the tests. It is
`docs/bugs/2026-11-08-held-play-pause-missed.md`, still open: while page
media plays, tvOS sometimes gives the whole press to WebKit's Now Playing
player, which pauses, and the app never sees it.

- The accessibility trees of both failures (the check's run and the run
  alone) show the audio's control reading Play at 4 s, paused at the
  moment of the hold, and no toolbar in the tree at all. A press the app
  got would have kept the audio playing and raised the toolbar.
- With `-WBLogPresses YES`, the launches that missed have no `input`
  line for the press, only WebKit's `Page media stopped after pause`;
  the launches that worked log `Play/Pause hold began, media playing:
  yes`.
- The hold path does reach the release: `handlePlayPauseHold` steps the
  Play/Pause cycle, and `applyToolbar(.address)` calls
  `releaseFocusFromSurface`. It never ran in the failures.
- On `WB-Pool-tv1` (2026-11-15, Release), the app got the press in 6 of
  37 launches: in the full class (64 of 64 passed, 2,013 s) and in the
  first run alone it did; after the class, with the app kept, 2 of 16
  launches; pressing as soon as the audio played, 0 of 12; on a fresh
  install each time, 2 of 7. So a fresh install does not help either;
  the earlier pass on one was luck.

Fixed in `467ede5`, in the test: it reads the audio's own control (Pause
while it plays, Play once paused). A launch whose press went to the
player is tried again, up to five launches, and the test is skipped,
naming the 2026-11-08 bug, when every one did. A press the app got that
left the toolbar down still fails, and so does audio that stops under the
toolbar. Runs: six in a row after the whole class with the app kept (with
three launches each, the version before five): 2 passed, 4 skipped, none
failed; three on a fresh install: 2 passed, 1 skipped. A skip means the
check did not cover the app's hold path that run; the remote's held
Play/Pause over media cannot reach the toolbar on the Apple TV until the
2026-11-08 bug's design C (a double press) is built.

2026-11-16 (`feat/siri-seek-page`, unmodified main `6a3c08b4`, Debug,
`WB-Pool-tv5`, run once alone): the sibling
`testDoublePlayPauseRaisesTheToolbarWhileMediaPlays` failed with the same
"Focus is wrong on the toolbar after Play/Pause twice over playing audio:
browser.surface|127.0.0.1, Not secure, Pointer mode holds it"; engine.md
records that test reaching the toolbar in 2 of 6 launches.
