# Player, menu and engine batch

Player, menu and engine batch (2026-11-07), each checked on the Apple
TV (tvOS 27.2) unless noted:
- A title a page sets after its load reaches its history entry, for
  normal tabs only (`343056d`). TV: `/late-title` left the entry titled
  "Late Title Arrived" in the store.
- The native player resumes a video where it stopped last time, with a
  Start Over contextual action, since AVKit has no Resume / Start Over
  prompt; positions sit in the store in Caches, newest 500, dropped past
  95%, never for private tabs, cleared with history (`272ba8e`). TV:
  closed at 22.7 s, reopened from the start, it played on from 22.7 s;
  watched to the end, the entry was gone.
- Page subtitles follow the system caption style (MediaAccessibility),
  32 to 96 pt, with a drop shadow when nothing is behind the text
  (`cff1b9a`, `7d40c84`). TV: white text on the system's dark band,
  lifted above the transport bar.
- AVKit's own speed menu offers 0.5x to 2x; the player starts at the
  page's rate and hands back only a speed the user changed (`1a95afb`).
  Simulator: the transport bar's Playback Speed menu lists the five
  rates. TV: 1.5x chosen came back as `playbackRate` 1.5, and the next
  playback ran at 1.5x.
- Every WebKit selector the protocols declare is checked at engine load;
  a missing required one shows "Web Engine Unavailable", an optional one
  turns off its feature, each logged (`ca83396`). TV: no failure lines,
  so every class answers every selector on tvOS 27.2. The failure paths
  ran only in unit tests.
- Top and Bottom in the menu's second row (`abba6c5`). TV: `/heavy`
  went to row 4999 and back to its heading.
- Show QR Code, private tabs included (`a418832`, `9294648`). TV: a
  screenshot of the panel decodes to the page's address.
