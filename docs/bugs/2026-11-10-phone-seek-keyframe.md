# The phone's seek lands on the key frame before

Status: open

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
