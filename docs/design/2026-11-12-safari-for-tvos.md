# A browser Apple would ship on Apple TV: reasoning and plan

Proposed 2026-11-12 and agreed with the owner in four rounds, on
2026-11-12, 2026-11-13 and twice on 2026-11-14. Where the rounds differ, the later
one stands; the three dated sections at the end are the decision log.
Nothing here is built. The rules are in [`DESIGN.md`](../../DESIGN.md); this page says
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

Each row: the decision as it stands after all four rounds, what in the
research led to it, and what in today's app it fixes.

| # | Decision | Research | Fixes today |
| --- | --- | --- | --- |
| 1 | One floating glass toolbar: Sidebar, Back, Forward, the address field (page menu, host, page offer, Reload), Share, New Tab, Tabs | visionOS 27's toolbar has this order, with three groups in one capsule [V1, V2]. iPadOS 26's Separate layout has the same groups [I1] | No persistent chrome; address, tabs and navigation sit in a full-screen menu of 46 buttons |
| 2 | Icon-only controls; the focused one's name shows under the toolbar | visionOS shows a symbol's label when you look at it [H-eyes]; tvOS always has a focused item | The owner's rule "every button has a text label" (2026-11-07) made 124 × 100 pt tiles, which is why the menu fills the screen |
| 3 | On a page the toolbar shrinks to a pill with the site's name. It shows while a page loads and when the site changes, then hides | iOS 26 collapses the address bar to a host pill while you read [I2]. tvOS's tab bar scrolls away with content [H-tab]. The player hides its controls when idle | The status capsule exists but also carries the mode name and the blocked count |
| 4 | Play/Pause raises the toolbar and cycles page, toolbar, sidebar, page; a fresh swipe up at the top of the page raises it too, and so does Back on a tab's first page when no other tab opened the tab | tvOS: Back returns focus to the tab bar, and moving up at the top reaches it [H-tab, H-remote]. Play/Pause already opens the menu here | While page media plays tvOS keeps Play/Pause, so the menu cannot open (docs/bugs/2026-11-08-held-play-pause-missed.md). Two of the three ways do not need that button |
| 5 | Glass surfaces with plain buttons on them and a darker well for the address; one capsule or three groups is compared on the TV; untinted system glass first | "Never glass on glass", glass only on controls [H-mat]. visionOS: don't stack lighter materials [H-mat] | Glass buttons in a `GlassEffectContainer` flashed white on focus moves (docs/bugs/2026-11-08-menu-flash.md) |
| 6 | A sidebar on the leading edge that lists the open tabs: profile (from the second profile on), a Tabs and Private switch, New Tab, the tab rows, then Bookmarks, History, Settings | visionOS and iPadOS Safari sidebars [V1, I3]; the TV, Music and Podcasts apps on tvOS [T1]. Profiles switch from the top-left name on iPadOS [I4] | No sidebar; destinations are ten LIBRARY buttons in the menu and a Browse row on the start page |
| 7 | All Tabs: four 16:9 cards a row, focus on the current tab, the same switch in the header, close from the held menu, Play/Pause returns to the page | visionOS 1's row of large thumbnails with a header [V3]; iPadOS 27's grid with a segmented switch [I3]; tvOS shelves [T2]. visionOS staged its close button after accidental closes [W303] | All Tabs opens on the first card; private cards are tinted purple; the swipe-up close fights Up |
| 8 | The address is the tvOS search screen: your sites first, then the engine | tvOS text entry: the linear keyboard, dictation, the iPhone's keyboard, "minimise text entry", suggestions and recents [T3]. iPadOS 27's suggestion panel: top hit, suggestions, On This Page [I5] | Results barely lift on focus; the private search screen looks like the normal one |
| 9 | Start page: Continue Watching, Favorites, Frequently Visited, Recently Closed as shelves (Privacy Report later). No wordmark, greeting, clock or Browse row. The app opens on the last tab | Safari's start page sections [I6, V4]; tvOS shelves and Continue Watching cards [T2]; 35% dimming under clear glass over bright media [H-mat] | The start page reads as a second home with its own navigation; three different grids for the same site object |
| 10 | The page menu: one glass menu from the address field, Zoom first | Safari's Page Menu sits at the leading end of the address field and starts with Page Zoom [I7, V2]. The tvOS player keeps actions within two steps [T4] | This Site's quick row of seven plus rows; the menu's PAGE and THIS SITE rows repeat parts of it |
| 11 | One panel style; Settings as a list of pages; engine internals under Advanced | tvOS lists; HIG layout numbers [T5] | Three title treatments; rule counts, compile times and SHA-256 values between choices; Back closes Settings from a pushed page |
| 12 | Focus is the system's lift and light platter; selected is an accent wash, a checkmark or a dot | tvOS focus states: unfocused, focused, highlighted, selected, unavailable [H-focus]. visionOS shows "toggled" as a white circle [H-btn], which is tvOS's focus look | A switch that is on is a full accent tile; with the Classic (white) accent it is close to a focused tile |
| 13 | Private is grey chrome and the word "Private", no purple | visionOS: the Private group turns the background grey [V5]. No source for iPadOS 26/27's private tint; for tvOS this is an **inference** | Purple pill, purple capsule, purple-tinted thumbnails; the search screen has no private look at all |
| 14 | Apple's tvOS text styles, nothing under 23 pt, text styles in code | The published sizes; tvOS 27's Larger Text and Apple's example of shelves going from six to four columns [T5, T6] | Fixed sizes from 18 to 140 pt; much 18 to 22 pt text |
| 15 | Light and Dark, following the system: both values in the tokens from stage 1, Light turned on in stage 7 | Apple's apps follow the system's appearance. The first proposal was dark only, to halve the checking; the owner chose both, then chose to check Light once, on the finished screens | Dark only today |
| 16 | Tokens in one module, with a parity test | The Stack design contract | `Theme` holds three things; the backdrop is duplicated; literals in most views |
| 17 | Dialogs are tvOS's own alerts, unstyled; the app's `TVDialog` is only the fallback | The owner's choice (2026-11-12): the exact system look. The phone remote cannot press a system alert by itself (docs/bugs/2026-11-10-phone-alert-buttons-do-nothing.md), so a private trigger, checked at run time, runs the pressed button (landed with merge `04d06f6`), and `TVDialog` stays for when it is missing. This design changed twice on the day: system alerts, then `TVDialog`, then system alerts again | Nothing to restyle |
| 18 | Smart focus is the default way to use a page, and a trial on twelve sites turns each failure into a fix; held Select switches a page to the pointer and back, and Pointer Mode keeps a site's choice | Apple's guidance prefers focus to a pointer [H-focus]; visionOS turns a page's links and buttons into regions to look at [V1] | The pointer is the default and Links mode one of four modes behind a held Select |
| 19 | Default Page Zoom 175%, with a page too wide for it fitted once and remembered | Text sized for three metres (the report's ninth principle: body text near 29 pt). The owner's sites fit at that size | 100% |

## What each of today's 46 menu buttons becomes

| Today (Play/Pause menu) | Proposed place |
| --- | --- |
| Address bar | Toolbar: address |
| Header: profile picture | Sidebar: first row, from the second profile on |
| Header: blocked count, This Site | Page menu: Block Ads row; Website Settings |
| Header: context slot (Play Video, Send Enter) | Toolbar: the page offer inside the address field |
| TABS: four thumbnails, All Tabs | Sidebar: the tab list; toolbar: All Tabs (the grid) |
| TABS: New Tab, Close Tab | Toolbar and sidebar: New Tab; Close Tab in the held menu of a tab row or card |
| GO: Back, Forward, Reload | Toolbar |
| GO: Home | Gone. New Tab opens the start page; favourites are on the search screen |
| GO: Top, Bottom, Clear Overlays | Page menu |
| GO: Scroll Mode | Gone: smart focus scrolls when no link lies that way |
| PAGE: Find, Reader, Zoom Out, level, Zoom In | Page menu |
| PAGE: Mobile (every site) | Settings only; the page menu has this site's Request Desktop Website |
| LIBRARY: Favorite | Share: Add to Favorites, Add Bookmark |
| LIBRARY: Bookmarks, History | Sidebar |
| LIBRARY: Tab History | Back or Forward held; a button in History's header |
| LIBRARY: Private Tab | New Tab held; the Private side of the switch in the sidebar and in All Tabs |
| LIBRARY: QR Code, Send to Phone | Share |
| LIBRARY: Phone Remote, Help | Settings |
| LIBRARY: Settings | Sidebar |
| THIS SITE: Block Ads, Dark, Request As | Page menu |
| THIS SITE: Pop-ups, Autoplay, JavaScript, Site's Player, More | Website Settings |

Result: nine or ten toolbar stops, an eleven-row page menu, a four-item
share menu, and a sidebar whose fixed rows are the switch, New Tab,
Bookmarks, History and Settings.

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
  Closer to tvOS 26's own look than one visionOS capsule. No longer
  rejected: the owner compares both on the TV (2026-11-13). It is a
  styling change, not a structural one.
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
- **A reading pill that follows the scroll**, as Safari's bar does. The
  owner chose it on 2026-11-12 and dropped it on 2026-11-13: a page that
  scrolls inside an inner area reports no scroll, and the owner asked why
  anyone would need to see the pill at all. It now shows on a site change and
  while loading.
- **Collapsing the expanded toolbar after 10 s idle.** It moved focus
  while the owner was deciding, and tvOS tab bars do not time out.
- **A collapsed, icon-only rail of tabs**, as Safari 27.3's vertical tabs
  have. It would take about 100 pt from every page and video.
- **A strip of tabs under the toolbar.** Four or five titles fit, and each
  is a focus stop between the toolbar and the page.
- **The grid as the only tab view.** A neighbouring tab cost about eight
  presses; the sidebar's list makes it four.
- **Play/Pause closes the focused tab in All Tabs.** The owner chose it on
  2026-11-12 and reversed it on 2026-11-13: everywhere else Play/Pause
  moves toward the page, so a press meant to leave the grid would close a
  tab.
- **Dark only.** See decision 15.
- **Up at the top as the main way to the toolbar.** The owner chose it on
  2026-11-14 and reversed it the same day: it rests on knowing the page is
  at its top, and a scroll that reaches the top would raise the toolbar by
  accident. Play/Pause is the main way; Up needs a fresh swipe.
- **Light checked from stage 1.** Every screen would be checked twice
  while it still changes. The tokens carry both values; Light turns on in
  stage 7.
- **A visible Close row in All Tabs.** The holds stay; a one-time hint
  teaches "Hold Select to close a tab".
- **The pointer only through the page menu.** When smart focus fails on a
  page the pointer was three menus away; held Select now switches the page.
- **Deleting a profile everywhere with no way back.** One slip on one TV
  would lose the profile on all of them; the TV that deleted it keeps it
  for 30 days.
- **Back closes the tab whenever other tabs exist**, as today. The owner
  chose Safari's rule: only a tab that another tab opened (answer 2).
- **The Left edge opens the sidebar**, as in the TV app. Not rejected:
  the owner wants it tried in stage 7.

## The owner's answers (2026-11-12)

The six questions this page asked, and what the owner decided that day.
Answers 3 and 6 were changed on 2026-11-13 and answer 2 was extended; the
log at the end has the standing decisions, and `DESIGN.md` carries only
those.

1. **Private: grey or purple?** Grey chrome with the word "Private". No
   purple.
2. **Back on a tab's first page.** As Safari does: close the tab only if
   another tab opened it, and return to that tab. Otherwise Back shows the
   toolbar. No Home button; the start page is what an empty or new tab
   shows.
3. **The reading pill.** No timer. It hides when you scroll down and shows
   again when you scroll up or are at the top of the page. *Superseded on
   2026-11-13: it shows on a site change and while loading, then hides.*
4. **Icon-only toolbar buttons**, the focused one's name under the
   toolbar. Agreed; it replaces the 2026-11-07 rule that every button has
   a text label.
5. **Privacy Report on the start page.** Not now. It is in ROADMAP's Later
   list.
6. **The tab overview's swipe-up close.** Gone. Play/Pause closes the
   focused tab, and the held-Select menu has Close Tab. *Superseded in
   part on 2026-11-13: Play/Pause returns to the page; a tab closes only
   from the held menu.*

## What is uncertain

Settled since the first version of this list:

- **The alert trigger** landed with merge `04d06f6`: dialogs are tvOS's
  own alerts and the phone presses them.
- **The pill** no longer uses scroll logic, so inner scrollers do not
  matter to it.
- **Which tab opened a tab** is not kept across a relaunch.
- **The 10 s toolbar timer** is gone.
- **Back on an empty tab** is decided: it closes the tab when there are
  others and leaves the app when it is the only one.
- **Held Select on a page** switches that page to the pointer and back.
- **Which is the main way to the toolbar:** Play/Pause. Up needs a fresh
  swipe at the top, so a scroll cannot raise the toolbar.

Still open:

- **Sizes.** Apple publishes the safe area, the grid, the column widths,
  the text styles and the 66 and 56 pt control sizes. The toolbar's
  1244 × 90 pt, the 720 pt address field, the sidebar's 640 and 490 pt,
  every corner radius and the focus scale factors are ours
  (**inference**), derived from those numbers and the concentric rule.
- **The Light values.** The Light colours are chosen by arithmetic to
  reach 4.5:1; nobody sees them on a TV before stage 7, and the app stays
  Dark only until then. The Light accents are new values, not the ones
  the app has.
- **Dragging, Recently Deleted and the fit's floor** were settled on
  2026-11-14; see "Open points settled" near the end. The pass mark was
  dropped the same day; see the last section.
- **How light the tint over a page can go.** Chrome over a web page is
  tinted (`chrome-tint`; design check, 2026-11-14), since a page can be any
  colour. How light the tint can go while a white label holds 4.5:1 over a
  white page needs the TV.
- **One capsule or three groups, and the wide or the narrow sidebar.**
  The owner picks on the TV.
- **"Up at the top".** It depends on knowing that the scroller under the
  pointer or the highlight is at its top, and that the swipe began there.
  A sticky header or an unusual scroller may fool it. Play/Pause is the
  main way, so a misfire costs less than before.
- **Smart focus.** Long text without links, custom video players,
  overlays and iframes are settled by the trial on twelve sites. Whether tvOS lets an app play the focus click is
  unchecked. Whether a highlight can slide and take an element's shape
  smoothly inside a web view is unchecked.
- **The marquee on a focused tab row.** UIKit has it for a label; whether
  SwiftUI offers it on tvOS is unchecked.
- **The toolbar beside the open sidebar.** "The toolbar stays" is drawn
  here as the toolbar moving into the remaining width with a narrower
  address field. The owner has not seen that drawing.
- **Translate.** Settled by stage 5's test (2026-11-14): not available
  on tvOS. The 27.2 SDK marks the Translation API unavailable on tvOS
  (DESIGN.md, The page menu), so Translate does not join the menu.
- **The Vision fallback** is research.
- **The system `Menu` for the page menu.** Settled by stage 5's probe
  (2026-11-14): it cannot hold the Zoom row in one row and the phone
  cannot press it, so the page menu is the app's own panel
  (docs/engine.md, The page menu).
- **System menus and the phone remote.** Nobody has checked whether the
  phone can press the items of a `contextMenu` or a `Menu`. Closing a tab
  now depends on a held menu, so this is checked before stage 4.
- **Larger Text.** The research says tvOS 27 has it and gives Apple's
  six-to-four example; how SwiftUI reports the size on tvOS is unchecked
  here.
- **175% on wide fixed layouts.** A page wider than about 1,100 px
  scrolls sideways at 175%. How often the owner's sites do that is the
  owner's observation, not a measurement here.
- **The TV button and Picture in Picture** behave as
  `remote-controls.md` already says, unseen on the simulator.

## The plan

Six stages, in the order the audit suggests, then a check on the TV. Each
stage is a branch that goes through `mise run gate`, and each leaves the
app usable. None has started. The stages, their order and scope are also
in [`ROADMAP.md`](../ROADMAP.md) as entries 6a to 6g of Next, which is the
plan of record; this section adds the files, the risks and the docs and
tests each stage changes.

Stages 1 to 6 build and check Dark only. The tokens carry a Light value
from stage 1; stage 7 turns Light on and checks it once.

### Stage 1: tokens

- **Scope.** The token module with a Light and a Dark value for every
  colour, and its parity test. The app stays Dark only and reads the Dark
  values. Text styles in place of fixed sizes; the radius and colour
  literals replaced; the duplicate backdrop removed. No screen changes its
  structure. Screens will shift a little: 18 to 22 pt text becomes 23 or
  25 pt.
- **Page zoom.** Default Page Zoom goes from 1.0 to 1.75 in
  `BrowserSettings`' registered defaults, one line; 1.75 is already a
  `ZoomSteps` level. A profile that never changed the setting gets the new
  default. With it comes the automatic fit: a page wider than the screen
  at the default zoom is fitted to the width once, after it loads, and the
  result is kept as the site's zoom (`FitToWidth` and `SiteZooms` in
  BrowserCore, tested there; a private tab keeps it in `PrivateSession`).
  A site whose zoom the owner set is left alone.
