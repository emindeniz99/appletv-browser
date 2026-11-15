# Idle tabs and two crash reloads

Candidates C29 and C28 from the
[comparison](../../research/2026-11-08-comparison.md#candidates), both
after tvOSofaBrowse's ideas, and the WebGPU probe of C53, which the owner
asked to try. Done on `feat/idle-tabs-crash-reloads`. The rules are in
[`engine.md`](../../engine.md#idle-tabs) and
[`engine.md`](../../engine.md#browserwebview).

- **Idle tabs** (`IdleTabs` in BrowserCore, `TabManager.freeIdleTabs`). A
  tab unseen for five minutes gives up its web view, checked every 30 s,
  besides the four-engine cap. It comes back as a tab past the cap does:
  address, Back and Forward, session storage, scroll position, picture.
  Why: the TV's log of 2026-11-07 has memory warnings with 2, 3 and 4 tabs
  open while the app stayed under 130 MB, a web content process is a few
  hundred MB for a busy page, and a background page keeps running. Five
  minutes is tvOSofaBrowse's time; shorter would reload tabs a viewer flips
  between. A constant, not a setting; `-WBIdleTabSeconds` shortens it for
  tests.
- **Kept however long they wait:** the tab on screen, a page loading,
  sound playing behind (Keep Playing), media that was playing when the tab
  was left, the tab of the native player's video or Picture in Picture,
  and text typed through the app's prompt. The media is read as the tab is
  left: the background suspension pauses it (the page's `pause` event came
  in the simulator), and the first build missed this.
- **Private tabs** are freed too. Their Back and Forward list now waits in
  the tab's memory for the next web view, never on disk; session storage
  is not kept for them.
- **Crash reloads** (`CrashRecovery.Budget`). Two automatic reloads per
  burst of endings less than 60 s apart, a new burst after a quiet minute,
  and at most five reloads of one page in ten minutes. The cap is what
  keeps a page that ends a little over a minute after each reload from
  reloading for good (the open bug's currency page ends every one to two
  minutes). A reload by hand refills nothing. Past the budget the page
  shows "This Page Stopped Working" as before.
- **WebGPU probe** (`-WBWebGPU YES`, test page 45): turns on WebKit's
  `WebGPUEnabled`, off by default on tvOS. In the tvOS 27.2 simulator a page
  then has `navigator.gpu` but gets no adapter; Safari in an iOS 27.2
  simulator gets none either, so only the TV can say (device checklist 70).
  Cost and gain are in [`engine.md`](../../engine.md#webgpu-a-probe).

Tests: `IdleTabsTests` (10, BrowserCore) for each reason a tab keeps its
web view and the check's pace; `CrashRecoveryTests` (9) for the burst, its
re-arm, the ten-minute cap at an ending every minute and every two
minutes, the cap's re-arm, pages and background tabs; UI test class
`IdleTabsTests` (2): an idle tab loads again when shown, a tab left
playing does not (test page 46).

Seen in the simulator (tvOS 27.2, `-WBIdleTabSeconds 20`): a tab left 26 s
was freed (`Freed 1 idle tab's engine (unseen for 20 s)`), its web content
process went, and shown again it came back on its page with Back working;
the same for a private tab, whose address then appeared in no file of the
app's container. A tab left playing audio kept its process. With a 60 s
limit a YouTube home page's process (110 MB in the background) went. Three
`kill -9`s of the page's process 8 s apart gave two reloads and the error
screen; a reload by hand and another kill within the minute stopped it at
once; after 70 s quiet a kill reloaded.

Not verified: anything on the Apple TV (device checklist 69 and 70);
typed text keeping its tab (only the unit rule; no UI test types into a
page here); the native player and Picture in Picture keeping theirs (the
simulator has no Picture in Picture); the ten-minute cap in the app (only
the unit tests).

Found on the way: Play/Pause over a page whose media plays pauses it
before it raises the toolbar, so a tab left through the toolbar is not
"left playing" and is freed when idle. That is the rule working; the UI
test leaves its tab with Select instead.

Commits: `a5a430b` (crash reload budget), `bd622db` (idle tabs),
`37200ed` (WebGPU probe), `af7903e` (crash docs), `f0d5d08` (a closed
shown tab no longer resets another tab's idle record), `01b20b3` (the UI
test leaves with Select).
