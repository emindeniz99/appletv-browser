# Play Video finds no video on the Internet Archive's film pages

Status: fixed (4d9602a1, 511b67b7)

On the Internet Archive (archive.org), a film plays inside the page, but
holding Play/Pause, or Play Video, gave "Play Video found no video on the
page" and the toast "No video on this page", so the film never reached the
native player. On a site set to Open the Native Player (When You Start a
Video), starting the film in the page did not open it either. Found on
2026-12-06 in the simulator (tvOS 27.2). The Internet Archive is one of a
new profile's starter favourites.

## What the page holds

Checked in the simulator (tvOS 27.2, a Debug build of `f68365fa`) on a
public-domain film, `https://archive.org/details/night-of-the-living-dead_1968`,
with the Web Inspector (`mise run inspect`):

- The document has no `<video>` and no frame. The player is a `<play-av>`
  element, a Lit web component, with an **open** shadow root. The shadow
  root holds JW Player's markup and its `<video class="jw-video">`, whose
  `src` is the film's MP4 on archive.org (`/serve/<item>/<file>.mp4`) from
  the start, before it plays.
- A `play` event on that video is not composed (`composed: false`): a
  capturing listener on the shadow root heard it, one on the document did
  not.
- After the film started, resource timing listed its MP4 load with the
  initiator type `video`.

## The cause

Every place the browser looks for the page's videos asked the document,
which does not look into shadow roots:

- Play Video and a held Play/Pause (`__wbVideo.pick`) gathered
  `document.querySelectorAll('video')` in each same-origin frame, so the
  page had no video. The stream capture had nothing either: it reads
  `fetch` and XHR loads and the `src` of videos the document's
  `MutationObserver` sees, and this video's `src` is set inside the shadow
  root and loaded by the media element.
- When You Start a Video listened for `play` and `playing` on the
  document. Media events are not composed, so a start inside a shadow root
  never reached it.
- The video's id lookup (`byId`, for pause, describe and the hand-back),
  the full-screen request's video (`PageFunctions.fullscreenVideo`), a
  Select's video (`selectedVideo`), the ad-name walk and the play-control
  walk stopped at a shadow root too.

A second cause showed once the start was heard: JW Player's `play` came
at the click, before the film knew its length, so the browser waited for
its `playing` (a short `play` may be a pre-roll), and the `playing` came
past the 5 s a start counts after the browser's click: 21 s after it in
the measured run, while the film's address redirected to a download
host. The film stayed in the page.

## The fix

The video bridge, in the browser's own world, walks the shadow roots a
page made (`PageFunctions.shadowRoots`, `deepVideos`) wherever it looked
for videos, and steps from a shadow root to its host when it walks up
(`composedParent`). In that world WebKit on tvOS 27 also reads closed
shadow roots (`allowAccessingClosedShadowRoots`), so closed ones are
reached there; on tvOS 26 only open ones are. For the starts, each shadow
root found at `DOMContentLoaded`, at `load` and after each click (at once,
after the click's handlers, and 0.3, 1 and 3 s later) gets the same `play` and `playing` listeners as
the document. Nothing is added to the page's world. A `play` let through
while the video did not know its length now waits up to 30 s for that
video's `playing` (`AwaitedStart`), while the click is the last and
unused one. The comparison of the
ways to do it is in [`engine.md`](../engine.md#video).

## Checked

In the simulator (tvOS 27.2, private tabs, Debug builds of `4d9602a1`
for Play Video and of `511b67b7` for the start) on the same film: the toolbar offered Play Video, which opened the film
in the native player (first picture after 7 s: its address redirects to
a download host); after Menu the page's video was paused at the player's
time (13.5 s). With When You Start a Video set to Open the Native Player,
a click on JW Player's play icon started the film in the page, and its
`playing` opened it in the native player 21 s after the click; after
Menu the page's video was paused at 50.6 s. The hand-back ladder logged
"did not come back after 3 reloads" after the first Play Video, when the
page's own copy had never loaded; that was not looked into.
