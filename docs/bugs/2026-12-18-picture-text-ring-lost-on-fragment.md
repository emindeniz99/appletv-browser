# The ring on text in a picture goes when only the address's fragment changes

Status: fixed (77f505ed)

Found by reading the code on 2026-12-18, after the fix for the ring on an
element
([`2026-12-17-youtube-search-ring-lost-after-click.md`](2026-12-17-youtube-search-ring-lost-after-click.md)).
Not seen on the TV.

## What happened

With Text in Pictures on, the ring can sit on a label drawn in a picture
(a game's menu, a player's controls). A page that writes its place into
the fragment (`#level-2`) took that ring away and threw the reading out,
so the next arrow read the screen again (about a second). The ring on an
element stays through the same change since `f716e6b4`.

## Cause and fix

The drawn label's ring (`visionFocus`) and the reading
(`VisionText.Reading.shows`) compared whole addresses. Both now use the
ring's rule, `BrowserViewController.samePage`: the same address with the
fragment aside (`PopupGuard.sameAddress`). A new path or query is still
another page, and a scroll the fragment causes still ends the reading
through its offset check.

`VisionTextTests.reading` checks that a fragment-only change keeps the
reading and a new query does not.
