# Smart focus: fixes from the owner's site trial

The owner tried smart focus on real sites on 2026-11-14 (tvOS 27.2
simulator, main `2648f83`) and found five defects. Four are fixed on
`fix/smart-focus-trial`; the fifth has a proposal waiting for the owner's
choice. The rules are in [`engine.md`](../../engine.md), Smart focus, and
the design points in [`DESIGN.md`](../../../DESIGN.md), "Smart focus and
the pointer". Each fix has a test that failed before it.

- **A large hidden menu no longer uses up the scan**
  ([bug](../../bugs/2026-11-14-smart-focus-budget-hidden-menu.md)). The
  scanner walks the tree and skips a `display: none` subtree whole, so the
  6,000-element budget goes to what can be drawn. `display: contents` is
  still walked. Tests: `LinkTargetsTrialTests` `hiddenMenuBudget` and
  `drawnBudget`; `LinkModeTests.testRingReachesContentAfterALargeHiddenMenu`.
- **Players are targets**
  ([bug](../../bugs/2026-11-14-smart-focus-skips-players.md)). An element
  larger than 60% of the screen is left out only when it holds other
  targets (a page wrapper); one that holds none is a play surface. A
  `<video>` under a layer within its own box (its controls) is not
  covered. An element with `pointer-events: none` is no target, except a
  video. Tests: `playSurface`, `videoUnderControls`;
  `LinkModeTests.testPlayersAreTargetsAndSelectStartsThem` (a poster, a
  player frame from another origin, a video under its controls layer;
  Select reaches each).
- **Select acts only on a ring on screen**
  ([bug](../../bugs/2026-11-14-select-clicks-hidden-ring.md)). With no
  ring shown, or its element scrolled off screen, Select shows the ring and
  clicks nothing. Chosen over keeping the ring on its element after a
  scroll, because the ring already stays while its element is on screen
  (`refreshLinkRing`); what was missing was Select checking that the ring
  was there at all, and this closes every path that hides it. Test:
  `LinkModeTests.testSelectWithNoRingOnScreenDoesNotClick`.
- **Under a modal the ring stays in it, and reaches its close button**
  ([bug](../../bugs/2026-11-14-smart-focus-behind-modal.md)). The scanner
  finds the modal by the element at the screen's middle (an open modal
  `<dialog>`, else a fixed layer covering 85% of the screen, or a third of
  it clear of every edge) and lists only what it holds. A target nested
  with the ring's element is reached by the arrow toward its middle when
  nothing else lies that way. Tests: `LinkTargetsTrialTests` `modal` and
  `fixedBackground`, `LinkNavigationTests.nestedTarget` and
  `containerIsNotBelow` (changed: the card holding the link is now reached
  when nothing else is below);
  `LinkModeTests.testRingStaysInAModalAndReachesItsCloseButton`.
- **A `<select>`'s name is its chosen option**
  ([bug](../../bugs/2026-11-14-select-name-reads-every-option.md)), not the
  text of every option. Test: `LinkRevealScriptTests.names`;
  `LinkModeTests.testFieldOpensThePromptAndCoveredLinkIsSkipped` now
  expects "One".
- **Hover menus: a proposal, not a fix**
  ([bug](../../bugs/2026-11-14-hover-menu-traps-down.md)). Two rules are
  written up there: hover on Select, as WebKit on iOS does, or no hover in
  smart focus at all.

Not checked: the owner's real sites and the TV. Why the ring hid while
its element stayed on screen in the trial's Select case was not
reproduced; the Select rule makes that harmless either way. A long page
scrolled far down still spends the budget on the elements above the
screen first.

Commits: `7fa95f0`, `7a070c4`, `d4667e9` and `3091166`, and the docs
commit that adds this file.
