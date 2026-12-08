# Closing a private tab can show a normal tab while private tabs remain

Status: fixed (cec44e18, 7619d7ce)

Found in the Webby audit
([`research/2026-12-07-webby-audit-core.md`](../research/2026-12-07-webby-audit-core.md),
finding 5). Read from the code; the tests below confirm the rule.

## What happens

Close the tab on screen, and the browser shows the tab that took its place in
the list, private or not. With tabs N1, P1, P2 and N2 (P for private), closing
P2 shows N2 while P1 is still open. You leave private browsing without asking,
and the pages you open next go into history.

Close All Tabs on the normal side, with private tabs open, shows the first
private tab.

## Cause

`TabManager.close(_:)` shows `tabs[min(index, tabs.count - 1)]`
(`TabManager.swift:295-298`, from Webby), and `closeTabs` shows `tabs[0]`
(lines 331-332). Neither looks at `isPrivate`. Private tabs sit among normal
ones because Open in New Private Tab and a private tab's links insert after
the tab that opened them.

## Fix

After a close, show the next tab on the same side (`TabOrder`), then the most
recently used tab on that side, and only then a tab on the other side or a new
one. Put the choice in BrowserCore with a test for each case.

## Fixed

`TabAfterClose.next` in BrowserCore chooses the tab, and `TabManager.close`
and `closeTabs` only show what it chose: the next tab on the same side, then
that side's most recently used tab, then the one before it, then the other
side's most recently used tab or its first. With no tab left, a new normal
tab. Close All Tabs on the normal side opens a new normal tab and never shows a
private one. Close All Tabs on the private side shows the most recently used
normal tab, or a new normal tab: closing every private tab is leaving private
browsing (`7619d7ce`; at first it opened a new private tab).

`TabAfterCloseTests` holds one case per rule, the N1, P1, P2, N2 case above
among them. Run first against Webby's rule, extracted as it was, nine of its
eleven tests failed. Not reproduced in the simulator: agent access cannot
run a tab row's Close Tab. `SidebarTests/testCloseTabOnTheCurrentRowKeepsTheSidebarOpen`,
`SidebarTests/testPrivateSide` and `ClosedPagesTests/testClosingAPlayingTabSilencesIt`
pass with the fix (tvOS 27.2 simulator, 2026-12-08).
