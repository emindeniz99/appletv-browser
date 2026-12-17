# Possible: the search screen stays black for over 2 s while the first launch compiles block lists

Status: open

Possible, seen once, in a simulator on a loaded Mac (load average about
30); needs a measurement on the Apple TV.

Found in the new-user walkthrough
([`2026-12-17-new-user-walkthrough.md`](../research/2026-12-17-new-user-walkthrough.md)),
tvOS 27.2 simulator, Debug build of `037feb4a`.

## What happened

1. Fresh install, first launch (no launch arguments).
2. About 30 s later, Up to the address field and Select.
3. Two seconds after the press the screen was black: no keyboard, no
   start page. At five seconds the search screen was there.

![Two seconds after Select on the address field](../research/2026-12-17-new-user-walkthrough/03-search-blank-at-first-launch.jpg)

On a later open, after the block lists were ready, the search screen
was up within about 2 s; a screenshot at 0.7 s still showed the page.

## What we know

The diagnostics log shows the first launch downloading every block
list ("new text") and converting and compiling them from 15:47:21 to
15:48:47, about 90 s, with the app's footprint up to 398 MB. The search
screen was opened inside that window. A new user's first action is
often a search, so a TV measurement of the time from Select to the
keyboard, during and after the first compile, would settle it.
