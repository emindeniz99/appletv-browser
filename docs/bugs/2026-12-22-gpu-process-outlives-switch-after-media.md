# After a page played media, WebKit's GPU process outlives the profile switch

Status: open

Found on the Apple TV (4K 2nd generation, tvOS 27.2.1) with device checklist
item 80 on 2026-12-22, main `70ccaf23` plus the mute flag (`-WBMuteMedia
YES`). A profile switch waits up to 5 s for WebKit's GPU process of the old
profile to end, so what the old profile's pages compiled cannot be timed by
the next one
([`2026-12-01-profile-switch-old-audio.md`](2026-12-01-profile-switch-old-audio.md),
Fixed). On the TV it does not end once a page has played media:

| In Guest, before the switch | GPU process | The same program in the next profile |
|---|---|---|
| `/shader-cache` only | ended within 77 ms | 71 ms (72 ms the first time) |
| `/shader-cache`, then `/audio?autoplay=1` | still ran after 5.0 s | 4 ms (108 ms the first time) |
| the same, `&session=1` | still ran after 5.0 s | 4 ms (188 ms the first time) |
| the same as row 2, watched from the Mac | same process, 45 s after the switch | not opened |

Three switches out of three with media, none of one without. The log says so
each time, as it was built to:

```text
WebKit's GPU process still ran 5.0 seconds after the old profile's pages; its folder was removed, and what it compiled stays in its memory until it ends
```

What follows from it: a site open in the next profile can tell by timing that
the old profile drew the same WebGL program, Guest and private pages
included. Nothing else of the old profile was seen: `Old profile's tabs: 0 of
3 web views still in memory 2 s later`, and the audio stopped under the
picker and did not move again.

The simulator does not show it: `ClosedPagesTests` passes there with an end
within about 60 ms, but its timing test opens no media. Not known:

- What keeps the process. An audio session or a Now Playing client held in it
  is the first guess; nothing measured says so.
- Whether it ends later than 45 s, and whether an unmuted launch differs. The
  page mute was on in every run.
- Whether a video handed to the native player does the same.

Next: play audio in the simulator before the switch in
`testGuestLeavesNothingBehindAfterASwitch`; if it passes there, the TV is the
only place to try a fix (ending the media elements and the audio session
before the pages close, or ending the GPU process itself).
