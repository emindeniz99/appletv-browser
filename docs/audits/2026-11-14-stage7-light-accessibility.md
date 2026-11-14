# Stage 7 audit: Light and accessibility on main 6c73c3f (2026-11-14)

An audit agent checked the finished screens in the tvOS 27.2 simulator under
each appearance and accessibility setting; 27 findings. Design stage 7
([`ROADMAP.md`](../ROADMAP.md), 6g) works through them. Its screenshots were
not kept. Line numbers refer to main `6c73c3f`, before stage 6's toolbar
and sidebar. Severity: unreadable, ugly, minor.

Each finding carries its status after design stage 7 part A (2026-11-15,
branch `feat/design-stage7a`): fixed in part A, or left for part B, which
restyles the stage 6 chrome once stage 6 ends.

| Setting | Findings |
| --- | --- |
| Light | 12 |
| Larger Text | 5 |
| Increase Contrast | 2 |
| Reduce Transparency | 2 |
| Reduce Motion | 4 |
| VoiceOver | 2 |

## tvOS 27.2 has no Liquid Glass setting

Checked every row of tvOS Settings in the simulator. General: Appearance
(Light, Dark; Automatic in the footnote), nothing about glass. Video and Audio:
nothing about glass. Accessibility > Display & Text Size: Bold Text, Text
Size, Reduce Transparency, Increase Contrast, Focus Style (Default or High
Contrast), Differentiate Without Color, Dim Flashing Lights, Color Filters,
Light Sensitivity, Reduce White Point. Accessibility > Motion: Reduce Motion,
Auto-Play Video Previews. No Clear versus Tinted. The app can follow Reduce
Transparency and Increase Contrast; today it reads neither, nor Focus Style,
Bold Text or Differentiate Without Color.

## The five worst

1. PIN pad unusable in Light: white digits on white keys, white dots on a
   near-white backdrop. `PinPadView.swift:426` (`PinKeyLabel`, `Color.white`),
   `:243-244` (dots).
2. Focused segment of the All Tabs and sidebar switch is a black blob in
   Light: `SegmentSwitch.swift:105` fills with `Theme.color(.primary)`, `:97`
   uses `label-on-focus`, both black in Light.
3. Status capsule over a site-coloured page: black on dark (~1.8:1).
   `CursorView.swift:307-311` assumes a white label on `siteTint`; the label
   is `Theme.uiColor(.primary)`. The reading pill must pick its label from
   the tint, not the appearance.
4. Page menu focus platter white on white glass over a white page, 1.02:1
   (Light, Light + Reduce Transparency, Light + Increase Contrast).
   `PageMenuView.swift:389` (`Color.white`) over `chrome-tint` at `:410-411`;
   no glass edge, page text ghosts through.
5. System `.secondary` (3.58:1) and `.tertiary` (2.82:1) text in Light in
   about 100 places; placeholders 2.86:1; system orange ~2.2, green ~2.0,
   yellow ~1.4. The `secondary` token is 5.3:1.

## Light

The tokens work: Settings, start page, new tab, error screen, search, All
Tabs, Bookmarks, History, Tab History, the picker, the alerts, the sidebar,
the page menu over a dark page all read correctly.

- L1 (blocking infrastructure). Forced Dark in `Info.plist:74`
  (`UIUserInterfaceStyle` Dark) and `Components.swift:17`
  (`appearance = .dark`). `Theme.color`/`uiColor` return one fixed colour;
  UIKit views read them once at init (`StatusHUDView`, `ToastView`,
  `ChromeGlass.effect()` at `CursorView.swift:458-464`, `PrivatePillView`
  ~`:361-370`). Fix: drop the plist key, dynamic colours
  (`UIColor(dynamicProvider:)`), re-read in `traitCollectionDidChange`.
  **Part A: the shared part fixed.** `Theme.color`/`uiColor` and the
  accent are dynamic, `Theme.cgColor` serves layers; the forced Dark stays
  until part B, and `-WBAppearance` shows Light. **Left for part B:** the
  `CursorView` views, and dropping the key.
- L2 (unreadable focus). Worst #4. Fix: a platter token that flips, or a
  white platter with a `hairline-contrast` ring.
  **Left for part B.**
- L3 (ugly). Menu glass has no edge over a white page; page text bleeds
  through (also faintly in Dark). Fix: `hairline` stroke on glass shapes,
  stronger tint.
  **Left for part B.**
- L4 (unreadable). Worst #3.
  **Left for part B.**
- L5 (ugly). Capsule has no edge on a white page; the toast loses its
  capsule. `ChromeGlass` `CursorView.swift:458-464`, `ToastView` `:396-450`,
  `HintToast.swift:48`. Private capsule fine (~4.8:1); purple remains
  (`CursorView.swift:228,361`, `Components.swift:787`).
  **Left for part B.**
