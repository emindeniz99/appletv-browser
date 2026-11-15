# iPadOS/iOS/macOS Safari 26–27 + tvOS 26–27 research (agent report, 2026-11-12)

Screenshots (local only): design-research/ipados-tvos/ — tvos26-tv-app, tvos26-player-transport, tvos26-control-center, ipados27-safari-tab-overview, ipados27-safari-profile-menu, ipados27-safari-address-suggestions, ipados264-safari-compact-a/b, macos264-safari-compact, ios26-safari-compact-layout, ios26-safari-minimized-address-bar. HIG publishes no tvOS focus scale/parallax/corner numbers; those are inferred.

## 1. iPadOS 26/27 Safari
- Tab bar: Separate (default) or Compact (removed in 26.0, back in 26.4). Settings: Show Color in Tab Bar, Hide Tab Bar While Scrolling, Open New Tabs in Background, Close Tabs.
- Compact: address field + current tab merge; other tabs shrink to short titles; row = sidebar, back capsule, one glass capsule (tabs + active address with reload), share, +, tabs.
- Separate: left sidebar button + profile/tab-group capsule ("Personal") + back capsule; centre address capsule (Page Menu icon, host, extension icon, reload); right capsule share/+/tabs. Each group its own floating glass capsule. 26.0 tab bar sized to contents.
- Liquid Glass = functional layer floating above content; scroll edge effect (Soft on iOS/iPadOS, Hard on macOS); scrolling collapses URL bar to a narrow address-only pill; long-press pill → glass menu. Page Menu "Hide Toolbar".
- Address suggestions: large glass panel — top hit (favicon/title/host), search suggestions with fill-in arrows, "On This Page – Find (n matches)", mic + clear in field; favorites while typing (choose source folder).
- Tab overview: glass sidebar left; segmented control (Private | n Tabs | group); 3-col thumbnail grid (favicon, title, close X); + / search / blue ✓ Done. Long-press Done = close all; long-press + = recently closed. iPadOS 27 AI Topics (grouped with counts). 27.3 beta Vertical Tabs (icons, widenable).
- Sidebar: tabs, Private, Tab Groups (+), iCloud Tabs, Saved (Bookmarks, Reading List, History, Shared with You); multi-select actions; pinned tabs.
- Profiles: name, icon, colour; own favourites/history/tabs/groups/extensions; new-tab setting; switch from the profile/group name top-left.
- Start page: Tab Group Favorites, Favorites, Suggestions (Shared with You), Privacy Report, Reading List, Recently Closed, iCloud Tabs, Background Image (own photo), same on all devices; Edit at bottom. iOS 27: Resume Browsing.
- Page Menu (left of address): Page Zoom, Hide Toolbar, Reader, Request Desktop, Summarize, Customize Menu, Translate, Notify Me (27), Website Settings (Use Reader Automatically; reader summary + TOC), Privacy & Security → Privacy Report, Find on page, Hide Distracting Items (eye-slash marker, Show Hidden Items), Report a Website Issue (26).
- Private: sidebar entry, not synced, locks when unused, extensions with data off, separate search engine. No source on its visual tint in 26/27.

## 2. iOS / macOS (TV-relevant)
- iOS 26 layouts Compact (default)/Bottom/Top; compact = back/forward + address capsule + ⋯ (share, bookmarks, tabs behind ⋯). Lesson: fewer always-visible buttons, ⋯ overflow, host-only pill while reading.
- iOS 27.0: no Safari UI changes (AI topics, Notify Me, Create an Extension). 27.3 beta: Vertical Tabs, Adaptive Dark Mode ("Try" makes a dark version).
- macOS Tahoe: translucent toolbar taking page colour; compact back in 26.4.

