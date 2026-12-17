# After Select on YouTube's search box the ring is gone, and two more Selects reach the prompt

Status: open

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
