# A sponsor read that runs to the video's end closes the player with no Undo Skip

Status: fixed (21dcbb37)

Seen on the Apple TV (tvOS 27.2.1, 2026-12-22, main `70ccaf23` plus the
mute flag, device checklist 120), on a public YouTube video of 1120 s whose
SponsorBlock segment runs from 1105 to 1133 s: it was marked on a longer cut.

```text
20:08:14Z video SponsorBlock: skipped sponsor from 1105 s to 1133 s
20:08:14Z video Native player ended by the browser: playedToEnd
```

The skip seeks to the segment's end, which is the video's end or past it, so
the item has played to its end and the player closes in the same second. Undo
Skip and the "Skipped: Sponsor" badge are never seen, and a viewer who wanted
that part, or whose video was cut differently from the marked one, cannot get
it back without opening the player and seeking.

Not rare: many videos end on their sponsor read or on "like and subscribe".

The page's own player and YouTube embeds had the same fault (found in the
code, 2026-12-23). There the skip ended the video, the site's next video
started at once, and Undo Skip went with the video it belonged to.

## Cause

A skip sought to the segment's end. At the video's end that is the end of
playback, which closes the native player and tells a page to go on. And
nothing compared the video's length with the one the part was marked in.

## What others do

The SponsorBlock extension shows its skip notice over a page that stays, so
a viewer can unskip after the end, until YouTube's own countdown plays the
next video. Its ports report the other half: a skip to the exact end leaves
some players stuck, with no next video
([ReVanced #2817](https://github.com/ReVanced/revanced-patches/issues/2817),
[ReVanced Extended #547](https://github.com/inotia00/ReVanced_Extended/issues/547));
the reporter of the first asks for a skip that stops a fraction of a second
early. That is from their issue trackers and the extension's behaviour; no
code was read or taken.

| Choice | For | Against |
| --- | --- | --- |
| The video waits 1 s before its end for the notice (chosen) | Undo Skip can be seen and chosen; the next video still starts by itself | A still picture for up to 8 s in the native player, 6 s in the page; then the part's last second plays |
| Stop the skip some seconds before the end | No waiting | Plays the end of the part the viewer asked to skip, each time |
| Do not skip a part at the end | Simplest | Loses a common place for a sponsor read |
| Offer Undo after the next video has started | No waiting | Undo would have to load the last video again |

### How the native player can wait

Tried in the tvOS 27.2 simulator (2026-12-23), a skip to the end of a 30 s
video and Select 4 s later:

| How | Transport bar | What Select does |
| --- | --- | --- |
| Stay open after the end | Up, over Undo Skip | Plays the video again from 0:00 |
| Pause 1 s before the end | Up, over Undo Skip | Plays the last second |
| Play the last second at 0.01 times the speed (chosen) | Hidden | Undo Skip, which has the focus |

At that speed the speed menu still says 1×. AVFoundation should play no
sound so slowly; the simulator run did not check that.

## Fix

- The native player holds the picture 1 s before the end while Undo Skip
  shows (`holdEnd`). Undo plays the part; else the last second plays and the
  player closes. The stall watchdog and the held Select's 2× leave the held
  picture alone. In Picture in Picture, which shows no notice, nothing waits.
- The page's video stops 1 s before the end and plays on after the notice.
  A viewer in the toolbar, on the way to Undo Skip, is waited for.
- Parts marked in another cut are left out, in both players. The video above
  would have had none skipped: its part ends 13 s past the end, so its start
  may be as wrong as its end.
- Start Over's 12 s timer took any later Undo Skip away with it; it now
  removes only Start Over.

Tests: `PageSponsorSkipperTests` and `SponsorBlockTests.anotherCut` in
BrowserCore; `PlaybackHardening`'s
`testSponsorSegmentAtTheEndCanBeUndone`,
`testPlayerClosesAfterTheNoticeOfASkipToTheEnd`,
`testSponsorSegmentAtTheEndCanBeUndoneInThePagesPlayer` and
`testThePagesNextVideoStartsAfterASkipToTheEnd` (test pages 57 and 59 with
`?v=aqz-KE-bpKQ`).