- **Files.** New `Packages/BrowserCore/Sources/BrowserCore/DesignTokens.swift`
  and its test (parses `DESIGN.md`'s front matter, both directions).
  `AccentTheme` gains the Light values. `Browser/UI/Components.swift`
  (`Theme`, `PanelBackground`, `SectionHeader`, `PrivatePill`, `SiteTile`,
  `FaviconView`), `Browser/Browser/CursorView.swift` (`ChromeGlass`, the
  HUD, the toast, the pointer and ring sizes),
  `Browser/UI/PageEntryViewController.swift` (its copy of the backdrop),
  `Browser/UI/TabHistoryView.swift` and
  `Browser/Profiles/PinPadView.swift` (stray literals), then every view's
  `.system(size:)`.
- **New checks.** A lint script in `scripts/lint/` that fails on colour,
  font-size and corner-radius literals outside the module, added to
  `mise run lint`. The first run of `@google/design.md`, by hand, its
  version and warnings recorded in `DESIGN.md` (a pinned dev dependency
  only after its release is seven days old).
- **Risk.** Low again. Only Dark is on screen, so the Light values cannot
  break a view yet. Text that grows can truncate: check Turkish. The
  automatic fit is the part to watch: it must not fight a zoom the owner
  chose, and it must run once.
- **Docs.** `DESIGN.md` gains the pointer's tokens. `TARGET.md`'s Liquid
  Glass row links to `DESIGN.md`. `engine.md` (Page zoom) for the new
  default.

### Stage 2: one panel style and the Settings Back fix

- **Scope.** `PanelContainer` takes the panel style (Title 2, safe area,
  the 1160 pt list column). Settings becomes a list of pages with
  Advanced last. Back in a pushed page goes back one page, decided in one
  place. The Remote Controls Guide is corrected for today's controls and
  its button says Done when opened from Help. "Forget All Phones" is
  red; the Profiles header matches the others; the new profile's name
  field gets a placeholder; the PIN pad's bottom row joins the grid.
  Deleting a synced profile asks with "This deletes the profile on all
  your Apple TVs", and Settings gains the Recently Deleted list with
  Restore. This stage draws them; the deletion reaching the other TVs and
  the 30 days of kept data are storage work, in the roadmap's iCloud
  paragraph.
- **Files.** `Browser/UI/Components.swift`, `SettingsView.swift`,
  `AdBlockingView.swift`, `SearchEnginesView.swift`,
  `UserscriptsView.swift`, `ExtensionsView.swift`, `MyFiltersView.swift`,
  `ICloudSection.swift`; `Browser/Profiles/ProfileEditView.swift`,
  `PinPadView.swift` and `ProfilePicker.swift`; `SettingsCatalog` in
  BrowserCore (the phone's Settings page reads it, and its test reads the
  Settings files).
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

- **Scope.** The start page as shelves on the grid, Continue Watching
  first, then Favorites, Frequently Visited and Recently Closed; no
  wordmark, greeting, clock, search card or Browse row. The app opens on
  the last tab, and the start page shows only in a new tab. Until stage 6
  the page keeps one search field at the top, in the toolbar's place, and
  Play/Pause still opens the menu. A native error screen replaces the
  blank page. Site tiles get the globe for non-name hosts and the
  black-or-white letter. Top Shelf tiles follow the same cell rules.
- **Not in this stage.** The Privacy Report shelf and its counter
  (owner, 2026-11-12: later).
- **Files.** `Browser/UI/StartPageView.swift`, `ContinueWatchingRow.swift`,
  `Components.swift` (`SiteTile`, `FaviconView`),
  `Browser/Browser/BrowserViewController.swift` (the stopped-load notice,
  the load error), `OnLaunch` in BrowserCore (its default), and
  `TopShelf/ContentProvider.swift`.
- **Risk.** Low. Mind `RemoteSurfaceView.isCovered` and the fade-in
  focus request ([`engine.md`](../engine.md#focus)).
- **Docs.** `engine.md` (the start page), `remote-controls.md` (the start
  page column loses the Continue Watching Play/Pause case).

### Stage 4: tabs, bookmarks, history and the search screen

- **Scope.** All Tabs: the header with the "N Tabs | Private N" switch,
  focus on the current tab, Close Tab first in the held menu, Play/Pause
  returns to the page, no swipe-up close, and the one-time hint "Hold
  Select to close a tab" the first time it opens. The switch is one control,
  written so the sidebar reuses it in stage 6 and tab groups can join it
  later. One tab order, kept in BrowserCore, that the sidebar will share.
  Bookmarks as site tiles on the shared cell; History as a list in the
  column. Tab History restyled with tokens, its map unchanged;
  Play/Pause there returns to the page, and Open in New Tab moves to held
  Select on an entry. The search
  screen: Favorites before anything is typed, then the result order, a
  focus lift on every row, the private look, "Find on This Page".
- **Before it starts.** Check that the phone remote can press a held
  menu's items; closing a tab now depends on one.
- **Files.** `Browser/UI/LibraryViews.swift`, `PageThumbnail.swift`,
  `TabHistoryView.swift`, `AddressSearchView.swift`,
  `FindBarView.swift`; `SearchSuggestions` and `BookmarkRows` in
  BrowserCore for the order (tested there); `TabManager` for the order
  and Move.
- **Risk.** Medium. Private grouping must not write anything
  (`PrivateTabs`); the App Switcher's private cover is unaffected.
- **Docs.** `engine.md` (The menu's TABS paragraph on closing cards),
  `remote-controls.md` (Tabs grid column: Play/Pause, the swipe; Search),
  `privacy.md` (how a private tab is marked).

### Stage 5: This Site becomes the page menu and Website Settings

- **Scope.** The eleven-row page menu, with Pointer Mode for this site,
  and Website Settings as a panel in the stage 2 style. Until stage 6 the
  menu's This Site button opens the page menu. Probe the system `Menu`
  first. Test the Translation framework on the TV; if it works, Translate
  joins the menu here. *Stage 5 found it unavailable on tvOS: no
  Translate.*
- **Files.** `Browser/UI/SiteSettingsView.swift` (split in two);
  `SiteSwitches`, `MenuActions` and `MenuLayout` in BrowserCore
  (`menuBehavior` for the rows that stay open, the focus memory narrowed
  to this menu).
- **Risk.** Medium. A change that needs a reload must still reload when
  the menu closes; in a private tab the choices stay in `PrivateSession`.
  The phone's Page tab uses the same model and should not change.
- **Docs.** `engine.md` (This Site), `remote-controls.md` (Panels).

### Stage 6: the toolbar and the sidebar replace the menu

The large one. Four branches, each merged on its own:

- **6a, the toolbar and the pill.** A SwiftUI toolbar in a hosting
  controller over the page, not presented modally, so page media plays on
  under it. A state machine in BrowserCore (`hidden`, `pill`, `expanded`,
  `expanded with the sidebar`, with the inputs as events and no idle
  timer) and a pure "what does Back do" function, both tested there. Play/Pause
  raises the toolbar and takes the first step of its cycle. Up raises it
  too, only for a swipe that starts while the scroller under the pointer
  or the highlight is already at its top (`PageScroll`); a swipe that
  scrolls to the top raises nothing. A tab records which tab opened it (a link in a new
  tab, `window.open`, New Tab until the tab loads a page), in memory
  only; Back on a first page returns there, else raises the toolbar, and a
  consecutive Back leaves the app. The status capsule becomes the pill:
  shown while loading and for 4 s after a site change, with the progress
  line and the word Private, never over a playing video. `FocusGuard`
  learns the new order. The old menu stays reachable from a temporary
  More button until 6d.
  *As built (branch `feat/design-stage6a`), where a rule bent:* the More
  button is a separate glass circle after the capsule, so the capsule keeps
  its 1244 points and the page menu's place under the field; the sidebar and
  Share are drawn dimmed until 6b builds them; the toolbar's glass is tinted
  over a page, as the page menu that hangs from it is (untinted glass first
  waits for stage 7's measurement on the TV), and untinted over the start
  page, where the dark tint on the dark backdrop left it no visible body;
  the focused control's name sits on a small capsule of the same glass,
  since bare white text did not read over a white page; the address does
  not grow with focus, or it would cover the page menu beside it. Up at the
  top is wired to smart focus's Up (arrow or swipe, nothing above the
  highlight), the pointer's Up arrow and Scroll mode's swipe; the pointer's
  own swipe, which moves the pointer, raises nothing. Back on the start page still returns
  to a page the old menu's Home covered, until 6d.
- **6b, the sidebar.** The tab list: the switch from stage 4, New Tab,
  the tab rows, the pinned Bookmarks, History and Settings; the profile
  row only from the second profile on; focus on the current tab; the
  focused tab's saved picture behind it; the held menu with Move; focus
  to the next row after a close; the one-time hint "Hold Select to close a
  tab" the first time it opens. The toolbar moves beside it. Play/Pause
  takes the second and third steps of its cycle. The Share menu.
- **6c, smart focus.** Smart focus becomes what a new profile gets: the
  sliding highlight, the focus click if tvOS allows it, scrolling when no
  link lies that way, Scroll mode folded in, the pointer and Clicks Only
  through Pointer Mode per site. Held Select switches a page to the
  pointer and back; a new page starts in smart focus unless the site's
  Pointer Mode says otherwise. Then the trial on the TV, with the current
  modes still in the code: the owner's seven most-used sites and the five
  public sites in `docs/test-pages.md`, for long text, custom players,
  overlays and iframes. No site blocks the default; a failure gets a fix
  or a Pointer Mode choice for that site. The owner gets one row per site
  and decides once whether smart focus stays the default, and the current
  modes leave the code after that decision.
- **6d, remove the menu.** `BrowserMenuView.swift` goes, with `MenuRows`,
  `RecentTabs` and the menu's part of `MenuFocusMemory`. The Remote
  Controls Guide is rewritten, stops opening at first launch and stays in
  Settings; the one-time hint "Press Play/Pause for the toolbar" replaces
  it. The temporary button goes.
  *As built (branch `feat/design-stage6d`):* every button of the old menu
  has the home the table above gives it, with two additions the table
  only named: Phone Remote's code is Settings > Phone Remote > Pair a
  Phone (it turns the remote on), and Send to Phone with no phone
  connected opens that screen instead of a toast. Tab History, opened from
  the toolbar's Back held, now sends focus to the page when a page is
  chosen or Play/Pause pressed, as Bookmarks and History do. Scroll mode
  is reached only from Settings > Switch Modes With > Double Click. Where each button went:
  [`engine.md`](../engine.md#the-old-menu-and-where-its-buttons-went).

- **Files.** `Browser/Browser/BrowserViewController.swift`
  (`handlePlayPause`, `handlePlayPauseHold`, the Back chain in
  `pressesBegan`, `presentPanel`, `presentSearch`, `coveringScreen`, the
  HUD), `CursorView.swift`, `RemoteSurfaceView` (Up at the top),
  `BrowserTab` and `TabManager` (the opener), `Browser/UI/BrowserMenuView.swift`,
  `Browser/Remote/PhoneScreen.swift` (the phone's Menu button and its
  list of the toolbar's and the sidebar's controls),
  `BrowserViewController+Keyboard.swift` (unchanged shortcuts, checked).
  BrowserCore: `MenuActions`, `MenuLayout`, `FocusGuard`, `EdgePush`,
  `LinkNavigation`, `LinkTargets`, `ModeCycle`, `PageScroll`, and the two
  new files.
- **Tests.** BrowserCore: the state machine with the cycle, the Back
  function with the opener and the consecutive press, the toolbar's order
  and what is dimmed, the sidebar's rows for one and two profiles and for
  each side of the switch. UI: `testMenuRowsFitTheScreen` becomes "the
  toolbar fits the safe area and has at most ten stops";
  `FocusTransitions` gets every row of DESIGN.md's focus table;
  `scripts/ui/menu-flash.py` runs over the toolbar; `RemotePresses`,
  `LinkModeTests`, the monkey and the full `e2e` and `e2e-secure`.
- **Risk.** High. The input model changes twice (the cycle, then smart
  focus as the default), the phone remote mirrors it, and focus between a
  UIKit surface and a non-modal SwiftUI overlay is where this app has had
  most of its focus bugs. Up at the top, the glass and Play/Pause over
  playing media need the Apple TV.
- **Docs.** `engine.md`: "The menu" becomes "The toolbar", Link mode
  becomes smart focus, and Focus is updated. `remote-controls.md`: the
  Menu column becomes Toolbar and Sidebar, with the new Back, Up and
  Play/Pause cells, Free slots revised. `remote.md` and
  `device-checklist.md` (new rows for the TV). `README.md`'s feature
  list. Turkish for every new string.

### Stage 7: accessibility and the TV

- **Scope.** Light turns on: the app follows the system's appearance,
  and every screen is checked in Light once. Larger Text column drops,
  Reduce Transparency, Increase Contrast and Reduce Motion on every
  screen, in Light and in Dark;
  VoiceOver names for the toolbar and the tab rows. On the TV, with the
  owner: how light the tint over a page can go while a white label holds
  4.5:1 over a white page; one capsule against three groups; the
  wide sidebar against the narrow one; Left at the leading edge opening
  the sidebar; Up at the top on the owner's sites; the pill's 4 s.
- **Research that may follow.** The Vision fallback for pages with
  nothing to focus.
- **Risk.** Medium, up from low: Light arrives here in one piece, with
  values nobody has seen on a screen, and it is the stage that proves the
  others.
- **Docs.** A done entry in `docs/roadmap/done/`; `DESIGN.md` records
  the picks.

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

## Decisions of 2026-11-13

The owner settled these after a second round with the design agent and an
independent review. `DESIGN.md`, the plan above and the concept page
carry them; nothing here is built.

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
  light and dark values. *Changed on 2026-11-14: the tokens get both in
  stage 1, the app turns Light on in stage 7.*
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
  *Answered by stage 5: the SDK marks it unavailable on tvOS, so
  Translate is not available.*
- **iCloud sync deletes everywhere:** deleting a profile on one Apple TV
  deletes it on every Apple TV that syncs, and the confirmation says so
  ("This deletes the profile on all your Apple TVs"). Today the other TVs
  keep it, marked "only on this TV"; that changes. Profiles with a PIN do
  not sync, so this never touches them. Settings > iCloud keeps its switch
  per TV and its separate, confirmed Remove from iCloud.

## Answers of 2026-11-14

The owner accepted all eight suggestions and set the page zoom to 175%.

- **Toolbar access:** Up at the top of the page is the main way to raise
  the toolbar, and Play/Pause is a shortcut. Up also works while a video
  plays, when Play/Pause belongs to the video. *Reversed later the same
  day: Play/Pause is the main way; see the next section.*
- **Start page:** Continue Watching comes first when it holds anything,
  Favorites after it.
- **Smart focus feel:** each move plays the tvOS focus click, and the
  highlight slides from one element to the next and takes its shape. Check
  first that tvOS lets an app play that sound; without it the highlight
  moves in silence.
- **Teaching:** no tutorial screen. The Remote Controls Guide stops opening
  at a profile's first launch and stays in Settings; a short hint shows
  once instead, such as "Swipe up for the toolbar". *The hint now
  teaches Play/Pause; see the next section.*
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
- **Play/Pause in Tab History** returns to the page, as everywhere
  else. The owner left this to us: one meaning per button beats a hidden
  shortcut on one screen. Open in New Tab, Play/Pause's job there since
  2026-11-09, moves to held Select on an entry.

## Answers to the critiques, 2026-11-14

After the first answers of the day the owner asked which decisions
deserved criticism, heard six, and took the suggested answer to each.
`DESIGN.md` and the plan above carry them.

- **Pointer on request.** Held Select on a page switches that page to the
  pointer, and held Select again returns it to smart focus. Back keeps its
  meaning. A new page starts in smart focus again, unless the site's
  Pointer Mode says otherwise. The trial has a pass mark: smart focus
  becomes the default only if the owner's ten most-used sites work without
  the pointer. This settles what held Select does on a page.
- **Light later.** The stage 1 tokens still carry a Light and a Dark
  value. The app stays Dark only through stages 1 to 6, which check Dark
  only. Stage 7 turns Light on and checks it once, on the finished
  screens.
- **Recently Deleted for profiles.** Deleting a profile still deletes it
  on every Apple TV that syncs. The Apple TV where it was deleted keeps
  the profile's data for 30 days under Recently Deleted, in Settings with
  the profiles, and it can be restored from there. A restored profile
  syncs again.
- **Play/Pause is the main way to the toolbar.** The first-time hint
  teaches Play/Pause. Up at the top still raises the toolbar, but only
  with a fresh swipe once the page is already at its top; a swipe that
  scrolls the page to the top does not raise it. This reverses the answer
  of earlier the same day that made Up the main way.
- **Holds stay, taught in context.** There is no visible Close row. The
  first time All Tabs opens, and the first time the sidebar opens, a
  one-time hint says "Hold Select to close a tab", the same 6 s toast as
  the first-page hint.
- **Automatic fit at 175%.** When a page at the default zoom is wider than
  the screen, the app lowers the zoom to fit the width once, after the
  page loads, and remembers that as the site's zoom; in a private tab,
  for the private session only. A site whose zoom the owner set is left
  alone.

## Open points settled, 2026-11-14

The owner took the four suggestions; the last two bullets are ours.

- **Dragging with the pointer.** With the pointer over something that can
  be dragged (a slider, a map), held Select grabs it, as it does today;
  anywhere else held Select returns the page to smart focus.
- **A profile with a PIN goes to Recently Deleted** too, and Restore asks
  for its PIN, so a locked profile cannot come back without it.
- **The automatic fit never goes below 100%.** A page that needs less
  stays at 100% and scrolls sideways.
- **The trial's sites.** The owner's seven most-used sites, all film
  sites. The owner gave the list in chat; it is written nowhere, in this
  repository or anywhere else. A site passes if every link and control
  the owner normally uses there is reachable without the pointer. This
  replaces "ten most-used sites".
- **A restored profile whose name is taken** gets a number ("Kids 2").
- **Recently Deleted counts against the TV's storage;** when space runs
  out, the oldest deleted profile goes first.

## The trial without a pass mark, 2026-11-14

Later the same day the owner dropped the pass mark, and we agreed: held
Select and a site's Pointer Mode already cover a site where smart focus
fails, so a failure costs one hold and one menu choice, not a worse
default. This replaces the pass mark above.

- **Smart focus is the default from stage 6c,** and no site holds it
  back.
- **The trial checks twelve sites:** the owner's seven most-used, still
  written nowhere, and five public sites in `docs/test-pages.md`, rows 40
  to 44: Wikipedia, Reddit, the Internet Archive, IMDb and Hacker News.
  None of the five has an official Apple TV app (checked on the App
  Store on 2026-11-14). A site that fails gets a fix, or a Pointer Mode
  choice for that site.
- **One decision after the trial.** The owner gets one row per site
  (works, needs the pointer, fixed) and decides once whether smart focus
  stays the default. The current modes leave the code only after that
  decision. Decided 2026-11-15: smart focus stays the default; Pointer and
  Click Only stay as choices (held Select, Pointer Mode).
- **No setting for it.** Putting the pointer back as the default is a
  one-line change in the code.
- **The automatic fit is per page now** (owner, 2026-11-14). A page too
  wide for 175% is fitted each time it loads, and the site does not keep
  the fit, in a normal or a private tab. Kept as the site's zoom, one
  wide article (an encyclopedia's comparison table) put every page of
  that site at 100%, and the kept fit leaked into later UI tests on the
  test server's host. A zoom the owner sets is still kept, 175%
  included, and Default forgets it.

## Settings layout, 2026-11-14

- **Settings follows tvOS's own layout.** Settings and the other list
  panels (Website Settings, Profiles, the pages they push) put the title
  in the centre, the list on the trailing half and a picture on the
  leading half, with the focused row's explanation under the picture.
  Grid panels such as Tabs and Bookmarks keep the title on the leading
  corner. The owner chose this on 2026-11-14, after stage 2 showed the two
  side by side. The reasons: this is the layout Apple TV owners already
  know from Settings; the leading column left a third of every page
  empty; and the explanation had no place but inside the focused row,
  which changed the row's height each time focus moved. The cost is rows a
  third narrower (780 pt, from 1160), so long labels put their value on a
  second line. Stage 2 merged with the leading column; stage 5 builds
  this.
