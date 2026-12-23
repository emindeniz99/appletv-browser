# "N blocked" keeps the last site's count after a typed address

Status: open

Found on 2026-12-23 in the
[0.9.0 walkthrough](../research/2026-12-23-walkthrough-0.9.0.md), tvOS 27.2
simulator, Debug build of main `3bf48350`. Two of two tries.

## What happened

The page menu's Block Ads on This Site row says how many loads were blocked.
After an address was typed on the search screen, the row on the new site
started from the old site's number:

- From a Wikipedia article to the test server's `/small-targets`: "3
  blocked". The article had read "1 blocked" two reloads earlier.
- From Lichess ("1 blocked") to the test server's `/heavy`: "1 blocked".

Both test pages load nothing from another host. Opened first in a launch,
the test server's pages read "0 blocked".

## Cause (read in the code)

The count starts again in the navigation check, when
`url?.host != target.host`. For the browser's own load, `BrowserTab.load`
has already set the tab's address to the new page, so the two hosts are
equal and nothing is reset. A link followed on a page still has the old
address there, so it should reset; that was not tried.
