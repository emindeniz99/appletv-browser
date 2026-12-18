# C20: a "video started" prompt and stream chooser

Area: Video. Row C20 of the candidates table in
[`research/2026-11-08-comparison.md`](../../research/2026-11-08-comparison.md#candidates).

Done on 2026-12-18 as Video Streams, a chooser of the page's streams, in
the page menu and the native player's transport bar
([`2026-12-18-video-streams.md`](../done/2026-12-18-video-streams.md)).
The "a video started" prompt half is dropped.

## The choice (2026-12-18)

**The prompt.** When You Start a Video (2026-11-15) already opens the
native player by itself on a site set to do so, and keeps a pre-roll in
the page until the film starts. A prompt on each start would ask what
that setting answers once per site.

**The chooser from the page.** Options compared:

1. A row in the page menu, with what the page offers above Zoom (Skip
   Intro, a stopped redirect): Video Streams, shown while the page loaded
   two streams the player can open. It opens a system sheet.
2. Play Video asks: the toolbar's Play Video opens the sheet instead of
   the player when the page loaded two streams or more.
3. A toolbar control of its own.

Chosen: option 1. Option 2 adds a press and up to 4 s of reading to every
Play Video on such a page, the many where the browser's pick is already
right included, and Select's instant open (When You Start a Video) could
not ask at all. Option 3 breaks the toolbar's fixed places (DESIGN.md,
The toolbar). The page menu's offers come and go with the page already,
and the phone's screen list reaches them.

**The chooser in the player.** Options compared:

1. A Video Streams button in AVKit's transport bar that opens the same
   sheet over the player.
2. An AVKit menu, as Subtitles is, with one item per stream.

Chosen: option 1. A menu has to be built before it opens, so every
player opening would read every stream the page loaded, a request each,
on sites that count their addresses. AVKit also shows no line under a
menu item (seen with Subtitle Delay), so the item's title would carry
the length, size and host anyway. The button reads them only when
pressed, and one sheet serves the page and the player.

**The phone's Media tab.** Not built. The phone reaches Video Streams
through its screen list: the page menu's row, and the sheet's buttons,
which a phone presses as it presses any system sheet's (outside a
private tab, where the rows are the page's words). A Media tab card
would need a new message carrying the rows to the phone; the C22 card
there takes an address the viewer already has, another job.

**What a row shows.** The length, the picture size when the stream names
it (a master playlist's largest variant, a file's track), the host
without the path or query (C48: addresses carry tokens), and Playing
now. The order and the cut follow the native-player-instant rules: live
first, then longest first, and a clip of a minute or less left out
unless it plays now. A master playlist and its variants and audio count
as one film by host and length.
