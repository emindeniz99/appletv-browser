# C22: say why a video stays with the site, play a stream address from the phone

Area: Video. Row C22 of the candidates table in
[`research/2026-11-08-comparison.md`](../../research/2026-11-08-comparison.md#candidates).

Done on 2026-12-18 with a toast for the reason and a card in the
phone's Media tab
([`2026-12-18-say-why-video-stays-play-stream-address.md`](../done/2026-12-18-say-why-video-stays-play-stream-address.md)).

## The choice (2026-12-18)

**Saying why.** A video stays with the site's player when it is
protected (EME), when its source is a `blob:` and the page loaded no
stream the browser caught, when it has no source yet, or, for a video
the viewer started, when it is under a minute long. Outside full screen
the viewer sees the site's player in the page and loses nothing. In the
page's own full screen they pressed for a full-screen video and got the
site's player with no word, and could not tell a protected film from a
page that had not loaded yet.

Options compared:

1. A toast, the browser's one-line message, when the page is full screen
   and the native player cannot take its video; the toast of Play
   Video's enlarged video names the reason on a line above "Playing in
   the page. Press Back to return."
2. A label over the page's full screen that stays while the video
   plays. It would sit over the site's own controls and subtitles for
   the whole film, to say something once.

Chosen: option 1. The reasons are one set for the whole app
(`VideoReason` in BrowserCore, its words in `VideoReason+Text.swift`):
Can't Play This Video's format and network messages come from the same
place as the new lines, and the existing "This video has no source the
player can open" and "This video plays only in its frame on the page"
are two of them. Of the starts that stay in the page only a short clip
gets a line: an ad, a preview, a small video and the page's own starts
are not the viewer's film.

**Play Stream Address.** An address copied from a site's network
inspector or a playlist file, for the TV's player.

Options compared:

1. A card in the phone's Media tab: a field and Play in the TV's Player.
   The address plays as if the page on screen had `<video src>` with it:
   the same Referer and cookie rules and Check Video Streams' loader
   (`startNativePlayback` with a chosen stream, which C20's chooser of
   captured streams can call too).
2. A second button on the Type tab's Open card, which opens an address
   as a page. Opening a stream as a page loads it in WebKit with no
   Referer and none of the page's cookies, so a hotlink-protected stream
   fails, and Open's field takes searches, which a stream never is.

Chosen: option 1. The phone keeps the button off until the field holds
an http or https address; the TV checks again as it checks a shared link
and answers `stream-invalid`.
