# Independent critic: tabs on the TV (2026-11-13, proposal only)

Recommendation: sidebar = vertical tabs; grid stays as "All Tabs"; no horizontal strip.

Sidebar top to bottom (490 pt panel, 410 content, 960 safe height):
1. Profile row 80 pt.
2. Segmented switch "7 Tabs | Private 2" 66 pt (same control as the grid header; replaces the Private row).
3. "+ New Tab" row (Private side: "New Private Tab"), at top so it never scrolls away.
4. Tab rows 66 pt, 4 pt apart, scrolling: favicon 40 pt in 48 pt rounded square (monogram fallback); title Body 29 one line (host if no title); trailing glyph only for state (speaker, loading). No close button, no thumbnail.
5. Bookmarks, History, Settings pinned at bottom (3×70).
Fit: ~6 rows + 7th cut off (3–4 at accessibility sizes); titles ~18–20 characters; marquee on focus (UILabel.enablesMarqueeWhenAncestorFocused; SwiftUI unchecked); try 560 pt panel on TV.
Current tab: accent wash; VoiceOver "current". Private: opens on the current tab's side; private titles never shown on the normal side; Private side panel takes chrome-tint-private; empty Private side shows only New Private Tab. Focus lands on the current tab's row ("Start Page" for an empty tab).
Presses from a page: neighbour 4 (P/P, P/P, Down, Select); k rows away 3+k; grid today 8; with page media holding P/P ~8+ (gap; unchecked whether P/P reaches the app with focus in the toolbar during playback).
Close/new/reorder: hold Select on a row → Close Tab (focused first), Close Other Tabs, Move, Add Bookmark, Show All Tabs. After close focus to row below (or above); closing the current tab shows the neighbour; sidebar stays open. Move: lift, Up/Down, Select drops, Back cancels (as start page Move). One tab order shared by list and grid. No swipe-to-close.
Grid stays: recognise by picture (five same-site tabs), Close All, Reopen Closed; from toolbar Tabs button and "Show All Tabs". Toolbar Tabs focus label becomes "All Tabs".
No collapsed rail (would take ~120 pt from every page or be no faster; favicons weak at 3 m). Rejected: strip under toolbar (4–5 titles, focus stops between toolbar and page); grid only.
Conflict (Rule 7): P/P = next layer everywhere except the grid, where it closes the focused tab (owner answer 6) → someone pressing P/P to leave the grid closes a tab. Pick: close only from the hold menu in grid and sidebar; P/P in the grid returns to the page. Reverses answer 6 → owner's call.
Strongest against: the grid already does this with pictures; a title list is a second switcher; Bookmarks/History/Settings sit below a scrolling list. Partial fix (inference): show the focused tab's saved snapshot (PageThumbnail) in the dimmed area behind the sidebar.
Only the TV can settle: whether a 29 pt title cut at ~20 characters + favicon is enough to pick among similar tabs; time sidebar vs grid, 490 vs 560 pt.
Sources: 9to5Mac 2026-11-03 (27.3 vertical tabs), Macworld, TechRadar, Daring Fireball (disagree on devices), Apple forums thread 751177 (tvOS 18 sidebar TabView ≤7 tabs), Android TV navigation drawer.
