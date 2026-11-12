---
version: alpha
name: Web Browser for Apple TV
description: The page first. One floating glass toolbar, a sidebar and shelves, in tvOS's own design language.
colors:
  primary: "#FFFFFF"
  secondary: "rgba(235, 235, 245, 0.60)"
  tertiary: "#0A85FF"
  neutral: "#0B0B0D"
  label-disabled: "rgba(235, 235, 245, 0.30)"
  label-on-light: "#000000"
  surface-raised: "#1C1C1E"
  surface-raised-2: "#2C2C2E"
  surface-private: "#242426"
  chrome-tint: "rgba(0, 0, 0, 0.60)"
  chrome-tint-private: "rgba(44, 44, 46, 0.72)"
  chrome-opaque: "#1C1C1E"
  field-well: "rgba(0, 0, 0, 0.28)"
  hairline: "rgba(255, 255, 255, 0.16)"
  hairline-contrast: "rgba(255, 255, 255, 0.60)"
  scrim-media: "rgba(0, 0, 0, 0.35)"
  scrim-modal: "rgba(0, 0, 0, 0.45)"
  destructive: "#FF453A"
  warning: "#FF9F0A"
  favorite: "#FFD60A"
  positive: "#30D158"
  accent-ocean: "#0A85FF"
  accent-nebula: "#7A6BDE"
  accent-emerald: "#30D159"
  accent-sunset: "#FF9E0A"
  accent-rose: "#FF2E91"
  accent-lavender: "#BF59F2"
  accent-classic: "#FFFFFF"
  accent-crimson: "#FF453A"
  accent-sky: "#64D2FF"
  accent-gold: "#FFD60A"
  monogram-1: "#F2544F"
  monogram-2: "#FF9E33"
  monogram-3: "#33C773"
  monogram-4: "#29A6F2"
  monogram-5: "#8C6BFA"
  monogram-6: "#ED5CAD"
  monogram-7: "#1ABDBD"
  monogram-8: "#FAC733"
  monogram-neutral: "#48484A"
typography:
  title-1:
    fontFamily: SF Pro
    fontSize: 76px
    fontWeight: 500
    lineHeight: 96px
  title-2:
    fontFamily: SF Pro
    fontSize: 57px
    fontWeight: 500
    lineHeight: 66px
  title-3:
    fontFamily: SF Pro
    fontSize: 48px
    fontWeight: 500
    lineHeight: 56px
  headline:
    fontFamily: SF Pro
    fontSize: 38px
    fontWeight: 500
    lineHeight: 46px
  subtitle-1:
    fontFamily: SF Pro
    fontSize: 38px
    fontWeight: 400
    lineHeight: 46px
  callout:
    fontFamily: SF Pro
    fontSize: 31px
    fontWeight: 500
    lineHeight: 38px
  body:
    fontFamily: SF Pro
    fontSize: 29px
    fontWeight: 500
    lineHeight: 36px
  caption-1:
    fontFamily: SF Pro
    fontSize: 25px
    fontWeight: 500
    lineHeight: 32px
  caption-2:
    fontFamily: SF Pro
    fontSize: 23px
    fontWeight: 500
    lineHeight: 30px
rounded:
  none: 0px
  sm: 8px
  md: 16px
  lg: 28px
  xl: 40px
  dialog: 56px
  full: 9999px
spacing:
  xs: 4px
  sm: 8px
  md: 12px
  lg: 24px
  gutter: 40px
  safe-top: 60px
  safe-side: 80px
  shelf-gap: 100px
  canvas-width: 1920px
  canvas-height: 1080px
  control: 66px
  control-min: 56px
  control-inset: 54px
  toolbar-height: 90px
  toolbar-width: 1244px
  address-width: 720px
  group-gap: 28px
  reading-pill-height: 48px
  sidebar-width: 410px
  sidebar-panel-width: 490px
  list-column: 1160px
  menu-width: 560px
  dialog-width: 600px
  dialog-padding: 44px
  dialog-button-gap: 24px
  dialog-stack-gap: 16px
  dialog-list-height: 640px
  row-height: 66px
  col-2: 860px
  col-3: 560px
  col-4: 410px
  col-5: 320px
  col-6: 260px
  col-7: 217px
  col-8: 184px
  col-9: 160px
focus:
  scale-wide: 1.09
  scale-square: 1.14
  selected-wash: 0.18
  disabled-opacity: 0.35
motion:
  reading-pill-visible: 4s
  toolbar-idle: 10s
  toast-visible: 2.5s
  page-menu-memory: 300s
