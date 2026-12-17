# After Select on YouTube's search box the ring is gone, and two more Selects reach the prompt

Status: fixed (0fc75468)

Found in the new-user walkthrough
([`2026-12-17-new-user-walkthrough.md`](../research/2026-12-17-new-user-walkthrough.md)),
tvOS 27.2 simulator, Debug build of `037feb4a`, smart focus (the default).
Seen once.

## What happened

1. Open YouTube from the start page (the mobile site, `m.youtube.com`, no
   account). The home page shows only Explore, the search box and the
   microphone.
2. Put the ring on the search box (Left from the microphone; see
   [`2026-12-17-youtube-right-skips-search-box.md`](2026-12-17-youtube-right-skips-search-box.md))
   and press Select.
3. YouTube replaces its box with a search bar at the top of the page. No
   ring shows anywhere, and no text prompt opens.
4. Select shows the ring again, on the new search bar.
5. Select opens the app's text prompt ("Search YouTube").

Three Selects for one field. The first walkthrough counted the same
steps on 2026-12-16 (its finding 6).

![After the first Select: YouTube's search mode, no ring](../research/2026-12-17-new-user-walkthrough/08-youtube-search-mode-no-highlight.jpg)
![After the second Select: the ring on the search bar](../research/2026-12-17-new-user-walkthrough/09-youtube-highlight-after-second-select.jpg)

## What we know

`b66ed3dc` (fix(smart-focus): keep the ring on what a click put in its
place) was in this build. Its commit message names this case, "a search
button the site turns into its search bar". The fix moves the ring onto
the smallest target under the clicked element's middle. On YouTube the
new search bar sits at the top of the page, far from the old box's
middle, so the rule finds nothing there. A fix needs another source for
the successor, such as the element the page focused (`document.activeElement`
after the click), and a test page where the new field appears away from
the clicked one.

## Cause and fix

Two things stopped the ring, measured on 2026-12-17 in a pool simulator
with the Web Inspector (`mise run inspect`):

- The click adds `#searching` to the address. `followSelect`, which
  looks for where the ring should go after a click, stopped as soon as
  the address differed from the one it started on. It now treats an
  address that differs only in its fragment as the same page
  (`PopupGuard.sameAddress`).
- With the old box gone, nothing took its place and nothing lay under
  its middle, so neither `replacement` nor `successor` found a target.
  YouTube had focused the bar's field (`document.activeElement` was its
  `input`). The scan now marks the target that has the page's focus
  (`fo`, in its document or its shadow root), and `followSelect` asks
  for it (`LinkNavigation.focusTaken`) before `successor`.

On YouTube, after the fix: Select on the box puts the ring on the bar's
field ("Search YouTube") and the next Select opens the text prompt. Two
Selects for one field instead of three.

The test page `/links?kind=search-bar` has the same shape: a row of
Explore, a wide search box and Voice; a click on the box hides the row,
opens a bar fixed at the top, focuses its field and adds `#searching`.
`SmartFocusTests.testSearchBoxThatOpensABarElsewhereKeepsTheRingOnItsField`
failed with neither change, failed again with only the focus rule (the
hash change still stopped `followSelect`), and passes with both.
`LinkNavigationTests.focusTakenAfterTheClick` and the `fo` cases in
`PageLinksTests` and `LinkNavigationTests.playerAndModalFlags` cover the
rule and the scan.

