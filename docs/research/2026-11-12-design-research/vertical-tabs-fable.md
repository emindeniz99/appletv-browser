# Fable: vertical tabs in the sidebar (2026-11-13, proposal only)

Recommendation: yes, tabs as a vertical list in the sidebar; keep the grid overview as secondary; no icon-only rail.

- Row: favicon + title, Body 29, 66 pt high; no host line, no live thumbnail (117×66 unreadable). Speaker glyph trailing for a tab playing sound.
- Preview: focus rests ~0.4 s on a row → that tab's snapshot as a 410×231 card beside the sidebar.
- Fit: 8 rows (safe height 960; profile, Tabs header, Bookmarks/History/Settings ~380; 578 left at 70 pt pitch); list scrolls, cut-off 9th row hints more.
- Width: content 410 → 560 pt (panel 640, one third of the screen); ~19 → ~29 title characters.
- Current tab: accent wash; focus lands on it when the sidebar opens.
- Private: list shows only the group you are in; other group is one row at the end ("Private · 2" / "Tabs · 5"); Select switches. Reason: private titles not on screen each time from a normal tab.
- Order: profile, "Tabs · N" header (Select opens grid), New Tab row, tab rows, other-group row, then Bookmarks, History, Settings pinned bottom.
- Remote: switch = P/P twice, Down/Up, Select (adjacent tab 4 presses). Close = held Select → Close Tab / Close Other Tabs / Add Bookmark (P/P can't close: it's the cycle key). Reorder = "Move" in held menu, Up/Down, Select drops (build last; unknown if app can reorder today). New tab = New Tab row + toolbar plus. Right from a row returns to the page.
- Grid overview stays (pictures beat titles when several tabs on one site; P/P fast-closes many; Reopen Closed, Close All). Toolbar Tabs button still opens the grid. Sidebar's old Tabs/Private rows become the list + other-group row.
- No collapsed rail (would take ~100 pt from every page/video; sidebar is an overlay).
- Accepted inconsistency: P/P closes a tab in the grid, cycles in the sidebar.
- Counter-argument: text list is the least TV-like picker; >8 tabs scroll/truncate, maybe slower than grid; Bookmarks/History/Settings up to 8 Downs away; second tab view to build and mirror on the phone. If the owner usually has >~12 tabs, make the grid the P/P destination instead.

Light mode (Fable): dark first, app forced dark (overrideUserInterfaceStyle) so alerts/keyboard/search match; tokens named by role with a Light column reserved. Reason: 4 accessibility settings × 2 appearances to check. Counter: Apple apps follow the system. Would change mind: owner's TV set to Light/Automatic → follow system from stage 1.
