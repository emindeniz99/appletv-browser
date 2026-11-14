# Stage 7 audit: Light and accessibility on main 6c73c3f (2026-11-14)

An audit agent checked the finished screens in the tvOS 27.2 simulator under
each appearance and accessibility setting; 27 findings. Design stage 7
([`ROADMAP.md`](../ROADMAP.md), 6g) works through them. Its screenshots were
not kept. Line numbers refer to main `6c73c3f`, before stage 6's toolbar
and sidebar. Severity: unreadable, ugly, minor.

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
- L2 (unreadable focus). Worst #4. Fix: a platter token that flips, or a
  white platter with a `hairline-contrast` ring.
- L3 (ugly). Menu glass has no edge over a white page; page text bleeds
  through (also faintly in Dark). Fix: `hairline` stroke on glass shapes,
  stronger tint.
- L4 (unreadable). Worst #3.
- L5 (ugly). Capsule has no edge on a white page; the toast loses its
  capsule. `ChromeGlass` `CursorView.swift:458-464`, `ToastView` `:396-450`,
  `HintToast.swift:48`. Private capsule fine (~4.8:1); purple remains
  (`CursorView.swift:228,361`, `Components.swift:787`).
- L6 (unreadable). Worst #2, also in the sidebar. Fix: a white platter
  token, not `primary`.
- L7 (unreadable glyph). Favourite star `favorite` Light `#B25000` on
  `badge-disc` (black 60%) ~1.1:1 (`Components.swift:236-238`). Fix: always
  the Dark value `#FFD60A`.
- L8 (ugly, ~100 places). System `.secondary`/`.tertiary` instead of
  `Theme.color(.secondary)`; `foregroundStyle(.secondary)` in 29 files
  (e.g. `LibraryViews.swift:519-520`, `TabHistoryView.swift:168,264`,
  `SettingsView.swift` x10, `PhoneRemoteView.swift` x6, `PinPadView.swift`).
  Fix: replace, and extend `scripts/lint/design-tokens.py` to flag
  `.secondary`, `.tertiary`, `.white`, `.black`, `.orange` and the like.
- L9 (ugly to unreadable). System `.orange/.green/.yellow/.red` for status;
  use `warning`, `positive`, `destructive`. `UserscriptsView.swift:44,46,166,227`;
  `ExtensionsView.swift:83,115,138,215,225,227,294`;
  `UserscriptInstallView.swift:138,140,159,177,236,241,247`;
  `AdBlockingView.swift:202`; `SearchEnginesView.swift:207`;
  `SiteSettingsView.swift:431`; `PhoneRemoteView.swift:36,40,51`;
  `PairedPhoneRow.swift:43`; `ProfileEditView.swift:56`.
- L10 (minor). White `surface-raised` cards and favicon plates on
  `neutral` ~1.1:1, edge only from the shadow. `PhoneRemoteView.swift:159`
  `.white.opacity(0.08)` invisible in Light.
- L11 (unreadable). Worst #1. Fix: `primary` for keys and dots. Picker fine.
- L12 (unreadable, goes with stage 6d). Old Play/Pause menu: white on light
  glass. Do not repair.
- Not seen in Light: Website Settings for a site, All Tabs with a private
  tab, the narrow sidebar, empty start page and Bookmarks, the phone
  remote QR panel, the toolbar, the reading pill, smart focus (not on main
  then).

## Larger Text (AccessibilityXXXL)

Settings pages are right (value under label, picture dropped).
- T1 (ugly). Start page and Bookmarks keep six columns; titles truncate.
  `StartPageView.swift:16-40` fixed columns; only `Components.swift:606`
  reads `dynamicTypeSize`. Fix: columns from `isAccessibilitySize` (6 to 4).
- T2 (ugly). Favourite badge `.caption2` grows over the icon
  (`Components.swift:233-240`). Cap it.
- T3 (ugly). Page menu rows fixed 66 pt: text touches, "Request Desktop
  We…" and "Pointer M…" truncate, glyphs overlap checkmarks. Fix: minHeight
  and two lines.
- T4 (ugly). Sidebar switch truncates "Priv…", rows touch, a row under New
  Tab is clipped (`SegmentSwitch.swift` 54 pt segment, `SidebarView.swift`).
- T5 (minor). All Tabs keeps 4 columns (spec 3) but fits. Not checked: PIN
  pad, Tab History, error screen, search.

## Increase Contrast

- I1 (ugly). Nothing reads it (no `colorSchemeContrast`,
  `isDarkerSystemColorsEnabled`, `accessibilityDifferentiateWithoutColor`).
  DESIGN.md asks for a `hairline-contrast` edge on chrome, `secondary` at
  80% of `primary`, and a 2 pt accent outline on the selected wash. Only
  `PageMenuView.swift:390` uses `hairlineContrast`.
- I2 (minor). The page menu's own white platter ignores tvOS's High
  Contrast Focus Style.

## Reduce Transparency

- R1 (ugly). The system draws our glass opaque (Light `#F5F5F5`, Dark
  `#0B0B0B`), but DESIGN.md's `chrome-opaque` + `hairline` edge is not
  implemented; no edge over a white page. `PageMenuView.swift:410`,
  `ChromeGlass`, `HintToast.swift:48`.
- R2 (unreadable focus). As L2 (white platter on `#F5F5F5`, 1.1:1).

## Reduce Motion (from the code)

Already right: `SegmentSwitch.swift:91-111`, `Components.swift:607,678`,
`PinPadView.swift:167,252,261`.
- M1 (ugly). Focus growth ignores it: `TabHistoryView.swift:259` (1.32x,
  animated `:191-192`), `ProfilePicker.swift:261,270` (1.14x).
- M2 (ugly). Toast scales and springs (`CursorView.swift:443`); hint scales
  (`HintToast.swift:46`). Spec: fade.
- M3 (minor). Tab move/close animations (`SidebarView.swift:114,374,379,396,405`,
  `LibraryViews.swift:192,204`), spinner `.symbolEffect(.rotate)`
  (`SidebarView.swift:361`), `StartPageView.swift:205`, `SiteSettingsView.swift:322`.
- M4 (minor, probably keep). Pointer glide (`CursorView.swift:41-198`,
  `BrowserViewController.swift:2169`): functional; decide.

## VoiceOver

- V1. Not runnable in this simulator (no VoiceOver row). From `wb ui`: tab
  rows named with selected state and actions; page menu and Settings rows
  named, switches carry On/Off; the status capsule has one combined label.
- V2. Recheck the toolbar after its merge: labels and identifiers exist on
  `feat/design-stage6a` (`ToolbarView.swift:110,177,213,241`) but no
  `accessibilityValue`.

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
