# visionOS Safari research (agent report, 2026-11-12)

Reference images (local only, never publish): design-research/visionos/ 01–07, zz-toolbar-crop.png, icons-*.png.

## 1. Window anatomy
- Content window: glass plane, window bar + close below, resize corners (HIG Windows). Default 1280×720 pt ~2 m away; Safari = tall initial shape. Window grows when further (WWDC25 237). visionOS 27: curved windows, Safari among first (support 149067); no 3rd-party API.
- Toolbar ornament: fixed max size (HIG Layout); floats parallel, slightly in front, moves with window; glass bg, borderless buttons (HIG Ornaments).
  Order (visionOS 27): [Sidebar] · [Back][Forward] · pill{ Page Settings (≡, leading) | mic + compact host centred | Spatial Browsing | Reload } · [Share][New Tab +][Tabs].
  [inference] icon buttons = circles on own lighter platters ~44 pt; pill capsule same height; groups separated by space; ornament ~60% window width, above window with a gap. visionOS 1: "AA" page menu on the right of pill, lock before host.
  Typing: pill shows mic, magnifier, "Search or enter website name".
  Selected/toggled = white circle with dark glyph (HIG Buttons).
- Tab bar: with several tabs, a tab row below the search field; close by selecting then × on its left. Nav bar "expands to show browser tabs" via a custom hover effect (WWDC25 303).
- Sidebar: inside window, leading, darker material. "Safari" title + Tab Groups button; rows: N Tabs, Private, user groups; then Bookmarks, Reading List, History. Private = a tab group, bg turns grey. Profiles since visionOS 2; "profile button" with delayed hover (WWDC25 303). visionOS 27: Organize by Topic.
- Tab overview: Tabs button → overview; close × at upper-left fades in half on looking at tab, full on looking at × (fix for accidental closes, WWDC25 303). visionOS 1: curved horizontal row of large live thumbnails, favicon+title under each, glass header "3 Tabs · + New Tab · New Window · Done". visionOS 27 Multi-Tab View: carousel of tall narrow pages, scroll by look/pinch-drag, Add/Exit.
- Start page: background image, Privacy Report, iCloud Tabs, Shared with You, Edit at bottom; favourites as address-field suggestions. [inference] Favourites/Frequently Visited/Reading List like iPad.
- Address field: compact host; dictation mic (Look to Dictate); suggestions while typing; "site term" Quick Website search; reload in field; pull-down reload.
- Page Settings menu: text size A/A, Translate, Summarize, Hide Distracting Items, Reader + Website Settings (Use Reader Automatically), Downloads, Privacy Report, More Options, website environments. Share sheet: Find on Page, bookmark, Reading List, Markup.
- Spatial browsing (26): blue banner across URL bar; article view text over coloured haze; side accessory window (title, host, Summarize); video view chromeless with Related/Info panel; toolbar shrinks to [Back][Fwd]{page menu|host|exit}[Info][+].
- Video: full screen fades the page; environments (Light/Dark), Minimize to return; immersive media. PiP on visionOS Safari: not found.
- <model>: stereoscopic portal behind page; orbit; Quick Look. 27: Immersive API.

## 2. Interaction
- Look then pinch → pointerdown/move/up; page sees coarse pointer, no hover (WWDC23 10279).
- WebKit "interactive regions" from markup (links, buttons, form controls, ARIA roles, cursor:pointer); gentle highlight shaped by border-radius; page never told gaze; no CSS :hover.
- System hover: subtle brightening outside app process, never triggers action (HIG Eyes). Toolbar symbols reveal labels on look. Effect timing: instant/delayed/ramp. Disabled: no highlight.
- Targets: 60×60 pt hit area, centres ≥60 pt apart, 4 pt padding; or ≥16 pt margin; rounded shapes.
- Scroll: pinch-drag; Look to Scroll opt-in (Safari, TV).
- Text: floating keyboard window, Look to Dictate, hardware keyboard + Cmd shortcuts.
- Long press: link previews (Open in New Tab/Background), context menus; drag link/tab out = new window.
- Focus system (keyboard/controller) separate from gaze hover.

## 3. Visual language
- Glass window fixed, no Dark Mode; thin material for buttons on glass, regular for sidebars, thick for dark contrast; darker separates, lighter draws attention, don't stack lighter.
- Vibrancy label/secondary/tertiary, mostly white text.
- Type heavier than iOS: body Medium, titles Bold, wider tracking; Extra Large Title.
- Concentric continuous corners (inner + padding = outer). Buttons 28/32/44/52/64 pt; icon-only circles, text capsules. Sound for feedback.
- Ornaments in front; sheets push parent back + dim; prefer push nav.
- One ornament, kept visible; hide only when diving into content (video/photos). [inference] Safari tints from page, no own tint.

## 4. Changes
- v1→2: profiles, pinned tabs, Siri reads page, web video in Environments, panoramas.
- 26: spatial browsing; Page Settings moved to leading end of pill; <model> default; immersive video; website environments; Look to Scroll. Liquid Glass changed little on visionOS.
- 27: curved windows, Multi-Tab View, web environments + Immersive API, Organize by Topic. Safari 27.3 vertical tabs reported for iOS/iPadOS/macOS only.
- Unchanged: top floating capsule ornament with 3 groups, sidebar with tab groups, curved tab row.

## 5. Transfer to TV
Transfers: (1) one detached glass toolbar nav|pill|actions, icon-only circles, labels on highlight; tvOS tab bar 68 pt tall, 46 pt from top, scrolls offscreen → ornament auto-hides, Back returns focus to toolbar. (2) Interactive regions from the DOM → directional focus over them, no pointer (HIG Focus). (3) Highlight never activates; press does. (4) Generous targets; tvOS grid 40 pt h / 100 pt v spacing, 60/80 pt safe area. (5) Tab overview = horizontal shelf of large live thumbnails + header (N Tabs / New Tab / Done). (6) Sidebar: tab groups, Private, Bookmarks, Reading List, History, profiles, darker material, leading. (7) Start page: Favourites, Shared with You, iCloud Tabs, Privacy Report over a background. (8) Lean-back mode like spatial browsing: reader over coloured haze + side panel (Summarize/Info/Related); chromeless video with Related/Info. (9) Chrome persists while focused. (10) Compact host, mic, suggestions; Siri dictation + system keyboard.
Conflicts: gaze/curvature/depth/model/immersive don't exist. Highlight: visionOS brightening + white-fill = selected; tvOS focus = lift/scale/illumination/parallax → on TV focus owns lift+bright platter; selected uses tint/checkmark. tvOS always has one focused item → define initial focus + restoration. Reveal-on-hover (tab close, tab-bar expansion) → long press/context menu/Play-Pause. Pinch-drag scroll → clickpad swipes; full-screen content takes gestures.
Open: PiP on visionOS Safari; profile switcher placement; exact start-page sections; when Hide Distracting Items arrived; exact ornament/pill sizes.

Sources: support.apple.com/guide/apple-vision-pro (browse, tabs 27, settings, spatial browsing, private, view media, keyboard), webkit.org/blog/17118, HIG (windows, ornaments, layout, buttons, materials, eyes, focus-and-selection, toolbars, tab-bars), WWDC23 10076/10279, WWDC25 237/303, WWDC26 204, support 149067, MacStories visionOS 2/26 reviews, 9to5Mac 2026-11-03.
