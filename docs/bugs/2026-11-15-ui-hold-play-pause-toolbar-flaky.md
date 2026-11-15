# Holding Play/Pause over playing audio sometimes leaves focus on the page

Status: open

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
