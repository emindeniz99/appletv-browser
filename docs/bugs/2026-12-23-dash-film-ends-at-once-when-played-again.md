# A DASH film that has ended cannot be played again: the player opens and closes

Status: fixed (19668bbc)

Found on 2026-12-23 in the
[0.9.0 walkthrough](../research/2026-12-23-walkthrough-0.9.0.md), tvOS 27.2
simulator, Debug build of main `3bf48350`. Three of three tries.

## What happened

On test page 58 (`/dash?kind=webvtt`), Play Video plays the film to its end
at 30 s, and the player closes. Choosing Play Video again opens the player
and closes it within the same second:

```text
19:50:16Z video Native player asked (userRequest)
19:50:16Z video Native player: first picture after 77 ms, loaded through the browser
19:50:16Z video Native player ended by the browser: playedToEnd
```

On screen the page only flickers. Nothing says why. Reload, then Play Video,
plays the film from its start (one of one).

An ordinary MP4 on page 57 starts over from 0:00 after its end, as it
should (one of one).

## Cause

`PageVideo.startTime` starts an ended video over only when the page's own
video says how long it is (`if let duration, time >= duration - 1`). WebKit
cannot open a DASH manifest, so that element has no duration. The hand-back
leaves the film's last position on it, and the next Play Video starts there.
The log agrees that the element never loads: "the page's video did not come
back after 3 reloads".

Any other video the page's element cannot open, but the native player can,
goes the same way.

A film left in the middle is not affected: left at about 13 s, it started
there again (one of one).

## Fix

The native player knows how long the film is. The hand-back now tells the
video bridge (`PageVideo.lengths`), which gives it as the video's length for
as long as the element has none of its own and has the same source. So the
rule in `startTime` holds, for every video only the native player can open.

Handing back 0 for a film that ended was the smaller change. It was left
because a video the page has not loaded yet (`preload="none"`) looks the
same at that moment: it would show its first picture and never say `ended`,
which sites use to go on to the next film.

## Tests

- `PageVideoTests.lengthFromThePlayer` (BrowserCore): the length is kept for
  its source only, and the element's own always wins.
- `PlaybackHardening.testADashFilmPlaysAgainAfterItsEnd`, with the manifest
  in the video's `src` and in a `<source>`: played again at once and after
  the hand-back's last try, and after being left in the middle.
