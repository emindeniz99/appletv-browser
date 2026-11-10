# The phone's seek lands on the key frame before

Status: fixed (8020a87)

Found by the subtitle file check (`e2e-subtitles.mts`, 2026-11-10, tvOS
27.2 simulator): a `{"t":"media","op":"seek","to":10.3}` from the phone to
the native player left it at 8.33 s, four times in a row. `PhoneRemote.seek`
calls `AVPlayer.seek(to:)` with the default tolerance, which lets AVFoundation
stop at the nearest earlier key frame; the test video has one every 250
frames (8.33 s at 30 fps). The phone's seek bar, and its back and forward
10 s, can so land seconds short of where the finger let go on a video with
sparse key frames. The TV's own transport bar is not affected.

The fix is probably `seek(to:toleranceBefore:toleranceAfter:)` with a
small tolerance (the player's resume already seeks with `.zero`), at the
cost of a slower seek on a stream. Not changed in the subtitle branch: it
is the media controls' behaviour, outside that task. The subtitle check
reads the cue for the second the player reports instead of the one it
asked for.

**Fixed** (`8020a87`): `PhoneRemote.seek` seeks with `toleranceBefore` and
`toleranceAfter` `.zero`, as the player's resume does, so the seek bar and
back and forward 10 s land where they asked. `e2e-subtitles.mts` now
checks it: paused right after a seek to 10.3 s, the player must be within
0.1 s before to 1 s after it ("a seek from the phone lands where it asked,
not on the key frame before"); before the fix it reported 8.33 s. The cost
on a stream with sparse key frames, a slower seek, was not measured; a
seek from the phone on a long HLS video on the TV would show it.
