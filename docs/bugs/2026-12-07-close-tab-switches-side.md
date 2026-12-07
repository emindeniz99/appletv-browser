# Closing a private tab can show a normal tab while private tabs remain

Status: open

Found in the Webby audit
([`research/2026-12-07-webby-audit-core.md`](../research/2026-12-07-webby-audit-core.md),
finding 5). Read from the code; not run.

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
