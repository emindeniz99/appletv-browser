# Tab pictures kept across restarts

The owner, 2026-11-15: the page pictures in All Tabs and the sidebar were
gone after every restart; keep them in the cache, as Tab History's page
snapshots are. No encryption for profiles with a PIN or pattern (owner),
but a locked profile's pictures must not show before it is unlocked.
Branch `feat/tab-previews-kept`. The rules are in
[`storage.md`](../../storage.md#tab-history), with the measurements.

- **One store, not two.** Each normal tab's latest picture goes to Tab
  History's folder, `Caches/Profiles/<id>/TabSnapshots/<tab>.jpg`, beside
  the page snapshots (`<tab>-<node>.jpg`), held by the same
  `PageSnapshots`: the same 50 MB cap, oldest written first, and the same
  clean-up (closing the tab, Clear History, Reset Everything, Clear
  History On Exit, tabs gone at launch, the profile's folder). A second
  store would have needed every one of those hooks again. Pages the tree
  lets go take only their own snapshots, never the tab's picture.
- **The file.** The picture as WebKit drew it, 640 points wide (1,280 ×
  720 on a 4K screen), JPEG at 0.6, at most 512 KB, encoded off the main
  actor. A new picture replaces it. A tab that closed while WebKit drew
  or the encoder ran writes nothing (`BrowserTab.isClosed`), for its page
  snapshots too.
- **At launch** each restored tab gets its file as its picture
  (`TabManager.showSavedPreviews`), decoded only when a card or the
  sidebar draws it; the log says how many, how long and how many KB. A
  profile opened behind its locked picker reads none until its PIN or
  pattern (`ProfileActions.unlock`). A profile whose PIN was not typed
  within Lock After opens on the launch picker, before its browser
  exists, so it reads none before the PIN either.
- Private tabs and Guest keep theirs in memory only, as before. When
  tvOS empties Caches, a tab shows its site's colour and icon until it is
  shown again.

Measured in the simulator (4K screen): about 90 KB per picture of a real
page; 23 pictures of a 40-tab session took 2,020 KB and 9.9 to 17.7 ms to
read at launch, 6 of a 10-tab session 431 KB and 6.6 to 11.3 ms. The
Apple TV was not measured.

Not done: after a memory warning the other tabs' pictures still go from
memory (`didReceiveMemoryWarning`) and come back only when each tab is
shown again, although the file is there.

Tests: package `PageSnapshotsTests` (12, six new: the picture survives a
new instance, is replaced, is never written for a private tab or Guest,
its size limit, its clean-up, the shared cap); UI
`ProfileTests.testTabPictureSurvivesARelaunch` and
`testLockedProfileShowsNoTabPictureBeforeItsPIN` (`TabPreviewTests.swift`):
the test paints the saved file green and finds the green on the card after
the relaunch, and finds no read in the log and no green on screen while
the picker waits for the PIN. With the launch read turned off, the first
fails.

Commits: `4cdae850` feat(tabs): keep each tab's picture across restarts;
the docs commit with this file.
