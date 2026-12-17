# Possible: the search screen stays black for over 2 s while the first launch compiles block lists

Status: closed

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

## Why it is closed

The block list compile does not cause it. Measured on 2026-12-17 in a
pool simulator (tvOS 27.2, Debug build of `27190225`) with
[`run.sh`](../research/2026-12-17-search-screen-timing/run.sh): Up and
Select from the start page 20 s after a launch, then screenshots until
6 s, each timed from the Select. The Mac's load average was 70 to 150
(another session's tests and video encoding).

| Launch | Lists | Last blank shot | First drawn shot | Load |
| --- | --- | --- | --- | --- |
| first after install | converting | 1.86 s | 2.13 s | 37 |
| first after install | converting | 2.98 s | 3.44 s | 109 |
| first after install | converting | 1.56 s | 2.80 s | 150 |
| relaunch | from the store | 2.60 s | 2.96 s | 134 |
| relaunch | from the store | 1.91 s | 2.18 s | 96 |
| after the compile, same launch, sampled | ready | 2.70 s | 3.78 s | 52 |

The screen is black for one to three seconds either way; with the lists
already compiled (the log's "rules from the store" lines, no conversion)
it was as slow as during the compile. Screenshots took 0.3 to 1 s each
at that load, so the times are coarse.

The app's main thread was not what kept it black:

- Sampled for 40 s of a first launch (`sample` every 1 ms, 25,924
  samples), from 18 s after the launch: the ads group's conversion, the
  compile of the ads and privacy-2 lists and the advanced rules' build,
  with the search screen opened 3 s in. 24,474 samples waited for
  events and 1,450 did work (about 1.5 s in all), 236 of them building
  the search screen.
- Sampled for 3 s from Select, after the compile, while the screen was
  still black at 2.7 s: 1,578 of 1,586 samples waited for events.

So the first frames of the search screen (the system keyboard and the
results) came late from the simulator on a loaded Mac, with the app
idle. Whether the Apple TV shows the keyboard promptly during a first
launch is item 94 of the [device checklist](../device-checklist.md).