components:
  page-backdrop:
    backgroundColor: "{colors.neutral}"
    textColor: "{colors.primary}"
  page-backdrop-private:
    backgroundColor: "{colors.surface-private}"
    textColor: "{colors.primary}"
  toolbar:
    backgroundColor: "{colors.chrome-tint}"
    textColor: "{colors.primary}"
    rounded: "{rounded.full}"
    height: "{spacing.toolbar-height}"
    width: "{spacing.toolbar-width}"
    padding: "{spacing.md}"
  toolbar-private:
    backgroundColor: "{colors.chrome-tint-private}"
    textColor: "{colors.primary}"
  toolbar-button:
    textColor: "{colors.primary}"
    rounded: "{rounded.full}"
    size: "{spacing.control}"
  toolbar-button-selected:
    textColor: "{colors.tertiary}"
  address-field:
    backgroundColor: "{colors.field-well}"
    textColor: "{colors.primary}"
    typography: "{typography.body}"
    rounded: "{rounded.full}"
    height: "{spacing.control}"
    width: "{spacing.address-width}"
  reading-pill:
    backgroundColor: "{colors.chrome-tint}"
    textColor: "{colors.primary}"
    typography: "{typography.caption-1}"
    rounded: "{rounded.full}"
    height: "{spacing.reading-pill-height}"
  sidebar:
    backgroundColor: "{colors.chrome-tint}"
    textColor: "{colors.primary}"
    rounded: "{rounded.xl}"
    width: "{spacing.sidebar-panel-width}"
  sidebar-row:
    textColor: "{colors.primary}"
    typography: "{typography.body}"
    rounded: "{rounded.lg}"
    height: "{spacing.row-height}"
  glass-menu:
    backgroundColor: "{colors.chrome-tint}"
    textColor: "{colors.primary}"
    rounded: "{rounded.xl}"
    width: "{spacing.menu-width}"
    padding: "{spacing.md}"
  menu-row:
    textColor: "{colors.primary}"
    typography: "{typography.body}"
    rounded: "{rounded.lg}"
    height: "{spacing.row-height}"
  panel:
    backgroundColor: "{colors.neutral}"
    textColor: "{colors.primary}"
  panel-title:
    textColor: "{colors.primary}"
    typography: "{typography.title-2}"
  shelf-title:
    textColor: "{colors.primary}"
    typography: "{typography.callout}"
  list-row:
    backgroundColor: "{colors.surface-raised}"
    textColor: "{colors.primary}"
    typography: "{typography.body}"
    height: "{spacing.row-height}"
  list-row-value:
    textColor: "{colors.secondary}"
    typography: "{typography.body}"
  list-footnote:
    textColor: "{colors.secondary}"
    typography: "{typography.caption-1}"
  tab-card:
    backgroundColor: "{colors.surface-raised}"
    textColor: "{colors.primary}"
    typography: "{typography.caption-1}"
    rounded: "{rounded.md}"
    width: "{spacing.col-4}"
  watch-card:
    backgroundColor: "{colors.surface-raised}"
    textColor: "{colors.primary}"
    typography: "{typography.caption-1}"
    rounded: "{rounded.md}"
    width: "{spacing.col-4}"
  site-tile:
    textColor: "{colors.primary}"
    typography: "{typography.caption-1}"
    width: "{spacing.col-6}"
  site-tile-caption:
    textColor: "{colors.secondary}"
    typography: "{typography.caption-2}"
  toast:
    backgroundColor: "{colors.chrome-tint}"
    textColor: "{colors.primary}"
    typography: "{typography.callout}"
    rounded: "{rounded.full}"
  destructive-action:
    textColor: "{colors.destructive}"
  dialog:
    backgroundColor: "{colors.chrome-opaque}"
    textColor: "{colors.primary}"
    rounded: "{rounded.dialog}"
    width: "{spacing.dialog-width}"
    padding: "{spacing.dialog-padding}"
  dialog-title:
    textColor: "{colors.primary}"
    typography: "{typography.headline}"
  dialog-message:
    textColor: "{colors.secondary}"
    typography: "{typography.body}"
  dialog-button:
    textColor: "{colors.primary}"
    typography: "{typography.body}"
    height: "{spacing.row-height}"
  dialog-button-destructive:
    textColor: "{colors.destructive}"
    typography: "{typography.body}"
---

# Web Browser for Apple TV: design

Status: proposed on 2026-11-12, not built. The owner reviews it first. The
reasoning, the sources and the build plan are in
[`docs/design/2026-11-12-safari-for-tvos.md`](docs/design/2026-11-12-safari-for-tvos.md).
Until stage 1 of that plan lands, the code still draws the screens the
audit describes.

## Overview

The app should feel like the browser Apple would ship on Apple TV. Three
references set the look, in this order:

1. Safari on visionOS. People use it from a distance, and "look, then
   pinch" is close to "focus, then click".
2. Safari on iPadOS 26 and 27, for the sidebar, the tab overview, the page
   menu and the start page.
3. tvOS 26 and 27 itself, for focus, shelves, safe areas, type sizes and
   Liquid Glass.

The app follows Apple's design language. It does not pretend to be Safari:
its name stays "Web Browser", it never shows the word Safari or Safari's
compass, and it never uses Apple's screenshots or artwork.

Five principles, each with its reason:

- **The page is the hero.** A full-screen web page is the product; chrome
  covers it only while you use the chrome. The old Play/Pause menu covered
  the whole page with 46 buttons.
- **One toolbar, in one place.** Every browser control starts from one
  floating glass toolbar at the top. People find a control by its place,
  so places never change.
- **Focus is the pointer of the chrome.** Everything outside the web page
  is reached with focus, as in any tvOS app. The pointer and Links mode
  belong to the page only.
- **Glass on chrome, solid on content.** Apple's rule, and this repo's
  ([`docs/TARGET.md`](docs/TARGET.md)): glass tells you "this is a control
  above the content".
