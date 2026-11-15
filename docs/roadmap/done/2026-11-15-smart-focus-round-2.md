# Smart focus: fixes from the second round of the site trial

The second round of the owner's site trial (2026-11-15, tvOS 27.2
simulator, main `0187620`) filed four smart focus bugs about popups and
players. All four are fixed on `fix/smart-focus-round2`. The rules are in
[`engine.md`](../../engine.md), Smart focus, and the design points in
[`DESIGN.md`](../../../DESIGN.md), "Smart focus and the pointer". Each fix
has a UI test that failed before it.

- **A late popup takes the ring**
  ([bug](../../bugs/2026-11-15-ring-starts-behind-late-popup.md)). When
  the page changes, or at Select, a modal that does not hold the ring's
  element moves the ring onto its `autofocus` element, else its first
  target. Test: `LinkModeTests.testLatePopupTakesTheRing`.
- **Down from links over a player reaches the player**
  ([bug](../../bugs/2026-11-15-down-skips-player-holding-links.md)).
  Players are marked in the scan; Up or Down from inside a player's box
  stops on the player before what lies past its middle. Test:
  `LinkModeTests.testDownFromLinksOverAPlayerReachesIt`.
- **Players have names, and keep the ring when they load**
  ([bug](../../bugs/2026-11-15-player-ring-has-no-name.md)): the frame's
  title, else the video's, else "Video"; after Select the ring moves onto
  what took its element's place. Test:
  `LinkModeTests.testPosterReplacedByItsPlayerKeepsTheRing`.
- **A player's controls take the ring after Select**
  ([bug](../../bugs/2026-11-15-player-controls-unreachable.md)): when the
  ring's element holds new targets after Select, the ring moves onto the
  new one at its middle. Whether the trial site's player accepts a synthetic
  click is still unknown; the bug file says what to try. Test:
  `LinkModeTests.testPlayerControlsTakeTheRingAfterSelect`.

Package tests: `LinkTargetsSecondTrialTests`, `LinkNavigationTests`
`playerHoldingLinks`, `cardIsNoPlayer`, `replacement`,
`containedAndModalStart`, `LinkTargetsTests.playerAndModalFlags`. None of
this was tried on the TV or on the trial's sites.

Commits: `cc3e48b` (the fixes and their tests), and the docs commit after it.
