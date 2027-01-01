# Select on a DASH video crosses out its play sign, and nothing says that Play Video plays it

Status: fixed (9bad2751)

Found on 2026-12-23 in the
[0.9.0 walkthrough](../research/2026-12-23-walkthrough-0.9.0.md), on test
page 58.

## Cause

WebKit cannot play a DASH manifest. A page that names one in `<video src>` or
in a `<source>` gets WebKit's controls with a crossed-out play sign. Play Video
in the toolbar plays the film, since the browser turns the manifest into HLS.

## Fix

Select opens the native player. The page gets the click first, and 1.5 s to act
on it. The player opens only when the video's address is still the manifest and
nothing is loaded in it (`NativeOnPlay.opensAfterSelect`). A film the browser
cannot convert either says why, as with Play Video.

A page that plays DASH itself is left alone. Its script has by then given the
video a `blob:` address or a stream, or has fetched the manifest.

| | Native player | Toast that names Play Video |
| --- | --- | --- |
| The viewer | watches the film | has to find the toolbar |
| When to act | after the click, by the same check | the same |
| New text | none | one, in twelve languages |

Opening the player before the page gets the click would be less code still. It
was left out, because a page may load its DASH player only when its video is
asked to play.

## Limits

- A page that needs longer than 1.5 s after Select to load its own DASH player,
  and names the manifest in its `<video>`, gets the native player over it.
- A video in a frame from another site is not looked at. Play Video plays it.
- The manifest's address has to end in `.mpd`.

## Tests

- `VideoStartTests` (BrowserCore): `dashLeftByThePage` and `dashThePagePlays`.
- `PlaybackHardening/testSelectOnADashVideoThePageCannotPlay`, which failed on
  the old app, and `testSelectLeavesAPagesOwnDashPlayerAlone`.
