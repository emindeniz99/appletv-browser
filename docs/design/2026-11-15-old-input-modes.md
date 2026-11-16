# The old input modes: what can leave the code

The owner decided on 2026-11-15 that smart focus stays the default and that
Pointer and Click Only stay as choices (held Select for a page, Pointer
Mode for a site). This note lists the code that served the older modes,
surveyed read-only on main `7af21b4` after the old menu was removed. ROADMAP
item 6i schedules the work.

**Items 1 to 6 were removed in `05891e6`** (2026-11-15, branch
`chore/remove-old-input-modes`,
[done record](../roadmap/done/2026-11-15-old-input-modes-removed.md)); item 7's
stale doc comment was fixed with them. **Items 8 to 10 were renamed on
2026-11-16** (branch `refactor/input-renames`,
[done record](../roadmap/done/2026-11-16-input-renames.md)). The file and line
numbers below are main `7af21b4`'s.

## Dead now: nothing reachable uses it

1. *Removed.* `InputMode.label`'s `.cursor` branch, `BrowserViewController.swift:43`.
   `modeName` reads `label` only for `.scroll` and `.drag`. The "Pointer"
   string stays for `SitePointerMode`.
2. *Removed.* `HeldSelect.smartFocus`'s `isScrolling` parameter
   (`Packages/BrowserCore/Sources/BrowserCore/ModeCycle.swift:48`, `:57`,
   `:62`) and `isScrolling: mode == .scroll` at
   `BrowserViewController.swift:1158`, with the `isScrolling: true` half of
   `ModeCycleTests.scrollAndDrag`. Its one remaining path: Scroll mode
   entered by a double click, then Settings switched to Click & Hold, then a
   held Select.
3. *Removed: 98 entries were marked stale on main `ffcf35f`, and no source
   literal used any of them.* 64 String Catalog entries marked stale, among them "Scroll Mode",
   "Cursor", "Cursor Mode", "Clicks Only", "Links", "Link Mode", "Touch
   Surface", "Touch Surface: %@", "How you switch between Cursor, Scroll and
   Drag mode." and the old hints about Scroll mode, Clicks Only and
   Play/Pause opening the menu. Removing them drops only their Turkish.
4. *Removed; `ModeCycle.swift` is `PageMode.swift` now.* Comments that describe the old cycle: `ModeCycle.swift:10-15`,
   `PagePointer.swift:213`, `BrowserSettings.swift:678`; and the file names
   `ModeCycle.swift` and `ModeCycleTests.swift`.

## Reached only through Switch Modes With > Double Click

5. *Removed, with the whole setting.* `ModeSwitch.doubleClick` (`BrowserSettings.swift:677`):
   `selectDoubleTap` and `handleSelectDoubleTap` (`BrowserViewController.swift`
   near 1172) cycle the pointer, Scroll mode and a forced Drag grab; the
   single tap waits for the double tap to fail; `performClick` forces
   `detail` 1. It ignores smart focus, and with it the viewer has no remote
   gesture for the per-page pointer switch. The setting is stored, backed
   up and listed in the settings catalog.
6. *Removed; what this item says stays, stayed.* `InputMode.scroll` and what runs only in Scroll mode: `setMode`'s anchor
   and toast, `scrollModeAnchor`, `scrollAnchorMarker`,
   `showScrollAnchorMarker`; the inertial swipe scroll (`touchesMoved`'s
   `.scroll` case, `scrollVelocity` and its glide); Scroll mode's swipe up
   raising the toolbar (`UpSwipe`, `ToolbarState.swift:246`, and
   `UpSwipeTests`; smart focus's lines in `beginUpSwipe` stay); the Scroll
   hint string and the ways out (Select, Back, a new page,
   `PhoneRemote.swift:838`, `:845`); the `mode != .scroll` guards; the
   `isScrollMode` parameters of `ScrollRouting.anchor` (`PageScroll.swift:196`)
   and `ArrowPress.action` (`ArrowPress.swift:24`) with their tests;
   `FocusTransitions.testScrollModeScrollsThePanelUnderThePointer` (`:329`);
   and the docs in `remote-controls.md` and `engine.md`.
   These stay, because the phone, the pointer's arrows and smart focus's
   scroll use them: `lookUpScrollAnchor`, `isScrollerAtTop`, `jumpScroll`,
   `scroll(by:)`. Keep the decoder that reads an old stored `"scroll"`
   Pointer Mode as Default (`SitePreferences.swift:144`).
   What the owner loses: swiping a page with momentum.
7. *Doc comment fixed.* Arrow Buttons (`ArrowButtons`, `BrowserSettings.swift:546`) is not tied
   to Scroll mode: Click Only and Drag mode use it. Only its doc comment
   (`:545`) is stale.

## Names only (later, when no branch touches the input code)

8. `InputMode.cursor` now means "neither scrolling nor dragging": about 24
   uses in the view controller and `PhoneRemote.swift:838`, `:845`. Agent
   access reports `mode cursor` (`AgentInspector.swift:150`,
   `AgentAccess.swift:297`; `AgentAccessTests.swift:69`, `:88`).
9. "Link mode" for smart focus: `isLinkMode` (29 uses), `applyLinkMode`,
   `LinkModeTests`, `ArrowPress`'s `linkMode:` parameter.
10. `TouchSurface` and its `links` case (`BrowserSettings.swift:563`), stored
    under `settings.touchSurface` as `links`, `movePointer` and `clicksOnly`;
    `SitePointerMode.pointer = "cursor"` (`SitePreferences.swift:26`); the
    phone's choice list (`RemoteCommand.swift:379`). They also appear in
    backups, `ProfileBackupTests` and UI-test launch arguments. The app is
    unreleased, so new stored values need no migration, but the backups and
    tests that hold them change with them.