- L6 (unreadable). Worst #2, also in the sidebar. Fix: a white platter
  token, not `primary`.
  **Left for part B.**
- L7 (unreadable glyph). Favourite star `favorite` Light `#B25000` on
  `badge-disc` (black 60%) ~1.1:1 (`Components.swift:236-238`). Fix: always
  the Dark value `#FFD60A`.
  **Part A: fixed.**
- L8 (ugly, ~100 places). System `.secondary`/`.tertiary` instead of
  `Theme.color(.secondary)`; `foregroundStyle(.secondary)` in 29 files
  (e.g. `LibraryViews.swift:519-520`, `TabHistoryView.swift:168,264`,
  `SettingsView.swift` x10, `PhoneRemoteView.swift` x6, `PinPadView.swift`).
  Fix: replace, and extend `scripts/lint/design-tokens.py` to flag
  `.secondary`, `.tertiary`, `.white`, `.black`, `.orange` and the like.
  **Part A: fixed outside the chrome**, and the lint flags system colours;
  the chrome files are exempt until part B. The `Form` headers, footers
  and text field placeholders followed in the review fixes below.
- L9 (ugly to unreadable). System `.orange/.green/.yellow/.red` for status;
  use `warning`, `positive`, `destructive`. `UserscriptsView.swift:44,46,166,227`;
  `ExtensionsView.swift:83,115,138,215,225,227,294`;
  `UserscriptInstallView.swift:138,140,159,177,236,241,247`;
  `AdBlockingView.swift:202`; `SearchEnginesView.swift:207`;
  `SiteSettingsView.swift:431`; `PhoneRemoteView.swift:36,40,51`;
  `PairedPhoneRow.swift:43`; `ProfileEditView.swift:56`.
  **Part A: fixed.**
- L10 (minor). White `surface-raised` cards and favicon plates on
  `neutral` ~1.1:1, edge only from the shadow. `PhoneRemoteView.swift:159`
  `.white.opacity(0.08)` invisible in Light.
  **Part A: fixed**: a `hairline` edge on cards and plates in Light.
- L11 (unreadable). Worst #1. Fix: `primary` for keys and dots. Picker fine.
  **Part A: fixed.**
- L12 (unreadable, goes with stage 6d). Old Play/Pause menu: white on light
  glass. Do not repair.
  **Left for part B.**
- Not seen in Light: Website Settings for a site, All Tabs with a private
  tab, the narrow sidebar, empty start page and Bookmarks, the phone
  remote QR panel, the toolbar, the reading pill, smart focus (not on main
  then).

## Larger Text (AccessibilityXXXL)

Settings pages are right (value under label, picture dropped).
- T1 (ugly). Start page and Bookmarks keep six columns; titles truncate.
  `StartPageView.swift:16-40` fixed columns; only `Components.swift:606`
  reads `dynamicTypeSize`. Fix: columns from `isAccessibilitySize` (6 to 4).
  **Part A: fixed.**
- T2 (ugly). Favourite badge `.caption2` grows over the icon
  (`Components.swift:233-240`). Cap it.
  **Part A: fixed.**
- T3 (ugly). Page menu rows fixed 66 pt: text touches, "Request Desktop
  We…" and "Pointer M…" truncate, glyphs overlap checkmarks. Fix: minHeight
  and two lines.
  **Left for part B.**
- T4 (ugly). Sidebar switch truncates "Priv…", rows touch, a row under New
  Tab is clipped (`SegmentSwitch.swift` 54 pt segment, `SidebarView.swift`).
  **Left for part B.**
- T5 (minor). All Tabs keeps 4 columns (spec 3) but fits. Not checked: PIN
  pad, Tab History, error screen, search.
  **Part A: fixed** (3 columns).

## Increase Contrast

- I1 (ugly). Nothing reads it (no `colorSchemeContrast`,
  `isDarkerSystemColorsEnabled`, `accessibilityDifferentiateWithoutColor`).
  DESIGN.md asks for a `hairline-contrast` edge on chrome, `secondary` at
  80% of `primary`, and a 2 pt accent outline on the selected wash. Only
  `PageMenuView.swift:390` uses `hairlineContrast`.
  **Part A: fixed outside the chrome**: `secondary` and `hairline` follow
  the setting in the tokens, cards and our panels get an edge. **Left for
  part B:** the chrome's edges.
- I2 (minor). The page menu's own white platter ignores tvOS's High
  Contrast Focus Style.
  **Left for part B.**

## Reduce Transparency

