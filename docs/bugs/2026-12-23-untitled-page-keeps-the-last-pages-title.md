# A page without a title keeps the title of the page before it

Status: open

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

## Cause (read in the code)

`BrowserTab.webViewDidChangeState` takes WebKit's title only when it is not
empty, and `webViewDidCommitLoad` clears the old one only when the host
changes. `webViewDidFinishLoad` then writes the kept title into history.
Another site's page does not get the wrong name, so this is not the class of
[`2026-12-22-window-names-uncommitted-address.md`](2026-12-22-window-names-uncommitted-address.md).

Text files and any page without a `<title>` go the same way in the code. A
bookmark, Save for Later and Send to Phone take the same `displayTitle`.
None of these was tried.
