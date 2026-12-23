# A film with only unplayable subtitles stands still before its end

Status: fixed (ab215352)

Found by the review of 2026-12-23 (its M1), by reading and in AVPlayer on
the Mac. In 0.9.0.

A DASH film whose only subtitles are TTML or WebVTT inside MP4 plays, and
a line says for 8 s that they cannot be shown. One second before the
film's end the picture stood still, for about a minute and a half, and then
the player closed. Menu closed it before that. Any such film did it,
sponsored or not, a common kind on film sites.

## Cause

The end of a video waits while Undo Skip shows, by playing its last second
at 0.01 times the speed
([bug](2026-12-22-sponsor-skip-to-the-end-has-no-undo.md)). "Undo Skip
shows" was read from a task, `sponsorNoticeTask != nil`. The line about the
subtitles used the same task, and did not set it back to nil when it went.
So the end was held for a notice that had never been there, and nothing was
left to let it go. The stall watchdog looks away from a held end on
purpose.

## Fix

One owner for what the player says over the picture, `PlayerNotices` in
BrowserCore, with Undo Skip and a line as two things of their own:

- Only Undo Skip can hold the end. A line has a text and a time, and there
  is no way from it to the hold, so a third kind of line cannot hold it
  either.
- Each keeps its own time. Before, a line that came during Undo Skip
  cancelled the task that took Undo Skip away and let the end go.
- A hold lasts at most 10 s, whatever became of the notice, which shows for
  8. The watchdog asks every second, apart from the notices' own timer, and
  it never leaves the player at the hold's speed without a hold.

The page's own player was read for the same fault. Its hold belongs to the
skip itself (`PageSponsorSkipper.isHolding`), no other notice reaches it, and
it waits longer than 6 s only while the viewer is in the toolbar or a menu.

## Tests

`PlayerNoticesTests` in BrowserCore, and `PlaybackHardening`'s
`testAFilmWithSubtitlesThatCannotShowEnds`, which plays test page
`/dash?kind=ttml` to its end.
