# A browser Apple would ship on Apple TV: reasoning and plan

Proposed 2026-11-12 and agreed with the owner the same day. Nothing here
is built. The rules are in [`DESIGN.md`](../../DESIGN.md); this page says
why each was chosen, what was rejected, what the owner decided, and in
which order to build it. The drawn screens are in
[`2026-11-12-safari-for-tvos-concept.html`](2026-11-12-safari-for-tvos-concept.html).

The owner's goal (2026-11-12): the app should feel like Safari for tvOS as
Apple would make it, fully native, modelled most closely on Safari for
visionOS, then on Safari for iPadOS 26 and 27, in tvOS 26 and 27's own
Liquid Glass language. We follow the design language. We do not
impersonate Safari: the app stays "Web Browser" and uses none of Apple's
names, icons or pictures.

## What this rests on

Three research reports written on 2026-11-12, kept outside the
repository with their reference screenshots (Apple's and the press's
pictures are copyrighted and stay out of it):

- visionOS Safari: Apple's Vision Pro guide, the Human Interface
  Guidelines and WWDC sessions.
- iPadOS, iOS and macOS Safari 26 and 27, and tvOS 26 and 27.
- An audit of today's app: 98 screenshots of main at `9005b28` in the
  tvOS 27.2 simulator.

I read the reports, looked at the screenshots, and read this repo's
`AGENTS.md`, [`TARGET.md`](../TARGET.md),
[`remote-controls.md`](../remote-controls.md),
[`engine.md`](../engine.md#the-menu), [`privacy.md`](../privacy.md),
[`storage.md`](../storage.md) and the UI code the audit names. I did not
reopen the web sources; the links under [Sources](#sources) are the ones
the reports give. I ran nothing on a simulator or the Apple TV.

Marked **(inference)** below: anything no source states and nobody
measured.

## Decisions

Each row: the decision, what in the research led to it, and what in
today's app it fixes.

| # | Decision | Research | Fixes today |
| --- | --- | --- | --- |
| 1 | One floating glass toolbar: Sidebar, Back, Forward, the address field (page menu, host, page offer, Reload), Share, New Tab, Tabs | visionOS 27's toolbar has this order, with three groups in one capsule [V1, V2]. iPadOS 26's Separate layout has the same groups [I1] | No persistent chrome; address, tabs and navigation sit in a full-screen menu of 46 buttons |
| 2 | Icon-only controls; the focused one's name shows under the toolbar | visionOS shows a symbol's label when you look at it [H-eyes]; tvOS always has a focused item | The owner's rule "every button has a text label" (2026-11-07) made 124 × 100 pt tiles, which is why the menu fills the screen |
| 3 | On a page the toolbar shrinks to a host-only pill; it hides when you scroll down and returns when you scroll up or reach the top | iOS 26 collapses the address bar to a host pill while you read [I2]. tvOS's tab bar scrolls away with content [H-tab]. The player hides its controls when idle | The status capsule exists but also carries the mode name and the blocked count |
| 4 | Play/Pause, Back on a tab's first page (when no other tab opened it), and Up past the page's top expand the toolbar; Down, Back or Play/Pause collapse it | tvOS: Back returns focus to the tab bar, and moving up at the top reaches it [H-tab, H-remote]. Play/Pause already opens the menu here | While page media plays tvOS keeps Play/Pause, so the menu cannot open (docs/bugs/2026-11-08-held-play-pause-missed.md). Two of the three ways do not need that button |
| 5 | One glass surface, plain buttons on it, a dark well for the address | "Never glass on glass", glass only on controls [H-mat]. visionOS: don't stack lighter materials [H-mat] | Glass buttons in a `GlassEffectContainer` flashed white on focus moves (docs/bugs/2026-11-08-menu-flash.md) |
| 6 | A sidebar on the leading edge: profile, Tabs, Private, Bookmarks, History, Settings | visionOS and iPadOS Safari sidebars [V1, I3]; the TV, Music and Podcasts apps on tvOS [T1]. Profiles switch from the top-left name on iPadOS [I4] | No sidebar; destinations are ten LIBRARY buttons in the menu and a Browse row on the start page |
| 7 | Tab overview: four 16:9 cards a row, focus on the current tab, a Tabs and Private switch in the header, close by Play/Pause or the held menu | visionOS 1's row of large thumbnails with a header [V3]; iPadOS 27's grid with a segmented switch [I3]; tvOS shelves [T2]. visionOS staged its close button after accidental closes [W303] | All Tabs opens on the first card; private cards are tinted purple; the swipe-up close fights Up |
| 8 | The address is the tvOS search screen: your sites first, then the engine | tvOS text entry: the linear keyboard, dictation, the iPhone's keyboard, "minimise text entry", suggestions and recents [T3]. iPadOS 27's suggestion panel: top hit, suggestions, On This Page [I5] | Results barely lift on focus; the private search screen looks like the normal one |
| 9 | Start page: Favorites, Continue Watching, Frequently Visited, Recently Closed as shelves (Privacy Report later). No wordmark, greeting, clock or Browse row | Safari's start page sections [I6, V4]; tvOS shelves and Continue Watching cards [T2]; 35% dimming under clear glass over bright media [H-mat] | The start page reads as a second home with its own navigation; three different grids for the same site object |
| 10 | The page menu: one glass menu from the address field, Zoom first | Safari's Page Menu sits at the leading end of the address field and starts with Page Zoom [I7, V2]. The tvOS player keeps actions within two steps [T4] | This Site's quick row of seven plus rows; the menu's PAGE and THIS SITE rows repeat parts of it |
| 11 | One panel style; Settings as a list of pages; engine internals under Advanced | tvOS lists; HIG layout numbers [T5] | Three title treatments; rule counts, compile times and SHA-256 values between choices; Back closes Settings from a pushed page |
| 12 | Focus is the system's lift and light platter; selected is an accent wash, a checkmark or a dot | tvOS focus states: unfocused, focused, highlighted, selected, unavailable [H-focus]. visionOS shows "toggled" as a white circle [H-btn], which is tvOS's focus look | A switch that is on is a full accent tile; with the Classic (white) accent it is close to a focused tile |
| 13 | Private is grey chrome and the word "Private", no purple | visionOS: the Private group turns the background grey [V5]. No source for iPadOS 26/27's private tint; for tvOS this is an **inference** | Purple pill, purple capsule, purple-tinted thumbnails; the search screen has no private look at all |
| 14 | Apple's tvOS text styles, nothing under 23 pt, text styles in code | The published sizes; tvOS 27's Larger Text and Apple's example of shelves going from six to four columns [T5, T6] | Fixed sizes from 18 to 140 pt; much 18 to 22 pt text |
| 15 | Dark only | The TV app is dark (**inference**: it does not follow Light appearance). One appearance to verify | Already dark only; now stated |
| 16 | Tokens in one module, with a parity test | The Stack design contract | `Theme` holds three things; the backdrop is duplicated; literals in most views |
| 17 | Dialogs are tvOS's own alerts, unstyled; the app's `TVDialog` is only the fallback | The owner's choice (2026-11-12): the exact system look. The phone remote cannot press a system alert by itself (docs/bugs/2026-11-10-phone-alert-buttons-do-nothing.md), so another branch adds a private trigger, checked at run time, and keeps `TVDialog` for when it is missing. This design changed twice on the day: system alerts, then `TVDialog`, then system alerts again | Nothing to restyle |

## What each of today's 46 menu buttons becomes

| Today (Play/Pause menu) | Proposed place |
| --- | --- |
| Address bar | Toolbar: address |
| Header: profile picture | Sidebar: first row |
| Header: blocked count, This Site | Page menu: Block Ads row; Website Settings |
| Header: context slot (Play Video, Send Enter) | Toolbar: the page offer inside the address field |
| TABS: four thumbnails, All Tabs | Toolbar: Tabs (the overview) |
| TABS: New Tab, Close Tab | Toolbar: New Tab; Tabs held, or Play/Pause in the overview |
| GO: Back, Forward, Reload | Toolbar |
| GO: Home | Gone. New Tab opens the start page; favourites are on the search screen |
| GO: Top, Bottom, Clear Overlays | Page menu |
| GO: Scroll Mode | The held-Select mode cycle only |
| PAGE: Find, Reader, Zoom Out, level, Zoom In | Page menu |
| PAGE: Mobile (every site) | Settings only; the page menu has this site's Request Desktop Website |
| LIBRARY: Favorite | Share: Add to Favorites, Add Bookmark |
| LIBRARY: Bookmarks, History | Sidebar |
| LIBRARY: Tab History | Back or Forward held; a button in History's header |
| LIBRARY: Private Tab | New Tab held; the sidebar's Private row; the overview's Private side |
| LIBRARY: QR Code, Send to Phone | Share |
| LIBRARY: Phone Remote, Help | Settings |
| LIBRARY: Settings | Sidebar |
| THIS SITE: Block Ads, Dark, Request As | Page menu |
| THIS SITE: Pop-ups, Autoplay, JavaScript, Site's Player, More | Website Settings |

Result: nine or ten toolbar stops, a ten-row page menu, a four-item share
menu and a six-row sidebar.

## Alternatives rejected

- **Keep the menu, restyle it.** Cheapest, and the owner's menu rules
  (fixed places, eight a row, focus memory) stay as they are. Rejected:
  a full-screen control panel is the thing that does not feel like Apple,
  whatever its colours.
- **A tvOS tab bar** (the 68 pt bar, 46 pt from the top) with Start,
  Tabs, Bookmarks, History, Settings. It is the stock tvOS pattern.
  Rejected: a tab bar switches between sections of an app; a browser's
  top bar acts on one page (address, back, reload, share). The sidebar
  takes the sections instead, as the research suggested for more than
  five of them.
- **Three separate glass capsules**, as iPadOS 26 draws its groups.
  Closer to tvOS 26's own look than one visionOS capsule. Rejected for
  now: one surface is one focus row with one shape to keep legible over
  any page, and the owner asked for visionOS first. It is a styling
  change, not a structural one, if the owner prefers it.
- **Back always shows the toolbar first**, as tvOS's rule reads
  literally. Rejected: Back as "back a page" is the most used input on a
  page, and a second press for each would double it.
- **A pointer that reaches the toolbar**, so no focus change is needed.
  Rejected: tvOS chrome is focus-driven, the pointer is a picture that
  VoiceOver cannot use, and the research's eighth principle prefers focus
  to a pointer wherever focus can work.
- **An always-visible toolbar** that shrinks the page. Rejected: it takes
  150 pt from every page and every video, and tvOS content apps hide
  their bars.
- **Tabs in the toolbar** (iPadOS's compact tab bar). Rejected: each tab
  is a focus stop between you and the page.
- **A split view** (sidebar always beside Bookmarks, History, Settings).
  Rejected: two layouts for the tab overview (three columns beside the
  sidebar, four without), and more to build. The sidebar is an overlay;
  a screen opened from it closes back to it.
- **Keeping purple for Private.** The owner chose grey (answer 1).
- **A reading pill on a 4 s timer**, as today's capsule fades. It was the
  first proposal; the owner chose Safari's scroll behaviour (answer 3).
- **Back closes the tab whenever other tabs exist**, as today. The owner
  chose Safari's rule: only a tab that another tab opened (answer 2).
- **The Left edge of a shelf opens the sidebar**, as in the TV app.
  Deferred, not rejected: one more way to open it by accident. Worth a
  try on the TV once the sidebar exists.

## The owner's answers (2026-11-12)

The six questions this page asked, and what the owner decided. `DESIGN.md`
carries each answer in its rules.

1. **Private: grey or purple?** Grey chrome with the word "Private". No
   purple.
2. **Back on a tab's first page.** As Safari does: close the tab only if
   another tab opened it, and return to that tab. Otherwise Back shows the
   toolbar. No Home button; the start page is what an empty or new tab
   shows.
3. **The reading pill.** No timer. It hides when you scroll down and shows
   again when you scroll up or are at the top of the page.
4. **Icon-only toolbar buttons**, the focused one's name under the
   toolbar. Agreed; it replaces the 2026-11-07 rule that every button has
   a text label.
5. **Privacy Report on the start page.** Not now. It is in ROADMAP's Later
   list.
6. **The tab overview's swipe-up close.** Gone. Play/Pause closes the
   focused tab, and the held-Select menu has Close Tab.

## What is uncertain

- **Sizes.** Apple publishes the safe area, the grid, the column widths,
  the text styles and the 66 and 56 pt control sizes. The toolbar's
  1244 × 90 pt, the 720 pt address field, the sidebar's 490 pt, every
  corner radius and the focus scale factors are ours (**inference**),
  derived from those numbers and the concentric rule.
- **Contrast over a page.** The 5.7:1 for white on the toolbar over a
  white page is arithmetic on the tint. The system's glass adds its own
  light. Measure on the TV in stage 6.
- **"Up past the top".** It depends on knowing that what scrolls under
  the pointer is at its top. Pages with an inner scroller or a sticky
  header may fool it. If it misfires on the TV, drop it: Play/Pause and
  Back remain.
- **The system `Menu` for the page menu.** Whether a tvOS `Menu` can
  hold a three-part Zoom row is unchecked. Stage 5 probes it.
- **System menus and the phone remote.** The phone cannot press a
  system alert's buttons without a private trigger. Nobody has checked
  whether it can press the items of a `contextMenu` or a `Menu`, which
  the app uses today for held Select and this design uses for the
  toolbar's held menus and Share. If it cannot, they need the same
  trigger or become the app's own glass menu. Check before stage 4.
- **The alert trigger** is private API on another branch. This design
  only assumes it lands; if it does not, dialogs are `TVDialog` and need
  tokens after all.
- **Larger Text.** The research says tvOS 27 has it and gives Apple's
  six-to-four example; how SwiftUI reports the size on tvOS is unchecked
  here.
- **The pill and the scroll.** The pill needs the page's scroll
  direction and whether it is at its top. A page that scrolls inside an
  inner area, or not at all, reports neither; there the pill stays. Check
  on a video site on the TV.
- **Which tab opened a tab.** The app does not record it today
  (`BrowserTab` and `TabManager` have no opener). Stage 6 adds it; whether
  it should survive a relaunch with the saved session is undecided, and
  the default is that it does not.
- **Back in the toolbar of an empty tab** (close it when there are others,
  else leave the app) is our reading; the owner's answer covers a tab
  that has a page.
- **Whether tvOS dims idle content by itself** for our screens, or only
  in Apple's apps, is unchecked. The 10 s toolbar timeout is ours; the
  owner has not been asked about it.
- **The TV button and Picture in Picture** behave as
  `remote-controls.md` already says, unseen on the simulator.

## The plan

Six stages, in the order the audit suggests, then a check on the TV. Each
stage is a branch that goes through `mise run gate`, and each leaves the
app usable. None has started. The stages, their order and scope are also
in [`ROADMAP.md`](../ROADMAP.md) under step 6 of Next, which is the plan
of record; this section adds the files, the risks and the docs and tests
each stage changes.

### Stage 1: tokens

- **Scope.** The token module and its parity test; text styles in place
  of fixed sizes; the radius and colour literals replaced; the duplicate
  backdrop removed. No screen changes its structure. Screens will shift a
  little: 18 to 22 pt text becomes 23 or 25 pt.
- **Files.** New `Packages/BrowserCore/Sources/BrowserCore/DesignTokens.swift`
  and its test (parses `DESIGN.md`'s front matter, both directions).
  `Browser/UI/Components.swift` (`Theme`, `PanelBackground`,
  `SectionHeader`, `PrivatePill`, `SiteTile`, `FaviconView`),
  `Browser/Browser/CursorView.swift` (`ChromeGlass`, the HUD, the toast,
  the pointer and ring sizes), `Browser/UI/PageEntryViewController.swift`
  (its copy of the backdrop), `Browser/UI/TabHistoryView.swift` and
  `Browser/Profiles/PinPadView.swift` (stray literals), then every view's
  `.system(size:)`.
- **New checks.** A lint script in `scripts/lint/` that fails on colour,
  font-size and corner-radius literals outside the module, added to
  `mise run lint`. The first run of `@google/design.md`, by hand, its
  version and warnings recorded in `DESIGN.md` (a pinned dev dependency
  only after its release is seven days old).
- **Risk.** Low. Text that grows can truncate: check Turkish.
- **Docs.** `DESIGN.md` gains the pointer's tokens. `TARGET.md`'s Liquid
  Glass row links to `DESIGN.md`.

### Stage 2: one panel style and the Settings Back fix

- **Scope.** `PanelContainer` takes the panel style (Title 2, safe area,
  the 1160 pt list column). Settings becomes a list of pages with
  Advanced last. Back in a pushed page goes back one page, decided in one
  place. The Remote Controls Guide is corrected for today's controls and
  its button says Done when opened from Help. "Forget All Phones" is
  red; the Profiles header matches the others; the new profile's name
  field gets a placeholder; the PIN pad's bottom row joins the grid.
- **Files.** `Browser/UI/Components.swift`, `SettingsView.swift`,
  `AdBlockingView.swift`, `SearchEnginesView.swift`,
  `UserscriptsView.swift`, `ExtensionsView.swift`, `MyFiltersView.swift`,
  `ICloudSection.swift`; `Browser/Profiles/ProfileEditView.swift`,
  `PinPadView.swift` and `ProfilePicker.swift`; `SettingsCatalog` in BrowserCore (the phone's
  Settings page reads it, and its test reads the Settings files).
- **Tests first.** A focus UI test per pushed page for
  docs/bugs/2026-11-12-settings-pushed-page-back.md; a test that ties
  the guide's rows to `ModeCycle` and the hold's two cases for
  docs/bugs/2026-11-12-remote-controls-guide-out-of-date.md.
- **Risk.** Medium. The phone remote lists Settings' rows; moving rows
  between pages changes what `e2e` finds. Run `e2e` and `e2e-secure` in
  full.
- **Docs.** `engine.md` (Settings), `remote.md` if the phone's Settings
  page changes, both bug files' status.

### Stage 3: start page and Top Shelf

- **Scope.** The start page as shelves on the grid; no wordmark, greeting,
  clock, search card or Browse row. Until stage 6 the page keeps one
  search field at the top, in the toolbar's place, and Play/Pause still
  opens the menu. A native error screen replaces the blank page. Site
  tiles get the globe for non-name hosts and the black-or-white letter.
  Top Shelf tiles follow the same cell rules (another branch builds its
  layouts; this stage only aligns the look).
- **Files.** `Browser/UI/StartPageView.swift`, `ContinueWatchingRow.swift`,
  `Components.swift` (`SiteTile`, `FaviconView`),
  `Browser/Browser/BrowserViewController.swift` (the stopped-load notice,
  the load error), `TopShelf/ContentProvider.swift`.
- **Not in this stage.** The Privacy Report shelf and its counter
  (owner, 2026-11-12: later).
- **Risk.** Low. Mind `RemoteSurfaceView.isCovered` and the fade-in
  focus request ([`engine.md`](../engine.md#focus)).
- **Docs.** `engine.md` (the start page), `remote-controls.md` (the start
  page column loses the Continue Watching Play/Pause case).

### Stage 4: tabs, bookmarks, history and the search screen

- **Scope.** The tab overview (header, Tabs and Private sides, focus on
  the current tab, no swipe-up close). Bookmarks as site tiles on the
  shared cell; History as a list in the column. Tab History restyled with
  tokens, its map unchanged. The search screen: favourites first, the
  result order, a focus lift on every row, the private look, "Find on
  This Page".
- **Files.** `Browser/UI/LibraryViews.swift`, `PageThumbnail.swift`,
  `TabHistoryView.swift`, `AddressSearchView.swift`,
  `FindBarView.swift`; `SearchSuggestions` and `BookmarkRows` in
  BrowserCore for the order (tested there).
- **Risk.** Medium. Private grouping must not write anything
  (`PrivateTabs`); the App Switcher's private cover is unaffected.
- **Docs.** `engine.md` (The menu's TABS paragraph on closing cards),
  `remote-controls.md` (Tabs grid column: the swipe; Search), `privacy.md`
  (how a private tab is marked).

### Stage 5: This Site becomes the page menu and Website Settings

- **Scope.** The ten-row page menu, and Website Settings as a panel in the
  stage 2 style. Until stage 6 the menu's This Site button opens the page
  menu. Probe the system `Menu` first.
- **Files.** `Browser/UI/SiteSettingsView.swift` (split in two);
  `SiteSwitches`, `MenuActions` and `MenuLayout` in BrowserCore
  (`menuBehavior` for the rows that stay open, the focus memory narrowed
  to this menu).
- **Risk.** Medium. A change that needs a reload must still reload when
  the menu closes; in a private tab the choices stay in `PrivateSession`.
  The phone's Page tab uses the same model and should not change.
- **Docs.** `engine.md` (This Site), `remote-controls.md` (Panels).

### Stage 6: the toolbar and the sidebar replace the menu

The large one. Three branches, each merged on its own:

- **6a, the toolbar and the pill.** A SwiftUI toolbar in a hosting
  controller over the page, not presented modally, so page media plays on
  under it. A state machine in BrowserCore (`hidden`, `pill`, `expanded`,
  with the inputs, the scroll direction and the idle timer as events) and
  a pure "what does Back do" function, both tested there. A tab records
  which tab opened it (a link in a new tab, `window.open`, Tab History's
  open in a new tab), so Back on its first page can return there. The
  page reports its scroll direction and whether it is at its top
  (`PageScroll`), which drives the pill. `FocusGuard` learns the new order: the
  newest presented screen, the expanded toolbar, the start page, the
  page. The status capsule becomes the pill. The old menu stays reachable
  from a temporary More button until 6c.
- **6b, the sidebar**, with the profile row, and the Share menu.
- **6c, remove the menu.** `BrowserMenuView.swift` goes, with `MenuRows`,
  `RecentTabs` and the menu's part of `MenuFocusMemory`; the guide is
  rewritten for the toolbar; the temporary button goes.

- **Files.** `Browser/Browser/BrowserViewController.swift`
  (`handlePlayPause`, `handlePlayPauseHold`, the Back chain in
  `pressesBegan`, `presentPanel`, `presentSearch`, `coveringScreen`, the
  HUD), `CursorView.swift`, `RemoteSurfaceView` (Up past the top),
  `Browser/UI/BrowserMenuView.swift`, `Browser/Remote/PhoneScreen.swift`
  (the phone's Menu button and its list of the toolbar's controls),
  `BrowserViewController+Keyboard.swift` (unchanged shortcuts, checked).
  BrowserCore: `MenuActions`, `MenuLayout`, `FocusGuard`, `EdgePush`,
  `LinkNavigation`, and the two new files.
- **Tests.** BrowserCore: the state machine, the Back function, the
  toolbar's order and what is dimmed. UI: `testMenuRowsFitTheScreen`
  becomes "the toolbar fits the safe area and has at most ten stops";
  `FocusTransitions` gets every row of DESIGN.md's focus table;
  `scripts/ui/menu-flash.py` runs over the toolbar; `RemotePresses`,
  `LinkModeTests`, the monkey and the full `e2e` and `e2e-secure`.
- **Risk.** High. The input model changes, the phone remote mirrors it,
  and focus between a UIKit surface and a non-modal SwiftUI overlay is
  where this app has had most of its focus bugs. Contrast over a white
  page, "Up past the top" and Play/Pause over playing media need the
  Apple TV.
- **Docs.** `engine.md`: "The menu" becomes "The toolbar", and Focus is
  updated. `remote-controls.md`: the Menu column becomes Toolbar and
  Sidebar, with the new Back and Play/Pause cells, Free slots revised.
  `remote.md` and `device-checklist.md` (new rows for the TV).
  `README.md`'s feature list. Turkish for every new string.

### Stage 7: accessibility and the TV

- **Scope.** Larger Text column drops, Reduce Transparency, Increase
  Contrast and Reduce Motion on every screen, VoiceOver names for the
  toolbar. Measure contrast on the TV over a white and a black page.
  Tune the 10 s toolbar timer and the pill's scroll thresholds with the
  owner's remote. Try the Left-edge
  sidebar.
- **Risk.** Low, but it is the stage that proves the others.
- **Docs.** A done entry in `docs/roadmap/done/`; `DESIGN.md` loses
  "proposed".

## Sources

As cited by the research reports; not reopened for this page.

Apple, Vision Pro guide and support:

- [V1] Browse the web: <https://support.apple.com/guide/apple-vision-pro/browse-the-web-tan714802d1a/visionos>
- [V2] The same guide for visionOS 27, and its page-settings and tab
  glyphs: <https://support.apple.com/guide/apple-vision-pro/open-and-close-tabs-tan235ccba1e/27/visionos/27>
- [V3] Use tabs, visionOS 1.0: <https://support.apple.com/guide/apple-vision-pro/open-and-close-tabs-tan235ccba1e/1.0/visionos/1.0>
- [V4] Browse the web, visionOS 1.0 (the sidebar, the start page): <https://support.apple.com/guide/apple-vision-pro/browse-the-web-tan714802d1a/1.0/visionos/1.0>
- [V5] The guide's private browsing page (the report names it without an
  address)
- Curved windows: Apple support article 149067

Apple, iPad guide:

- [I3] Organize your tabs: <https://support.apple.com/guide/ipad/organize-your-tabs-ipadf5a4dd79/ipados>
- [I4] Safari profiles: <https://support.apple.com/guide/ipad/create-multiple-safari-profiles-ipadb24579ee/ipados>
- [I5] Search for websites: <https://support.apple.com/guide/ipad/search-for-websites-ipadb180ef4b/ipados>
- [I6], [I7] The iPad guide's start page and Page Menu pages (named in
  the report without addresses)

Apple, Human Interface Guidelines
(<https://developer.apple.com/design/human-interface-guidelines/>), the
pages the reports name: [H-mat] Materials, [H-focus] Focus and selection,
[H-tab] Tab bars, [H-btn] Buttons, [H-eyes] Eyes, [H-remote] Remotes,
Ornaments, Toolbars, Windows, Sidebars, [T5] Layout and Typography,
[T3] Virtual keyboards and Searching, [T4] Playing video, Top Shelf.

Apple, WWDC: WWDC23 sessions 10076 and 10279 (Safari and the web on
visionOS); WWDC25 sessions 237 and [W303] 303 (custom hover effects,
Safari's tab close button and profile button); WWDC26 session 204.

Apple, other: [T6] tvOS 27's Larger Text and the six-to-four column
example (the report gives no address); the Siri Remote guide,
<https://support.apple.com/102337>; WebKit blog 17118,
<https://webkit.org/blog/17118/>.

Press:

- [I1] 9to5Mac, the compact tab bar in 26.4: <https://9to5mac.com/2026/03/26/macos-tahoe-26-4-and-ipados-26-4-add-compact-tab-bar-in-safari/>
- [I2] MacStories, iOS and iPadOS 26 review, Safari: <https://www.macstories.net/stories/ios-and-ipados-26-the-macstories-review/16>
- MacStories, visionOS 26 review, spatial browsing: <https://www.macstories.net/stories/visionos-26-the-macstories-review/4/>
- [T1], [T2] MacStories, tvOS 26 overview: <https://www.macstories.net/news/tvos-26-the-macstories-overview/>; 9to5Mac, tvOS 26: <https://9to5mac.com/2025/09/15/apple-releases-tvos-26-software-update-for-apple-tv-heres-whats-new/>

In this repository: the Stack design contract's rules as quoted in
[`TARGET.md`](../TARGET.md) (Liquid Glass placement);
[`remote-controls.md`](../remote-controls.md);
[`engine.md`](../engine.md#the-menu).

## Decisions of 2026-11-13, not yet worked into DESIGN.md or the concept page

The owner settled these after a second round with the design agent and an
independent review. DESIGN.md, the stages and the concept page still need
updating to match; nothing here is built.

- **Play/Pause cycles:** page, then the toolbar (focus on the address), then
  the sidebar (the toolbar stays), then back to the page. Back closes one
  step at a time.
- **Reading pill:** shows when the site changes and while a page loads, then
  hides. It carries the word Private in a private tab and never shows over a
  playing video. No scroll-direction logic.
- **Back on a tab's first page:** closes the tab only if another tab opened
  it, and returns there; otherwise it shows the toolbar. Only a second,
  consecutive Back then leaves the app; if Play/Pause or Up raised the
  toolbar, Back collapses it. A New Tab counts as opened by the tab you were
  on until it loads a page. Which tab opened which is not kept across a
  relaunch.
- **No idle collapse** of the expanded toolbar (the 10 s timer is dropped).
- **Up past the top** shows the toolbar only when the scroller under the
  pointer is at its top; check on the TV before shipping.
- **No Home button,** on the condition that the search screen shows
  Favorites before anything is typed.
- **Smart focus is the default** way to use a page (a refined Links mode,
  owner 2026-11-13): a swipe moves focus to the next link in that
  direction, and when there is none on screen that way the page scrolls;
  Select clicks. No mode is shown for this. The pointer and Clicks Only stay
  available but are entered on purpose and rarely: from the page menu and
  held Select, remembered per site (the existing per-site Pointer Mode).
  Scroll mode folds into smart focus. The details (what held Select does,
  long text without links, custom video players, overlays, iframes) are
  settled by a trial on the owner's own sites on the TV; the current modes
  stay in the code until then.
- **Untinted system glass first;** a tint only if contrast measured on the
  TV fails. One capsule or three glass groups: compare both on the TV.
- **Left at the leading edge opens the sidebar:** to try in stage 7.
- **Light and Dark:** follow the system's appearance from stage 1; tokens get
  light and dark values.
- **Tabs in the sidebar:** the sidebar lists the open tabs. Top to bottom:
  profile; a segmented switch "N Tabs | Private N" (the same control as the
  All Tabs header, built so tab groups can join it later); New Tab; the tab
  rows (favicon and one-line title, a trailing glyph only for sound or
  loading); Bookmarks, History and Settings pinned at the bottom. Private
  titles never show on the normal side. Focus lands on the current tab. The
  sidebar is wide (about a third of the screen); the narrow one is compared
  on the TV. The focused tab's saved picture shows large behind the sidebar.
  Held Select on a row: Close Tab, Close Other Tabs, Move, Add Bookmark,
  Show All Tabs. One tab order for the list and the grid.
- **All Tabs (the grid of page pictures) stays,** for telling similar tabs
  apart, Close All and Reopen Closed. Play/Pause there returns to the page;
  a tab closes from held Select. This replaces the 2026-11-12 answer that
  Play/Pause closes the focused tab.
- **Research: a Vision fallback for smart focus.** Smart focus works from
  the page's own structure first (links, buttons, form fields, elements
  that act as buttons, video). Only when a page offers nothing clickable
  where the owner points (a canvas, a player drawn as one picture) does the
  app take a screenshot and use Apple's Vision framework, on the TV, to find
  text and button-like areas and offer them as focus targets. Nothing leaves
  the TV. Apple's own on-device language model (FoundationModels) is marked
  unavailable on tvOS in the 27.2 SDK, and a large vision-language model does
  not fit the Apple TV; a small Core ML model of our own is the step after
  Vision, if Vision alone is not enough.
- **Research: Translate.** The Translation framework is in the tvOS 27.2 SDK
  and not marked unavailable, so "no translation API on tvOS" may be wrong.
  Test it on the TV; if it works, Translate joins the page menu.
- **iCloud sync deletes everywhere:** deleting a profile on one Apple TV
  deletes it on every Apple TV that syncs, and the confirmation says so
  ("This deletes the profile on all your Apple TVs"). Today the other TVs
  keep it, marked "only on this TV"; that changes. Profiles with a PIN do
  not sync, so this never touches them. Settings > iCloud keeps its switch
  per TV and its separate, confirmed Remove from iCloud.

## Answers of 2026-11-14, not yet worked into DESIGN.md or the concept page

The owner accepted all eight suggestions and set the page zoom to 175%.

- **Toolbar access:** Up at the top of the page is the main way to raise
  the toolbar, and Play/Pause is a shortcut. Up also works while a video
  plays, when Play/Pause belongs to the video.
- **Start page:** Continue Watching comes first when it holds anything,
  Favorites after it.
- **Smart focus feel:** each move plays the tvOS focus click, and the
  highlight slides from one element to the next and takes its shape. Check
  first that tvOS lets an app play that sound; without it the highlight
  moves in silence.
- **Teaching:** no tutorial screen. The Remote Controls Guide stops opening
  at a profile's first launch and stays in Settings; a short hint shows
  once instead, such as "Swipe up for the toolbar".
- **Launch:** the app opens on the last tab, where the owner left it. The
  start page shows only in a new tab.
- **Profiles:** the profile row and switcher stay hidden until a second
  profile exists. Settings keeps Add Profile.
- **Page zoom:** Default Page Zoom starts at 175% (100% today); the owner's
  sites fit at that size. Each site keeps its own zoom, as now. A page with
  a fixed width over about 1,100 px scrolls sideways at 175%, and its own
  zoom or Fit to Width covers it.
- **Loading:** a thin progress line runs inside the reading pill, as in
  Safari's address bar.
- **Back on an empty tab** that no tab opened (the start page, such as
  the only tab): with other tabs open, Back closes this tab and returns to
  the previous one; as the only tab, Back leaves the app, as it does on
  the main screen of any tvOS app. This settles the empty-tab point under
  What is uncertain.