## 3. tvOS 26/27 language
- Liquid Glass in navigation, Top Shelf, Control Center; image views/buttons become glass on focus; player button backgrounds glass. Needs Apple TV 4K 2nd gen+; tvOS 27 only on 4K 2nd/3rd gen.
- Materials: glass only on controls/navigation, never content, never glass on glass; clear variant only over media with 35% dark dimming over bright content. ultraThin (full-screen light), thin, regular, thick (dark).
- Focus: parallax lift/sway/shine; never a pointer; states unfocused/focused/highlighted/selected/unavailable; art at focused size; inactivity dims unfocused content. Layered images 2–5 layers, parallax almost unnoticeable. Focus ring for text/search fields; highlight for lists/collections. Derived focus scale: ~1.14× square, ~1.09× 16:9, ~1.11× banner height.
- Tab bar: translucent, selected tab opaque, drop shadow when focused; 68 pt tall, 46 pt from top (fixed); scrolls off with single-view content; Menu/Back returns focus to it; overflow fades.
- Sidebars: TV app left sidebar (since 17.2; move far left); tvOS 27 "sidebar focus highlight"; Music sidebar; Podcasts tvOS 27 sidebar; SwiftUI NavigationSplitView floating sidebar (tvOS 18).
- Shelves: TV app portrait posters ~6/row, small row title, cut-off item hints scroll; Continue Watching cards with progress + text over image.
- Player: transport controls (subtitles, audio, actions) + content tabs (Info, Episodes, Chapters); ≤2 steps; >2 s load → black + spinner. tvOS 26: small subtitle then large bold title left, full-width scrubber, glass capsule tabs bottom-left, three glass circle buttons right (subtitles, audio, PiP).
- Control Center: hold TV button; glass platters; big square Power tile, pill tiles, circle buttons, clock + avatar.
- Text entry: Siri Remote → linear (single-row) keyboard; other devices grid; Play/Pause cycles case/symbols; hold key for accents; hold Siri to dictate; iPhone keyboard notification. Minimise text entry; URL keyboard type; search suggestions + recents.
- Remote: swipe moves focus, press activates, Back = parent (top level → Home), hold Back = Home; ignore accidental taps.
- Top Shelf: carousel actions, carousel details, sectioned row, scrolling inset banner (3–8); static 2320×720.
- Accessibility: tvOS 27 system Larger Text (Large → AX XXXL); Apple's example shelves 6→4 columns at AX sizes, cards horizontal→vertical. Glass adapts: Reduce Transparency frostier, Increase Contrast border, Reduce Motion no elastic; Reduce Motion → fades instead of z/scale. tvOS 27 SDK: buttons no longer take asset accent colour for label tint.

## 4. Numbers (1920×1080 pt canvas)
- Safe area 60 pt top/bottom, 80 pt left/right. Grid 40 pt between columns, ≥100 pt between rows. Unfocused widths: 2 col 860, 3 560, 4 410, 5 320, 6 260, 7 217, 8 184, 9 160 (sum ~1760).
- Type: Title 1 76/96 Medium; Title 2 57/66 Medium; Title 3 48/56 Medium; Headline 38/46 Medium; Subtitle 1 38/46 Regular; Callout 31/38 Medium; Body 29/36 Medium; Caption 1 25/32 Medium; Caption 2 23/30 Medium. Default 29, min 23; avoid Ultralight/Thin/Light.
- Controls 66×66 default, 56×56 min; ~12 pt padding with bezel, ~24 without. Contrast 4.5:1 (≤17 pt), 3:1 (≥18 or bold); text to 200%.
- Tab bar 68 pt / 46 pt. App icon 800×480 px, 2–5 layers. Top Shelf poster 404×608 actual, 380×570 focused.
- Corners: none published; concentric (inner = parent − padding; capsule = half height). Inferred posters 12–16 pt, Control Center tiles 30–35 pt, player buttons capsules/circles.

## 5. Inferred principles
1. Content hero; chrome a glass layer; while page focused show slim host-only glass pill; full toolbar back on Menu/Back or focus to top edge.
2. Top glass tab bar for main areas (fixed 68/46 slot, hides on scroll, Back returns) — or a left sidebar (TV/Music/Podcasts style) mirroring iPad Safari's sidebar if >5 sections / tab groups + profiles.
3. Address field = a tvOS search screen: linear keyboard URL type, dictation, iPhone handoff, suggestions first (favourites, history, Shared with You, then engine).
4. Tab overview + start page = tvOS shelves: 16:9 thumbnails 4–5 columns lifting on focus; start page rows in iPad order; background image with 35% dim behind glass; fewer columns at AX sizes.
5. Page Menu = glass panel from the toolbar like the transport panel: Zoom first, Reader, Hide Distracting Items, Translate, Website Settings, Request Desktop; ≤2 steps.
6. Video → native AVKit player with glass transport, content tabs, PiP.
7. Profiles/Private follow the system profile switcher; Private own sidebar entry and different look.
8. Prefer focus over links/fields/media to a pointer; if a pointer, large and visible.
9. Safe areas and type sizes; nothing below 23 pt; default zoom so body text ≈29 pt+.
10. Glass only in chrome; clean fallback under Reduce Transparency/Increase Contrast/Reduce Motion; Apple TV 4K 2nd gen minimum.
