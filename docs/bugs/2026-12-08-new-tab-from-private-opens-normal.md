# New Tab in a private tab opens a normal tab

Status: fixed (82e3adff)

Seen in the tvOS 27.2 simulator on 2026-12-08, while checking
[`2026-12-07-close-tab-switches-side.md`](2026-12-07-close-tab-switches-side.md)
with `mise run wb`.

## What happens

On a private tab, press New Tab on the toolbar. The new tab is a normal tab,
and the pages you open in it go into history. You left private browsing
without asking. Safari's + in private browsing opens a private tab.

The same happens to a page that comes from outside while a private tab is on
screen (Top Shelf, Siri, a deep link) and to the phone's New Tab and Open in a
new tab.

## Cause

`run(.newTab)` (`BrowserViewController.swift`) called `TabManager.newTab`
without `isPrivate`, which defaults to a normal tab. So did `open(_:)` for a
page from outside and the phone remote's `.newTab` and `.open(_, newTab:)`.
Links a page opens in a new tab already stayed private, and so did a link the
phone shares. Each entry point chose the side on its own, and the ones written
without one got the default.

## Every entry point

| Entry point | Side |
| --- | --- |
| Toolbar New Tab and `run(.newTab)` (the menu, the remote's keys) | shown tab's (was normal) |
| A page from outside: Top Shelf, Siri, a deep link, an extension page's link (`open(_:)`) | shown tab's (was normal) |
| Phone: New Tab, Open in a new tab | shown tab's (was normal) |
| Phone: a shared link | shown tab's |
| A link or window a page opens, Open in New Tab, Tab History's Open in New Tab | its own tab's |
| Sidebar and All Tabs: New Tab on one side; New Private Tab; Open in New Private Tab | the side picked |
| Reopen Closed Tab | normal: only normal tabs are kept as closed |
| An extension's `tabs.create` | normal: extensions never reach a private tab |

## Fixed

`NewTabSide` in BrowserCore picks the side for every entry point in the table,
through `TabManager.opensPrivate`; `NewTabSideTests` holds each rule.
`FocusTransitions/testNewTabFromAPrivateTabStaysPrivate` presses New Tab in a
private tab and looks for the private start page's notice. With the old line
put back it failed in the tvOS 27.2 simulator; with the fix it passes
(2026-12-08). The phone, Top Shelf, Siri and extension paths are covered by the
core tests only.