- **Two steps.** A common action is at most two steps from the toolbar
  (Apple's rule for the tvOS player, applied here).

## Colors

The interface is dark only. A TV sits in a dim room, the TV app is dark,
and one appearance halves the screens to check. The web page keeps its own
colours.

| Token | Value | Use |
| --- | --- | --- |
| `primary` | `#FFFFFF` | Text and glyphs on dark surfaces and on chrome |
| `secondary` | white-lilac at 60% | Second lines, values, captions |
| `label-disabled` | white-lilac at 30% | Glyphs of unavailable controls, separators. Never text you must read |
| `label-on-light` | `#000000` | Text on a focused (light) platter and on a light accent |
| `neutral` | `#0B0B0D` | The backdrop of every native screen |
| `surface-raised`, `surface-raised-2` | `#1C1C1E`, `#2C2C2E` | Cards and rows at rest; a row inside a card |
| `surface-private` | `#242426` | The backdrop of native screens in a private tab |
| `chrome-tint`, `chrome-tint-private` | black 60%, grey 72% | The tint given to the system's glass over a page |
| `chrome-opaque` | `#1C1C1E` | Chrome under Reduce Transparency |
| `field-well` | black 28% | The address field's inset inside the toolbar |
| `scrim-media`, `scrim-modal` | black 35%, 45% | Dimming behind glass over a bright page; behind the sidebar, menus and dialogs |
| `destructive`, `warning`, `favorite`, `positive` | system red, orange, yellow, green (dark) | Their meaning only, always with a word or a glyph |
| `accent-*` | ten colours | The one the profile chose; `tertiary` is the default, Ocean |
| `monogram-*` | eight colours and a grey | A site tile without an icon |

Rules:

- **The accent marks "on" and "current", nothing else.** A switch that is
  on, the current tab, the chosen item of a list, a profile's ring. It is
  never the focus colour, never a background for a whole screen, and never
  body text. Reason: focus already uses brightness and lift; if the accent
  meant focus too, "selected" and "focused" would look alike.
- **A label on the accent is black on a light accent** (Classic, Sky,
  Gold, Sunset, Emerald) and white on the others. The rule exists in
  `AccentTheme.labelIsDark`; it stays.
- **Selected uses a wash, not a fill**: the accent at 18% behind an
  accent-coloured glyph, or a checkmark. With the Classic (white) accent a
  full white fill would be the focus look.
- **Private is grey, with the word "Private".** Purple is retired. Reasons:
  Apple's private look is a darker or greyer chrome, not a hue (visionOS:
  the background turns grey; an inference for tvOS). Purple also sat next
  to the Nebula and Lavender accents. Colour alone must not carry a state,
  so the address field always says "Private".
- **Text contrast: at least 4.5:1 for Body and smaller, 3:1 for Headline
  and larger and for glyphs.** Computed: `secondary` on `neutral` is
  6.3:1, on `surface-raised` 5.9:1, on `surface-private` 5.6:1. White on
  `chrome-tint` over a white page is 5.7:1 and on `chrome-tint-private`
  5.6:1; the old menu's black 50% tint gave 4.0:1, which is why it looked
  muddy. Every accent on `neutral` is at least 4.6:1. The glass adds its
  own light, so stage 6 measures both tints on the TV before they are
  final.
- **A monogram's letter follows the same black-or-white rule** as an
  accent label. Today a white letter sits on the yellow `monogram-8`.
- **A host that is not a name** (an IP address, `localhost`) gets a globe
  on `monogram-neutral`, not a coloured digit.
- **No literals outside the token module.** Site colours read from a page
  (`SiteColor`) are data, not tokens; they tint only the reading pill and
  the Top Shelf tile.

## Typography

The app uses Apple's tvOS text styles through SwiftUI (`.font(.body)`,
`.font(.title2)`) and `UIFont.preferredFont(forTextStyle:)`, never
`.system(size:)`. Reason: tvOS 27 has a system Larger Text setting, and
only text styles follow it. The audit counted fixed sizes from 18 to 140
points and 18 uses of a text style.

| Style | Size / line | Weight | Use |
| --- | --- | --- | --- |
| Title 1 | 76 / 96 | Medium | A PIN pad's digits; nothing else today |
| Title 2 | 57 / 66 | Medium | The title of a full-screen panel |
| Title 3 | 48 / 56 | Medium | An error page's title, the profile picker's question |
| Headline | 38 / 46 | Medium | A dialog-like sheet's title, a card's main line |
| Subtitle 1 | 38 / 46 | Regular | A long explanation on an empty screen |
| Callout | 31 / 38 | Medium | Shelf titles, section titles, toasts |
| Body | 29 / 36 | Medium | Rows, the address field, menu items |
| Caption 1 | 25 / 32 | Medium | Titles under cards and tiles, footnotes, the reading pill |
| Caption 2 | 23 / 30 | Medium | The smallest text: a host under a title, badges |

- **Nothing is smaller than Caption 2 (23 pt).** Apple's minimum for a
  screen three metres away. Today's 18 to 22 point lines go up or go away.
- **No Ultralight, Thin or Light**, and no rounded or heavy display faces.
  The start page's 76-point heavy rounded wordmark goes.
