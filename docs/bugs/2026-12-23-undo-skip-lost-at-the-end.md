# Undo Skip at the video's end is sometimes lost in the native player

Status: fixed (54237a10)

Found by the full check of 2026-12-23 (Release, simulator, main `1d56e5f9`):
`testSponsorSegmentAtTheEndCanBeUndone` failed with "Undo Skip did not come
in time". It had passed in the runs before. No release has it: the wait at
the end ([bug](2026-12-22-sponsor-skip-to-the-end-has-no-undo.md)) came after
0.8.0.

After a skip that reaches the video's end, the player should nearly stand
still for the 8 seconds of the notice. In this run the last second played at
full speed, and Select on Undo Skip did nothing.

## Cause

The system's log of that run, with the skip from 24 to 29 s of a 30 s video:

```text
17:56:06.397 wants to seekToTime 29.000
17:56:06.422 Rate changed to: 0.010000
17:56:06.430 Rate changed to: 1.000000
17:56:06.432 Main player rate changed. rate = 0.000000, item currentTime = 24.007120
17:56:06.447 Main player rate changed. rate = 0.000000, item currentTime = 29.000000
17:56:07.813 Triggering stopAtEnd at 30.000
```

While the end is held, a time well before it means that the viewer moved the
video back, and the hold ends. AVPlayer can report its time once more before
the skip's own seek has landed. That old time, 24.0 s, was taken for the
viewer's move 8 ms after the hold began. The page's player has ignored such
times from the start (`PageSponsorSkipper.isMoving`); the native one did not.

The same late time also counted as a seek into the segment, so a viewer who
went back before it would have had it played instead of skipped.

## Fix

Between a skip's seek and its landing the player's times are ignored
(`SponsorSkipper.moving()` and `moved()`), so they neither end the hold nor
mark the segment as chosen.

The package test `lateOldTime` replays the order of that log and fails
without the guard. The end tests of `PlaybackHardening` pass, and the one
that failed passed 20 times in a row (Release, simulator). Before the fix it
had failed once in about half a dozen runs, so the 20 are strong evidence,
not proof. Not checked on the Apple TV: device checklist 122g covers it.
