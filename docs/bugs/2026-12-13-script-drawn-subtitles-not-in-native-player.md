# A film site's subtitles do not reach the native player

Status: fixed (8686e6e4, ed17b25c)

On 2026-12-13 the owner watched a film in the native player from a film
site's embedded player (a frame on `player.example`, the same site as
[`2026-12-13-segment-mirror-rate-limited.md`](2026-12-13-segment-mirror-rate-limited.md))
and saw no subtitles. The film has Turkish subtitles: Safari on an iPhone
shows them in its own full-screen player.

## Where the subtitles are

Not in the stream. The master playlist has one audio
rendition (`EXT-X-MEDIA:TYPE=AUDIO`) and two video variants, and no
`TYPE=SUBTITLES` line. It is the same with the Desktop agent and the
iPhone agent. The three playlists the loader fetched after the master are
the audio playlist and the two variants.

The subtitles are WebVTT files on the frame's own host
(a tokenised address, `text/vtt`, no redirect), two of them (Turkish and
English), listed in a configuration object the frame's script reads. The
player script fetches the chosen one with `fetch()` and draws the cues
itself, in an element over the video. The video gets no `<track>` and no
cues: its only text track is an empty `captions` track with no label.

The script adds a `<track kind="subtitles">` with the file's address only
when three things hold:

1. the agent is an iPhone, iPad or iPod, or `navigator.platform` is
   `MacIntel` with more than one touch point;
2. `document.fullscreenEnabled` and `document.webkitFullscreenEnabled` are
   both false;
3. the video has `webkitEnterFullscreen`.

The track is `hidden` and turns `showing` on `webkitbeginfullscreen`. On
an iPhone all three hold, since iPhone Safari has no element full screen,
so Safari's player gets the track. In this browser the first and third
hold (`MacIntel`, 5 touch points), and the second never does: element full
screen has been on since v0.1.0 (`isElementFullscreenEnabled`, and before
that the stand-in that answered `fullscreenEnabled` true). The iPhone
agent (This Site > Request Desktop Website off) changes the agent and the
platform, not full screen, so it gets no track either.

## Not a regression

Measured in the simulator (tvOS 27.2, Debug builds, private tab,
`-WBMediaAddressLog YES`) on the same film, the same evening:

| Build | Master | Page tracks | Native player |
| --- | --- | --- | --- |
| v0.5.1 (7f114b0b) | no subtitle rendition | empty `captions` only | no subtitles, no Subtitles menu |
| main (48ac7123) | the same | the same | the same |
| main, iPhone agent | the same master | the same | not tried: nothing to collect |

The subtitle file is never requested by the loader or the subtitle
fetch in either build, so the loader changes of 2026-12-13 (the root
playlist fetched once, the segment-host failover, the redirect header
drop, `Accept-Encoding: identity`) do not touch it. The playlist rewrite
keeps a subtitle rendition and its address
(`PlaylistRewriteTests.master`), and a stream's subtitle playlist loads
through the loader (`PlaybackHardening.testStreamSubtitlesLoadThroughTheBrowser`).

If the owner saw subtitles from this site in the native player before, the
site's player script must have exposed them then (a `<track>`, cues, or a
subtitle rendition). The script served on 2026-12-13 does not, to any
build of this browser.

## The fix

The second option below, for every site: Full Screen Like an iPhone
(Settings > General, on by default; This Site turns it off per site)
answers `fullscreenEnabled` and `webkitFullscreenEnabled` false in the
page's world. The browser also fires `webkitbeginfullscreen` when the
native player opens for the page's video and `webkitendfullscreen` when
it closes, so the track the page shows on begin is the one the player
starts with ([`engine.md`](../engine.md#video), "Full Screen Like an
iPhone"). The end event goes to the video's shadow root: dispatched at
the video, WebKit's media element treats it as an exit from video full
screen, and the video stops drawing (dbf03728).

Measured on the probe's test page first (`/iphone-subtitles`, simulator,
tvOS 27.2): the page added its track, and the player started on Türkçe
without the Subtitles menu.

On the Apple TV the first build was not enough: the owner opened the film
with Play Video, which asked only the main frame. The player lives in a
frame from another site, so Play Video played the stream that frame had
loaded, with no tracks, and the only subtitle choice was the system's
CC. ed17b25c makes Play Video ask the frames that reported media.

The player script's rule, read from the frame on 2026-12-13, has one more
condition than the three above: it adds the `<track>` only once its own
play button has started the film, and only while its own subtitle choice
is on. That choice starts on Turkish for a film in its original language
and on the forced Turkish subtitles alone for a dubbed one. Its empty,
label-less `captions` track stays `showing` throughout and holds no
cues.

On the TV (ed17b25c, the owner's normal tab): the site's play button
opened the native player (When You Start a Video), the player showed the
Turkish lines, and after three skips forward each line showed inside its
cue's time in the file (15:53.87 to 15:55.22 at 15:54; 15:56.91 to
15:58.70 at 15:57).

What it costs: a page that checks `fullscreenEnabled` before offering its
own full-screen button (a game, a slide show) hides it or does nothing,
until the site is set to Off. Video players measured were not hurt.

## What would fix it

The options as they stood before the fix.

- **Offer subtitle files the page's script fetched.** A page-world hook on
  `fetch` and `XMLHttpRequest` notes responses that are WebVTT (the
  `text/vtt` type, or a body starting with `WEBVTT`), and Play Video
  offers them as tracks, fetched again with the frame's Referer like any
  `<track>` file. Works for any player that draws its own subtitles from
  a file. The label is unknown (the language can be guessed from the
  text), and only files the page fetched before Play Video are seen.
  Resource timing cannot replace the hook: WebKit gives no content type
  for an entry.
  **Built on 2026-12-16** as well, for players that never add a
  `<track>`: the hook looks at the bodies the page's script reads
  (`text()`, `arrayBuffer()`, an XHR's `responseText` and `response`), so
  it needs neither type nor extension, and SubRip counts too. The files
  are offered only when the video has no subtitle track of its own, so
  with Full Screen Like an iPhone on, this film site's player shows its
  own `<track>` once and the fetched copy stays out. It also covers the
  setting turned off for the site. See [engine.md](../engine.md#video),
  Subtitle files the page fetched.
- **Answer `fullscreenEnabled` false on this site.** The script then adds
  its `<track>` as on an iPhone, and Play Video reads its cues. A
  per-site switch; the page's full-screen button then takes the
  `webkitEnterFullscreen` path, which opens the native player already.
  Site-specific by nature.
- **Watch the page's drawn subtitles.** Not considered further: it would
  read text off the page every frame.
