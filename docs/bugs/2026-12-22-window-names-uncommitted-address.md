# A window is named for a page it never got

Status: fixed (19cc2c33)

Found on 2026-12-22 in the review of the work since 2026-12-03, by reading
the code and by probes of WebKit on macOS. Present since windows became real
ones on 2026-12-17
([`2026-12-17-real-popup-window.md`](../roadmap/done/2026-12-17-real-popup-window.md),
`0b7862b5`). **Released in v0.7.0 and v0.8.0.**

## What happens

After one press of the user, a page can show its own content under the name
and the lock of a site it chose:

1. `w = window.open('https://bank.example/')`, then `w.stop()`.
2. `w.document.body.innerHTML = '…'`: until a page of its own commits, a
   window shows an empty document with its opener's origin, so the opener can
   write there.

The new tab shows the opener's page. The toolbar and the reading pill said
"bank.example, Secure".

The same happened:

- without `stop()`, while the address does not answer;
- after an answer without a page (a 204);
- after the other site's page did load: the opener sent the window to
  `about:blank`, or to a `blob:` page it made, and wrote there. The site's
  name stayed.

## Cause

`TabManager.newWindow` made the tab with the address the page asked for, so
`BrowserTab.url` held it before anything had loaded.
`ShownAddress.address(committed:loading:)` took the loading address when
nothing had committed. After `stop()` WebKit has no address at all, and
`syncFromEngine` then left the tab's as it was.

`syncFromEngine` and `webViewDidCommitLoad` also took over only http and
https addresses. A tab that went from a site to `about:blank` or a `blob:`
page therefore kept the site's address.

Every reader of `tab.url` was wrong with the toolbar. By reading the code:

| Reader | What it did for the opener's page |
| --- | --- |
| Toolbar, pill, page menu, This Site | named the other site, and its settings |
| Share, Send to Phone, QR code, bookmarks, Save for Later, Hide an Element | took the other site's address |
| Tab lists, the phone's tab list and page | the other site's address and icon |
| History | the title the opener wrote replaced the title of an earlier visit; a finished `about:blank` page counted as a visit to the site |
| Saved session, recently closed | the other site's address with the opener's title |
| Extension commands in This Site | offered, and told the extension, the address being loaded |

These take their site from somewhere else, and were right:

| Reader | Where its site comes from | Checked by |
| --- | --- | --- |
| JavaScript alerts and prompts | the origin of the frame that asks (`BrowserWebView`, `run(_:from:answer:)`), here the opener's | seen in the simulator, before the fix and after: both say 127.0.0.1 in a window for localhost (`?then=dialogs`) |
| The entry screen for a password field, and AutoFill | the page's own `location.origin` (`PageScripts`, `AutoFillSite.site(reportedOrigin:)`), `null` at `about:blank` | `testAPasswordFieldInTheWindowIsNotTheOtherSites`: "Unknown site"; `AutoFillSiteTests` |
| HTTP sign-in | the host that sends the challenge (`BrowserWebView`, `didReceive challenge`), and the password goes only there | `HTTPSignInTests`: a host that is not the one being loaded does not ask |
| Certificate exceptions | the challenge's host and port, and the toolbar's own address | `CertificateExceptionsTests`: a blank window has no place an exception covers |
| Allowed Websites Only | each navigation's own address (`BrowserTab`, `shouldStartLoad`) | `testAWindowForASiteOffTheAllowedListLoadsNothing`; the toolbar over the refusal was wrong and is fixed |
| Per-site blocking | the page each request comes from, set for each navigation (`ruleListsFor`); all lists apply until one commits | `testAWindowBorrowsNoBlockingChoice` |
| Trusted Clicks | none: the setting is for every site, and the press goes to the page under it | `testATrustedClickLandsInTheOpenersPage` |
| Autoplay, Pop-ups, the native player's cookies | the committed page and the one loading, both (`ShownPage`) | read only; `ShownPageTests` for the rule |

