# A sponsor read that runs to the video's end closes the player with no Undo Skip

Status: open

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

Ideas, for whoever fixes it: stop the skip a few seconds before the end so
the notice shows over the last picture, or keep the player open for the
notice's 8 s before it closes. SponsorBlock's answer also carries the marked
video's length (`videoDuration`, 0 when unknown), which could drop segments
of another cut; here it was 0.