- R1 (ugly). The system draws our glass opaque (Light `#F5F5F5`, Dark
  `#0B0B0B`), but DESIGN.md's `chrome-opaque` + `hairline` edge is not
  implemented; no edge over a white page. `PageMenuView.swift:410`,
  `ChromeGlass`, `HintToast.swift:48`.
  **Part A: fixed for our panels** (`panelSurface`). **Left for part B:**
  the page menu, `ChromeGlass`, the hint.
- R2 (unreadable focus). As L2 (white platter on `#F5F5F5`, 1.1:1).
  **Left for part B.**

## Reduce Motion (from the code)

Already right: `SegmentSwitch.swift:91-111`, `Components.swift:607,678`,
`PinPadView.swift:167,252,261`.
- M1 (ugly). Focus growth ignores it: `TabHistoryView.swift:259` (1.32x,
  animated `:191-192`), `ProfilePicker.swift:261,270` (1.14x).
  **Part A: fixed.**
- M2 (ugly). Toast scales and springs (`CursorView.swift:443`); hint scales
  (`HintToast.swift:46`). Spec: fade.
  **Left for part B.**
- M3 (minor). Tab move/close animations (`SidebarView.swift:114,374,379,396,405`,
  `LibraryViews.swift:192,204`), spinner `.symbolEffect(.rotate)`
  (`SidebarView.swift:361`), `StartPageView.swift:205`, `SiteSettingsView.swift:322`.
  **Part A: fixed** in `LibraryViews`, `StartPageView` and
  `SiteSettingsView`. **Left for part B:** `SidebarView`.
- M4 (minor, probably keep). Pointer glide (`CursorView.swift:41-198`,
  `BrowserViewController.swift:2169`): functional; decide.
  **Owner's decision**, unchanged in part A.

## VoiceOver

- V1. Not runnable in this simulator (no VoiceOver row). From `wb ui`: tab
  rows named with selected state and actions; page menu and Settings rows
  named, switches carry On/Off; the status capsule has one combined label.
- V2. Recheck the toolbar after its merge: labels and identifiers exist on
  `feat/design-stage6a` (`ToolbarView.swift:110,177,213,241`) but no
  `accessibilityValue`.

## Design check of part A (2026-11-15)

A design check of the part A screenshots found these; all are fixed on
`fix/design-stage7a-review`, with before and after screenshots in the
session's scratchpad.

- R-1. `Form` section headers, footers and string section titles were the
  system's grey: 2.82:1 in Light, 2.60:1 in Dark. Fixed: `FormNote`
  draws them in `secondary`, and the tokens lint fails on one without it.
- R-2. Text field placeholders: 2.85:1 at rest, 1.68:1 focused; on
  Extensions the placeholder was the field's only label. Fixed:
  `FormTextField` (`secondary` at rest, `secondary`'s Light value on the
  focused white field), an "Install from an Address" header on
  Extensions, and a shorter placeholder.
- R-3. PIN pad keys white on white in Light (1.12:1), and at XXXL the
  bottom key ended 8 pt past the safe area. Fixed: the system's bordered
  keys (grey at rest, white focused), and at the accessibility sizes
  104 pt faces and tighter gaps (the bottom row now ends at 1016 pt).
- R-4. All Tabs' header at XXXL in Turkish: labels truncated, "Yeni
  Sekme" wrapped. Fixed: at the accessibility sizes a panel's header
  buttons go on their own row; New Tab and More keep one line. The
  segment switch's own truncation waits for part B.
- R-5. Bookmarks' hint line overlapped the grid at XXXL. Fixed: it sits
  under the grid, inside the scroll view.
- Also: `destructive`'s Light value is `#C40012` (Clear History on its
  grey button reaches 4.5:1); site tile titles take two lines at the
  accessibility sizes; All Tabs' card with no page is `surface-raised-2`
  in Light; Install Userscript's excluded patterns put "Except" in a
  caption over the pattern, which is cut in the middle.
- Left for part B: the segment switch's focus and selected colours and
  its track's edge, and the system's chevrons.

## How to set these in the tvOS simulator (simctl ui is unsupported on tvOS)

- Light/Dark: tvOS Settings > General > Appearance, driven with `axe key`.
- Reduce Motion / Reduce Transparency / Increase Contrast:
  `simctl spawn <udid> defaults write com.apple.Accessibility
  ReduceMotionEnabled | EnhancedBackgroundContrastEnabled | DarkenSystemColors
  -bool true`, then `simctl spawn <udid> notifyutil -p
  com.apple.accessibility.cache.reduce.motion | enhance.background.contrast |
  darken.system.colors` (live).
- Larger Text: `defaults write com.apple.UIKit
  UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityXXXL`,
  then relaunch.
