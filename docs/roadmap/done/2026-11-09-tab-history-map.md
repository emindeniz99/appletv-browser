# Tab History as a tree map

Tab History as a tree map (2026-11-09, branch `feat/tab-history-map`):
the owner chose direction B of the 2026-11-08 mockup, with C's search and
B's detail panel ([`design/README.md`](../../design/README.md#tab-history-on-the-tv-2026-11-08)).
It replaces the old list everywhere Tab History opens: LIBRARY, Select
held on the menu's Back or Forward, and the phone's held Back.

- The map (`TabHistoryMap` in BrowserCore): WebKit's list as the main
  line, branches above their forks, day marks, runs of five plain pages
  folded into pills that Select opens. Focus starts on the current page;
  Left and Right follow a line, Up and Down go to the line above or below,
  and a test walks a jumbled 120-step tree to hold every page reachable.
- Search: Up from the top line reaches a field; typing or Siri dictation
  filters by title and site (case, accents and the dotless ı ignored),
  focus goes to the latest match, Menu clears the search first.
- The detail panel: the page's snapshot, title, address, where it is for
  Back and Forward, when it was opened, and its visits.
- Back and Forward follow the tree, as git's `HEAD~1` does: Back to the
  page's parent, Forward to its child visited last, through WebKit's list
  (and its cache) when the list holds the target, else by loading it. The
  remote's Back, the menu's Back and Forward and the phone's Back all go
  through it ([`engine.md`](../../engine.md#back-and-forward-follow-the-tree)).
- Snapshots per page (`PageSnapshots`): 320 × 180 JPEGs, on disk in the
  profile's Caches for normal tabs (50 MB per profile, oldest out first),
  in memory only for private tabs and Guest
  ([`storage.md`](../../storage.md#tab-history)).
- Play/Pause opens the focused page in a new tab and switches to it; a
  private one from a private tab.

Checked in the tvOS 27.2 simulator: `TabHistoryTests` (opens on the
current page, moves across lines, a pill opening, Back after a branch
choice going to the tree parent, Play/Pause opening a new tab, search, and
no snapshot on disk from a private tab while a normal tab writes one) and
`FocusTransitions.testHoldBackInMenuOpensTabHistory`. Not seen on the
Apple TV: whether a swipe on the Siri Remote's touch surface reaches the
map's move command as an arrow press does, the snapshot sizes on the 4K
screen, and dictation into the search field.

Commits: `9d0d8e5` (Back and Forward follow the tree), `0b1d447` (page
snapshots), `f22c08a` (the tree map, search and the UI tests).
