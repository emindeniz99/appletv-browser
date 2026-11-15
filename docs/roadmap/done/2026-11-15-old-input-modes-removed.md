# The old input modes leave the code (6i, first half)

ROADMAP 6i, first half, on 2026-11-15, branch
`chore/remove-old-input-modes`, commit `05891e6`. The owner decided the
same day that smart focus stays the default and that Pointer and Click Only
stay as choices. What went, item by item, with the survey's file and line:
[`design/2026-11-15-old-input-modes.md`](../../design/2026-11-15-old-input-modes.md).

- **Scroll mode and Settings > Siri Remote > Switch Modes With.** Double
  Click was Scroll mode's only way in, and it ignored smart focus. Both
  went: the setting row on the TV, its row in the settings catalog (so the
  phone's Settings list loses it too), the double-click recognizer, the
  single click's wait for it, its forced `detail` 1 and its forced grab;
  `InputMode.scroll` with its anchor, ring, toast, hint, inertial swipe
  scroll and `UpSwipe`; the ways out of it (Select, Back, a new page, the
  phone's move and click); the `isScrollMode` and `isScrolling` parameters
  of `ArrowPress`, `ScrollRouting` and `HeldSelect`. A double click on a
  page is always the page's now. What the owner loses: swiping a page with
  momentum.
- **Kept:** `lookUpScrollAnchor`, `isScrollerAtTop`, `jumpScroll` and
  `scroll(by:)`, which the phone, the pointer's arrows and smart focus use;
  Drag mode; Arrow Buttons; Pointer and Click Only; the decoder that reads
  a stored `"scroll"` Pointer Mode as Default.
- **Stored values.** The app no longer reads `settings.modeSwitch`. A
  backup that carries it still imports and the key is ignored, as any key
  this build does not have (`ProfileBackupTests.switchModesWithIsDropped`).
  No migration: the app is unreleased.
- **Dead code.** `InputMode.label`; held Select's Scroll leftover; the
  String Catalog's 98 entries marked stale plus the 7 this change left
  unused, 105 in all, each checked against every Swift literal in the app,
  Top Shelf and BrowserCore (none matched); `ScrollRouting.anchor`,
  `ClickCounter.reset` and the `scroll-anchor-size` design token, which
  nothing used once Scroll mode went; the comments that described the old
  mode cycle. `ModeCycle.swift` and its tests are `PageMode.swift` and
  `PageModeTests.swift`, after the first type they hold.
- **Tests.** The Scroll mode UI test went; its check that a panel at its
  end hands the next jump to the page moved to
  `FocusTransitions.testArrowsScrollWhenTheTouchSurfaceMovesThePointer`,
  which takes the same `jumpScroll` path with the pointer.

Checked in the tvOS 27.2 simulator: `mise run lint`; `mise run test`
(1,865 package tests); the UI test classes FocusTransitions (62),
LinkModeTests (19), SidebarTests (9) and PlaybackHardening (17), all
passing; `mise run e2e:quick` twice, 61 of 61 checks each time. The
second quick run's cleanup could not delete its `Test e2e5ec00` profile:
the TV answered `wrong` to that profile's PIN 1234, also on two retries.
Nothing in this change touches profiles; not looked into further. Not
tried on the TV.

Docs: [`remote-controls.md`](../../remote-controls.md) lost its Page: Scroll
column, the Double Click cells and two free slots;
[`engine.md`](../../engine.md) says where Scroll mode and Double Click went;
DESIGN.md lost the scroll anchor's token.

Left for later, when no branch touches the input code: the renames
(survey items 8 to 10).
