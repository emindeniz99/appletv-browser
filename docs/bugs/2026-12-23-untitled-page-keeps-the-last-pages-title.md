# A page without a title keeps the title of the page before it

Status: fixed (ed9dc93f)

Found on 2026-12-23 in the
[0.9.0 walkthrough](../research/2026-12-23-walkthrough-0.9.0.md), tvOS 27.2
simulator, Debug build of main `3bf48350`. Three of three tries.

## What happened

A JSON answer has no title. Opened in a tab right after another page of the
same site, it takes that page's name:

- `/text-view/data.json` after the page "SponsorBlock": the sidebar's row
  read "SponsorBlock". The same after a relaunch.
- `/text-view/small.json` after the page "DASH film": the sidebar's row and
  the newest row of History read "DASH film". History then had two rows
  called "DASH film", and one of them opens the JSON.

Tab History names the same page `127.0.0.1`, its host, which is what the
sidebar and History should do.

## Cause

`BrowserTab.webViewDidChangeState` takes WebKit's title only when it is not
empty, and `webViewDidCommitLoad` clears the old one only when the host
changes. `webViewDidFinishLoad` then writes the kept title into history.
Another site's page does not get the wrong name, so this is not the class of
[`2026-12-22-window-names-uncommitted-address.md`](2026-12-22-window-names-uncommitted-address.md).

Text files and any page without a `<title>` go the same way in the code. A
bookmark, Save for Later and Send to Phone take the same `displayTitle`.

A second case has the same cause. The tab names a typed address at once,
while the page before it is still on screen, and WebKit gives that page's
title until the new one commits. Until then the new address went by the old
page's name, for a bookmark and the saved session too.

## Fix

A title belongs to the document that gave it (`TabTitle` in BrowserCore). It
goes when another document commits, and already when the tab names an
address that is not on screen yet (`TabAddress.names`). A reload and a
restored tab keep their name until the page has loaded; a page that then has
no title loses it, so a name 0.9.0 saved wrongly goes on the next load.

The class, everything that belongs to one page and was shown for the next:
the blocked count
([its bug](2026-12-23-blocked-count-carries-to-a-typed-address.md)), and the
pill's colour, which a typed address on another site borrowed until its page
came.

A row 0.9.0 wrote into History with the wrong name keeps it. A visit without
a title does not clear an older title there, since a page may give its title
only after it has loaded.

## Tests

- `TabTitleTests` (BrowserCore), six cases.
- `NextPageUITests.testAPageWithoutATitleIsNamedByItsHost` (sidebar and
  History) and `testAnAddressOnItsWayIsNotNamedByThePageBeforeIt`.