- **Section titles are sentence case in Callout, primary colour.** The
  uppercase, letter-spaced 24-point header is not a tvOS pattern; the TV
  app's shelf titles are plain.
- **One line, truncated in the middle for hosts and at the end for
  titles.** A host's registrable part is what people check.

## Layout

The canvas is 1920 × 1080 points.

- **Safe area: 60 pt top and bottom, 80 pt left and right.** Nothing you
  must read or focus sits outside it. Backdrops and the web page bleed to
  the edge. Today the menu's address bar runs from x 42 to 1878.
- **Grid: 40 pt between columns, 100 pt between shelves.** The 100 points
  leave room for a focused card to grow and for the shelf title.
- **Column widths** (Apple's, for 1760 pt of content): 2 columns 860,
  3 → 560, 4 → 410, 5 → 320, 6 → 260, 7 → 217, 8 → 184, 9 → 160.

| Content | Columns | Cell |
| --- | --- | --- |
| Site tiles: Favorites, Frequently Visited, Bookmarks | 6 | 260 wide, icon 132, title under |
| Page cards: tab overview, Continue Watching | 4 | 410 × 231 (16:9), title under |
| Text cells: Recently Closed | 3 | 560 × 96 |
| Lists: Settings, Website Settings, History, search results | 1 | A 1160 pt column, leading edge on the safe area |
| Sidebar | 1 | 410 pt of content in a 490 pt panel |

- **One object, one cell.** A site is the same tile on the start page, in
  Bookmarks and on the address screen; a page is the same card in the tab
  overview and in Continue Watching. Today a site has four sizes.
- **Art is drawn at the focused size** and scaled down at rest, so a
  focused card is never soft.
- **A cut-off item at the trailing edge says "this shelf scrolls".** A
  shelf never ends flush with the safe area when more items exist.

## Elevation & Depth

Three layers, back to front:

1. **Content**: the web page, or a native screen's solid backdrop with its
   cards and rows. Solid colours only.
2. **Chrome**: the toolbar, the reading pill, the sidebar, menus, toasts,
   the Find bar. The system's glass, tinted with `chrome-tint`.
3. **Dialogs and the system**: the app's dialogs, then what tvOS draws
   itself (the keyboard, AVKit's player).

Rules:

- **Glass comes from the system.** First choice: a system component that
  brings its own glass (`Menu`, `contextMenu`, the search screen, AVKit).
  Second choice, where tvOS has no component or the phone remote cannot
  press the system's one (the toolbar, the reading pill, the sidebar
  panel, toasts, dialogs): the system's material through `glassEffect`,
  `UIGlassEffect` or a SwiftUI `Material`.
  Never a hand-painted blur, gradient or highlight that imitates glass.
  This second choice is this project's stated exception to the Stack
  contract's "system components only", because tvOS has no window toolbar
  or ornament API (an inference from the SDK; `ornament` is visionOS
  only).
- **Never glass on glass.** The toolbar is one glass surface; its buttons
  have no glass of their own, and the address field is a darker well, not
  a second sheet. Besides Apple's rule, this repo has a measured reason:
  glass buttons inside a `GlassEffectContainer` flashed white on focus
  moves (docs/bugs/2026-11-08-menu-flash.md), and `lint:glass` forbids
  the pattern.
- **Never glass in the content layer.** Cards, rows, tiles and backdrops
  are solid.
- **Dim what is behind.** A menu, the sidebar or a dialog puts
  `scrim-modal` on what is under it. Glass over a start-page background image
  gets `scrim-media` (35%) on the image, Apple's figure for the clear
  glass over bright media.
- **Depth is focus.** The only things that rise are the focused item
  (the system's lift) and a layer above another. Nothing floats for
  decoration, and there is no parallax between the toolbar and the page.

## Shapes

Corners are concentric: an inner corner is the outer corner minus the
padding between them, and a capsule is half its height. Apple publishes no
tvOS corner numbers, so the scale below is ours, derived from that rule.

| Token | Value | Use |
| --- | --- | --- |
| `full` | capsule | The toolbar (90 high → 45), every control in it (66 → 33, 45 − 12 padding), the address field, the buttons inside it (54 → 27, 33 − 6), the reading pill, toasts |
| `dialog` | 56 | A dialog's card, the shape `TVDialog` has today |
| `xl` | 40 | The sidebar panel and glass menus |
| `lg` | 28 | Rows inside them (40 − 12 padding) |
| `md` | 16 | Page cards and text cells |
| `sm` | 8 | A badge or progress bar inside a card (16 − 8) |
| icon | size × 0.24 | A site icon, continuous corners (the value the app already uses) |

The radii in use today (40, 24, 28, 22, 18, 14, 56, 8, 4, 3, and 30, 26,
18, 17, 12 in UIKit) collapse to these. System rows and the keyboard keep
the system's shapes.

## Components

### The toolbar

A floating glass capsule above the page, 1244 × 90 pt, centred, its top on
the safe area (y 60). One focus row. Leading to trailing:

| # | Control | Select | Hold Select |
| --- | --- | --- | --- |
| 1 | Sidebar | Opens the sidebar | |
| 2 | Back | Back in this tab | Tab History |
| 3 | Forward | Forward in this tab | Tab History |
| 4 | Page menu (inside the field, leading) | Opens the page menu | |
| 5 | Address (the field's middle: lock or warning, host, "Private") | Opens the search screen | |
| 6 | Page offer (inside the field): Play Video, or Send Enter | Does it | |
| 7 | Reload, or Stop while loading (inside the field, trailing) | Reloads or stops | |
| 8 | Share | Menu: Add Bookmark, Add to Favorites, Send to Phone, QR Code | |
| 9 | New Tab | A new tab on the start page | Menu: New Private Tab, Reopen Closed Tab |
| 10 | Tabs | The tab overview | Menu: Close This Tab, Close Other Tabs, New Private Tab |

- **Icon only, 66 pt circles, 12 pt apart; groups 28 pt apart.** Three
  groups: navigation, the address field (720 pt), actions. This is the
  visionOS toolbar's order with its headset-only button removed.
- **The focused control's name shows under the toolbar** in Caption 1.
  visionOS reveals a label when you look at a button; on a TV something
  always has focus, so one name is always on screen. VoiceOver reads
  every name.
- **Places never change.** A control that does not apply is dimmed and
  skipped by focus, never removed (owner's rule, 2026-11-07). Slot 6 is
  empty when the page offers nothing and keeps its width.
- **Nine or ten stops.** Focus starts in the middle, on the address, so
  the farthest control is four moves away.
- **Loading** draws a thin `primary` line along the bottom of the address
  field, and Reload becomes Stop.

### When the toolbar shows

| State | Looks like | When |
| --- | --- | --- |
| Expanded | The whole toolbar, with focus in it | On the start page. On a page: after Play/Pause, after Back on a tab's first page, after Up past the top of the page |
| Reading pill | A 48 pt glass capsule, top centre: lock or warning, host, "Private" | For 4 s after a page starts loading (and while it loads), after the site changes, when you scroll up, and when the pointer enters the top 140 pt |
| Hidden | Nothing | After the pill's 4 s. Always in the native player, in page full screen and under Picture in Picture's own controls |

- **Expanded lasts while it has focus.** Down, Back or Play/Pause send
  focus back to the page and the toolbar becomes the pill. After 10 s
  without input it does the same by itself, as the player's controls do.
  On the start page the toolbar stays.
- **The pill is not focusable.** It tells you where you are, as iOS 26's
  collapsed address bar does. The pointer passes under it.
- **The pill takes the site's colour** (60%, only where white text reads
  on it), as today's capsule does. The mode name leaves the pill; a mode
  change already shows a toast.

### The page menu

One glass menu under the address field's leading end, 560 pt wide. It
replaces This Site's quick row and the menu's PAGE and THIS SITE rows.

1. Zoom: smaller, the level (Select resets), larger, in one row
2. Reader
3. Dark
4. Hide Distracting Items (the element picker; "Show Hidden Items" when
   the site has some)
5. Clear Overlays
6. Find on Page
7. Top and Bottom, in one row
8. Block Ads on This Site, with the page's blocked count
9. Request Desktop Website
10. Website Settings (opens the full panel: pointer mode, pop-ups,
    autoplay, JavaScript, the player, site data)

- **Zoom is first** because text size is the most common fix on a TV, and
  because Safari's page menu starts with it.
- **Adjustments keep the menu open** (rows 1 to 3, 8, 9), with focus on
  the row; the rest close it. This is today's `MenuBehavior`.
- **The menu opens on Zoom, or on the row you last adjusted** on this page
  in the last five minutes (today's `MenuFocusMemory`, narrowed to this
  menu).
- **No Translate and no Summarize.** tvOS has no translation API
  ([`docs/ROADMAP.md`](docs/ROADMAP.md)); nothing here summarizes.
- **Use the system `Menu` only if it can hold the Zoom row and the phone
  remote can press its items; otherwise one panel on the system's
  glass.** Stage 5 probes both. The same test applies to every held-Select
  menu (`contextMenu`): the system alert failed it.

### The sidebar

A glass panel on the leading edge, 490 pt wide with 410 pt of content,
opened with the toolbar's first button. The page under it is dimmed with
`scrim-modal` and does not reflow.

1. The profile: its picture and name. Select opens the profile menu
   (other profiles, Guest, Manage Profiles).
2. Tabs, with the count
3. Private, with the count when there are private tabs
4. Bookmarks
5. History
6. Settings, at the bottom

- **Rows are 66 pt, Body, a symbol then the name.** The place you are in
  shows the accent wash (selected); the focused row shows the system's
  highlight.
- **Reading List and tab groups have no row** until the app has them. A
  row that opens nothing is worse than no row.
- **Private uses the hand symbol**, Apple's sign for privacy features,
  instead of the crossed eye.
- **The sidebar is the top layer.** It covers the toolbar's leading end,
  and the toolbar dims with the page until the sidebar closes.
- **Back closes the sidebar.** A screen opened from it closes back to it.

### The tab overview

A full-screen native screen: a header, then a grid of 16:9 page cards,
four to a row.

- **Header:** "Tabs" in Title 2; a segmented control, "N Tabs" and
  "Private"; then New Tab and a More menu (Reopen Closed Tab, Close All
  Tabs).
- **Focus opens on the current tab's card.** Today it opens on the first.
- **The current tab** has an accent dot before its title. It does not
  grow and has no outline.
- **Close:** Play/Pause on the focused card, or hold Select for the menu
  (Close Tab, Close Other Tabs, Add Bookmark). No close button appears on
  focus: visionOS added a two-stage reveal because people closed tabs by
  accident, and a TV has no hover to stage it with.
- **A swipe up no longer closes a card.** Up must reach the header.
- **Private tabs live in their own segment**, on `surface-private`. A
  card needs no Private badge and its picture is not tinted.

### The search screen

The system's search screen (`UISearchController`), opened from the
address. Top to bottom:

1. The system field and keyboard: the linear keyboard with the Siri
   Remote, dictation with the Siri button, the iPhone's keyboard through
   the system notification.
2. Before you type: Favorites as site tiles, then Recent Searches.
3. While you type, in this order: a Quick Website Search row when the
   first word is a keyword; the top hit (a site: icon, title, host);
   Bookmarks and History; the search engine's suggestions; "Find on This
   Page" with the match count, when a page is open.

- **Your own sites come before the engine's guesses.** They are the
  likeliest target and need no network.
- **Every row lifts on focus** like any other list row.
- **In a private tab** the screen is on `surface-private`, says
  "Private", and shows no Recent Searches.

### The start page

What a new tab shows: the toolbar, expanded, over shelves.

1. Favorites (site tiles, up to two rows)
2. Continue Watching (page cards with a progress bar; never in a private
   tab)
3. Frequently Visited (site tiles, one row)
4. Recently Closed (text cells)
5. Privacy Report (one card: trackers blocked in the last seven days)

- **The wordmark, the greeting, the clock, the search card and the Browse
  row go.** The toolbar now holds search and every destination, and Apple
  TV shows the time itself.
- **The start page is what an empty tab shows**, as in Safari. It is no
  longer a second home laid over a tab that has a page, and the toolbar
  has no Home button: favourites are one Select away on the search
  screen, and New Tab opens the start page.
- **Focus starts on the first favourite**; with none, on the address.
- **Edit in place:** hold Select on a tile for Remove and Move.
- **Background:** none by default. A chosen image gets `scrim-media`
  (35%) and the shelves stay solid cards.
- **A private tab's start page** is on `surface-private` with a Title 3
  "Private Browsing" and two lines saying what is not kept; it has
  Favorites only.
- **Shelves that are empty are not drawn**, and Privacy Report is drawn
  only once its counter exists (see the plan).

### Panels and Settings

One style for every full-screen native screen (Settings, Website
Settings, Bookmarks, History, Tab History, the profile editor, the
install sheets):

- Solid `neutral` backdrop; the title in Title 2 on the safe area's top
  leading corner; header buttons on the same line, trailing.
- Lists sit in a 1160 pt column; grids use the full 1760 pt.
- Rows are the system's (`Form`, `List`), 66 pt or taller, Body, the value
  in `secondary`, footnotes in Caption 1.
- A destructive row or button has a `destructive` glyph and label
  ("Forget All Phones" too) and asks first.

Settings becomes a short list of pages (General, Search, Appearance,
Reading, Tabs, Siri Remote, Profiles, Phone Remote, Privacy, iCloud,
About) and one more, **Advanced**. Advanced holds what describes the
engine and not a choice: list and rule counts, compile times, digests,
the diagnostics log, userscript and extension internals, My Filters.
Reason: Apple's settings show choices; today's shows SHA-256 values and
orange engine warnings between them.

**Back in a pushed page goes back one page.** It never closes Settings.
See docs/bugs/2026-11-12-settings-pushed-page-back.md.

### Focus, selected and the other states

| State | Look | Who draws it |
| --- | --- | --- |
| Focused | Cards and tiles lift, grow (about 1.09 for 16:9, 1.14 for a square; Apple's numbers are inferred), gain a shadow and a moving highlight. Toolbar controls and rows get a light platter with dark content. Text fields get the focus ring | The system |
| Selected or on | Accent glyph on an 18% accent wash, or a checkmark, or the accent dot. No growth, no light platter | The app |
| Selected and focused | The focus look; the checkmark or dot stays, drawn dark | Both |
| Pressed | The system's brief shrink | The system |
| Unavailable | 35% opacity, skipped by focus, place kept | The app |

- **Focus and selected must never look alike.** visionOS shows "toggled"
  as a white circle with a dark glyph. On tvOS that is the focus look, so
  the app uses the accent wash instead.
- **Use the system's focus effects** (`.buttonStyle(.card)`, system rows,
  `.focusable` with `hoverEffect`), not a hand-made scale and shadow.
  They follow Reduce Motion and Increase Contrast by themselves.
- **Something visible always has focus.** `FocusGuard` stays.

Where focus starts, and where it returns:

| Event | Focus goes to |
| --- | --- |
| Launch, a new tab | The first favourite; with none, the address |
| A page finishes opening | The page (the pointer or the link ring) |
| The toolbar expands on a page | The address |
| Up from the start page's first shelf | The control straight above |
| The sidebar opens | The row of the place you are in |
| The tab overview opens | The current tab's card |
| The page menu opens | Zoom, or the row last adjusted (five minutes, same page) |
| The search screen opens | The keyboard |
| A panel opens | Its first row; a list of choices opens on the chosen one |
| Any layer closes | The control that opened it; if that is gone, its neighbour; else the address |
| A dialog opens | Its text field; else the preferred button; else the first ordinary one; else Cancel. With a destructive button: Cancel |

### The remote

The page's inputs (the pointer, Links mode, Scroll and Drag mode, the
held-Select mode cycle, clicks) do not change. What changes is what
opens the chrome.

| Input | On a page | In the toolbar | Start page | Tab overview | Sidebar, menus, panels |
| --- | --- | --- | --- | --- | --- |
| Select | Click (as today) | Activates | Activates | Opens the tab | Activates |
| Hold Select | Mode cycle, or grab (as today) | The control's menu (table above) | The tile's menu | The card's menu | A row's menu where it has one |
| Back | Back a page; on a tab's first page closes the tab if there are others, else expands the toolbar | Focus back to the page; on the start page, closes the empty tab if there are others, else tvOS leaves the app | Focus to the toolbar | Closes it | One level back |
| Play/Pause | Expands the toolbar, focus on the address | Collapses it | Focus to the address | Closes the focused tab | Free (Tab History: open in a new tab) |
| Hold Play/Pause | The video under the pointer in the native player (as today) | | | | |
| Up, past the page's top | Expands the toolbar | | To the toolbar | To the header | |
| Down | (the pointer) | Focus back to the page | Into the shelves | | |
| Siri button | System | System | System | System | Dictates into the search field |
| TV button | System (Picture in Picture's options while a small window plays) | System | System | System | System |

- **Play/Pause is "show the browser's controls"**, as it is "show the
  menu" today, so nobody relearns the button.
- **Back peels one layer**, and on a page it still means "back a page".
  tvOS's own rule (Back returns focus to the tab bar) applies where the
  screen is native: the start page.
- **"Up past the top"** means: the page is scrolled to its top, the
  pointer (or the ring, or Scroll mode) is already at the top edge, and
  you push up again by at least one Links-mode step (260 touch points).
  tvOS apps reveal the tab bar the same way.
- **While page media plays, tvOS gives Play/Pause to the media**
  (docs/bugs/2026-11-08-held-play-pause-missed.md). Back on a first page
  and Up past the top still reach the toolbar, which the old menu could
  not offer.
- The phone remote's Menu button does what Play/Pause does.

### Private browsing

- Chrome uses `chrome-tint-private`; native screens use
  `surface-private`.
- The address field and the reading pill show the hand symbol and
  "Private" before the host.
- No purple pill, no purple tint on thumbnails.
- What a private tab keeps and shows is unchanged
  ([`docs/privacy.md`](docs/privacy.md#private-tabs)).

### Profiles

- The profile's picture is a circle with its accent as a 4 pt ring; the
  sidebar's first row and the profile picker use the same picture.
- The picker ("Who's browsing?") is a centred row of circles with names
  in Callout under them, on `neutral`; a locked profile has a lock badge.
- The PIN pad's keys sit on one grid, bottom row included.
- A new profile's name field has a placeholder; an empty white field is a
  bug.

### Dialogs, toasts, errors

**Dialogs are the app's own `TVDialog`, never a system alert.** On tvOS
SwiftUI's `.alert` and `.confirmationDialog` present a UIKit alert, and
the phone remote cannot press its buttons
(docs/bugs/2026-11-10-phone-alert-buttons-do-nothing.md). `lint:alerts`
keeps system alerts out of `Browser/`. The dialog stands in for the
system alert, so it keeps the alert's size and order and nobody has to
learn it:

- **A card on a dimmed screen.** `scrim-modal` over whatever is under it,
  which stays visible. The card is 600 pt wide with 44 pt padding and a
  56 pt corner, centred, on the system's regular material
  (`chrome-opaque` under Reduce Transparency).
- **Title in Headline, message in Body `secondary`**, leading aligned,
  the message at most twelve lines. A page's `alert`, `confirm` and
  `prompt` name the site in the title.
- **Text fields come before the buttons** and take focus first.
- **Two buttons sit side by side, Cancel on the left**, 24 pt apart and
  one height. Three or more, or a list to choose from, stack 16 pt apart
  with Cancel last; a list longer than six scrolls inside 640 pt.
- **Focus starts on the preferred button**, else the first ordinary one,
  else Cancel. A destructive button never starts with focus, so a stray
  Select deletes nothing.
- **Buttons are the system's**, Body, the preferred one semibold. A
  destructive one has the destructive role and `destructive` colour.
- **Menu answers Cancel.** A dialog with only OK ignores Menu. The action
  runs after the dialog has closed.
- **A question only the person at the TV may answer** ("Allow a new
  phone?", trusted rules) keeps `tvOnly.` identifiers, so no phone lists
  or presses its buttons. It looks like any other dialog.

The order, the first focus and Menu are `DialogLayout` in BrowserCore,
with tests; this section only fixes the look. Today's card uses fixed 38
and 29 pt fonts; stage 1 moves it to the text styles and tokens.

- **Toasts** are one glass capsule, bottom centre, Callout, 2.5 s, one at
  a time. They report a mode change or a result; they never ask.
- **The Find bar** is a glass capsule at the bottom: the term, the match
  count, previous and next.
- **A page that cannot load gets a native error screen**: a symbol, the
  reason in Title 3, the address in `secondary`, and Reload and Edit
  Address. Today it is a blank white page.
- **An action that cannot happen says why.** Send to Phone with no paired
  phone opens Phone Remote's pairing screen.

### The native player

AVKit's `AVPlayerViewController`, unchanged: the system's transport bar,
content tabs, subtitles, audio and Picture in Picture. The app adds menus
only through AVKit's own extension points (Subtitles, Speed). Nothing of
ours is drawn over the video, and the toolbar and pill are hidden.

### Top Shelf

The extension follows the same cell rules: a site is a tile on the site's
colour with its icon at its own size, never a small icon enlarged, with
its title; a video in Continue Watching is a 16:9 card with a progress
bar. Guest, PIN profiles and private tabs put nothing there. The layouts
are being built separately.

### The pointer and the ring

The pointer disc, the link ring and the scroll anchor keep their current
drawing; stage 1 moves their sizes and colours into the token module and
adds them here. The ring uses the accent.

## Accessibility

- **Larger Text (tvOS 27).** All text uses text styles. At the
  accessibility sizes shelves drop columns: site tiles 6 → 4, page cards
  4 → 3, text cells 3 → 2. A row whose value no longer fits puts the value
  under the label. The toolbar keeps its size and truncates the host.
  Below tvOS 27 the sizes are the table's.
- **Reduce Transparency.** The system draws its glass frosted or opaque.
  Our tinted surfaces use `chrome-opaque` with a `hairline` edge.
- **Increase Contrast.** Chrome gets a `hairline-contrast` edge,
  `secondary` text becomes 80% white, and the selected wash gains a 2 pt
  accent outline.
- **Reduce Motion.** No lift or growth: focus cross-fades to the
  highlighted look. The toolbar and the pill fade in and out and do not
  morph. Shelves do not ease.
- **VoiceOver.** Every toolbar control has a name and, for a switch, a
  value. On a page VoiceOver uses Links mode, as today.
- **Colour is never the only sign**: on is a wash and a filled symbol,
  private is a word, destructive is a word and a glyph, loading is a line
  and the Stop symbol.
- **Hold gestures always have a second way**: every held-Select menu
  item is also reachable by pressing (the tab overview, the sidebar, the
  page menu).

## What we do not copy

| From | Left out | Why |
| --- | --- | --- |
| visionOS | Highlight by gaze, with no focus | tvOS always has one focused item; the focus engine is the platform |
| visionOS | Curved windows, depth between toolbar and window | A TV is flat; depth here would be decoration |
| visionOS | Controls that appear on hover (the tab's close button, labels, the expanding tab bar) | No hover on a TV; hidden controls cannot be found. Close is Play/Pause or the held menu |
| visionOS | White circle for a toggled button | It is tvOS's focus look |
| visionOS | Spatial browsing, 3D models, environments, drag a tab out to a window | No such hardware or windows |
| iPadOS | Tabs in the toolbar (the compact tab bar) | A row of tabs adds focus stops between you and the page |
| iPadOS | Pull to refresh, pinch, drag and drop | No touch screen |
| iPadOS | Light appearance | A TV in a dim room; one appearance to verify |
| iPadOS, visionOS | Tab groups, Reading List, iCloud Tabs, Shared with You, Translate, Summarize | Not in the app, or not possible on tvOS. They get a place when they exist |
| Safari | The name, the compass, Apple's artwork | The app is "Web Browser" |

## Tokens in code

Not built yet; this is the contract stage 1 implements.

- One dependency-free file in `Packages/BrowserCore` transcribes this
  front matter. The app, the Top Shelf extension and the UIKit host read
  it. `Browser/UI/Components.swift`'s `Theme` becomes a thin SwiftUI
  mapping over it.
- A BrowserCore test parses this file's front matter and compares it with
  the module in both directions.
- A lint fails on `Color(red:`, `UIColor(red:`, `.system(size:` and
  `cornerRadius:` literals outside the token module.
- A change that needs a new colour, size or radius edits this file in the
  same commit.
- Copies: none planned. The phone remote's panel (HTML) has its own
  design and is not covered here.

Linter: `@google/design.md` has not been run on this file; the repo does
not have it installed. The front matter adds two groups the spec may not
know, `focus` and `motion`, and uses `rgba()` values. Stage 1 runs the
linter and records its version, date and warnings here.

## Do's and Don'ts

- Do keep the page full screen and bring chrome only on request.
- Do put every control in its fixed place, and dim it when it does not
  apply.
- Do take glass, focus effects, menus, the keyboard and the player from
  the system, and dialogs from `TVDialog`.
- Do use text styles, the safe area and the column widths.
- Do say a state in words as well as colour.
- Don't cover the page with a full-screen control panel.
- Don't draw glass yourself, put glass on glass, or put glass on content.
- Don't use the accent or a white fill for anything but its one meaning.
- Don't hide a control until it is hovered or focused.
- Don't present a system alert, or any system menu the phone remote
  cannot press.
- Don't show engine internals outside Settings > Advanced.
- Don't use the name Safari, its icon, or Apple's screenshots.