## Fix

Compared:

- **Chromium** names the pending address of a window until another page
  touches its first document (`GetVisibleEntry`, `IsUnmodifiedBlankTab`),
  then `about:blank`. WebKit does not tell an app that the document was
  touched, so the browser cannot follow this.
- **Firefox** does not trust a window that has an opener for the address it
  is loading (`checkEmptyPageOrigin` answers no for any such window).
- **WebKit** itself gives an app the address being loaded and leaves the
  rule to the app (`PageLoadState::activeURL`). Safari's own rule is not in
  the open source and was not tested.

Chosen, the strictest: a window is on `about:blank`, Not Secure, until a page
of its own commits, whoever started the load. That includes Reload and a
typed address while the window has no page yet. A sign-in window
shows `about:blank` with its progress line for the moment before its page
arrives; after that nothing changes. The window's link to its opener is as
before.

- `TabAddress` (BrowserCore) is what a tab is on: the start page, a web
  address, or a page with no site. `ShownAddress.named` answers with it, and
  a tab whose page has no site loses the name it had. `blob:` and `data:`
  pages show their scheme alone, since the page chooses the rest.
- `BrowserTab.url` can no longer be set. It is the web address of
  `BrowserTab.address`, so every reader in the table follows without a
  change of its own.
- The address asked for is kept apart (`addressToReopen`). A relaunch, or an
  idle tab's freed engine, loads it anew as the site's own page. The saved
  session leaves the opener's title out.
- The tab's title goes when another site's page commits, so a page without a
  title does not keep the one before it.
- A private window's title is hidden from the phone's screen list although it
  has no address (`PrivateTabs.revealingTexts`).
- An extension's menu items follow the page on screen (`committedURL`).

### The class

Two things keep it fixed. The type: an address a page asked for cannot
become the tab's by an assignment. And `lint:pending-page` now fails on any
read of a web view's `url` outside the tab and the engine, unless
`pending-page.allow` says why.

## Tests

- `WindowNameTests` (test page 62): the five ways above, Stop and
  Reload on an address that never answers, a relaunch, and the readers in
  the second table.
- `ShownAddressTests`, `TabAddressTests`, `PrivateHistoryTests` and a case in
  `CertificateExceptionsTests` in BrowserCore.

In the tvOS 27.2 simulator on 2026-12-22, first on the app without the fix
(the commit before it, with these tests):

- Eight cases failed. The toolbar said "localhost, Secure" over the opener's
  page after `stop()`, and "localhost, Not Secure" (the test server speaks
  http) while the address did not answer, after a 204, on `about:blank`, on
  the `blob:` page, before the relaunch, and over the refusal of Allowed
  Websites Only. The password case failed on the pill behind the entry
  screen; the screen itself said "Unknown site".
- The trusted click and the blocking case passed, as they guard what was
  right already.

With the fix all ten pass, and so do `PopupWindowTests` (3),
`PopupFormTests` (5), `PopupGuardTests` (8), `TabHistoryTests` (9),
`ClosedPagesTests/testStartPageFromHomeHoldsThePageUnderIt` and
`IdleTabsTests/testTheOpenerOfAnOpenWindowKeepsItsWebView`. The window's alert
and prompt named 127.0.0.1 in three runs of three.

`PageIsolationTests`: every case passed but
`testThePageCannotSeeTheCookieBannerPrehide`, which failed in two of four
runs with the fix and none of six without it. Its page notes a change only
when it draws a frame. In both failing runs it drew one frame before the
banner was answered, so it reported neither `hidden` nor `shown`. One of the
six runs without the fix drew its second frame 66 ms before the answer, so
the stall is not this change's; the test needs a wait for the first frames.

`e2e:quick` on the fixed app passed in full twice (84 and 98 checks). A run
before that missed two checks of the secure connection, both while the
phone page was still connecting to the TV.

Not checked: the TV (device checklist 125), and a real sign-in.
