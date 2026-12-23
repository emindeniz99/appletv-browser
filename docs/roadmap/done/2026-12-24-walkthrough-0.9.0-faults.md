# What the 0.9.0 walkthrough found broken in use

The [walkthrough of 0.9.0](../../research/2026-12-23-walkthrough-0.9.0.md)
listed what a viewer met. These are the faults in what the app does; its texts
and the Settings lists went to another branch. Each was seen again before its
fix, and the bug files have the detail.

| A viewer now | More of the same class, fixed with it |
| --- | --- |
| [Plays a DASH film again after its end](../../bugs/2026-12-23-dash-film-ends-at-once-when-played-again.md) | Every video only the native player can open |
| [Finds a page without a title under its host](../../bugs/2026-12-23-untitled-page-keeps-the-last-pages-title.md), in the sidebar and in History | A typed address on its way went by the old page's name, and its pill took the old site's colour |
| [Reads Leave This Site on its button](../../bugs/2026-12-23-leave-this-site-button-has-no-label.md) | A long search, and a private tab's note in the longer languages |
| [Sees the page's own "N blocked"](../../bugs/2026-12-23-blocked-count-carries-to-a-typed-address.md) | A reload added to the count |
| [Can press the zoom level twice](../../bugs/2026-12-23-zoom-reset-moves-focus-to-the-feed-row.md), and reads "This Site" under it | The menu opened on the feed's row after the last zoom step |
| [Is at the match when the find bar closes](../../bugs/2026-12-24-find-closes-away-from-its-match.md) | The phone's Back, and Find over a PDF |
| [Has the whole page menu on the screen](../../bugs/2026-12-24-page-menu-runs-past-the-safe-area.md) | Every row a page can offer, and Read Aloud |
| [Sees Collapse All dimmed with nothing open](../../bugs/2026-12-24-collapse-all-offered-with-nothing-open.md) | |
| [Plays and pauses a video that runs past the screen](../../bugs/2026-12-24-select-misses-a-videos-play-button.md) with Select | A site's own player with its button in the middle |

## Left for the owner

**Select on a DASH video in the page.** The page cannot play it, so WebKit
draws a crossed-out play sign, and nothing says that Play Video in the toolbar
can. Two ways:

- *Open the native player* when Select lands on a video whose own load failed
  and whose address the native player takes. The browser already opens it at
  Select where a site's videos are set to the native player. Recommended: the
  viewer asked for the film, and nothing is left to explain.
- *A toast* that names Play Video. It is smaller, but it answers a press with
  an instruction, and needs its text in 12 languages.

## Not on the Apple TV

All of it was seen in the tvOS 27.2 simulator only.
