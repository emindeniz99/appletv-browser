# The film site's source A stays at 00:00 in the page on the TV

Status: open

On the Apple TV (private tab, build `9f8e6b0`), a click on source A's
player (JW Player in a frame from `embed.example`) started playback: the
frame probe logged `video ev=play` and `ev=playing` at `ready=4`, then the
app logged `Page media playing (WebKit: playing)` and, in the same second,
`Page media stopped (WebKit: playing)`, then `ev=suspend` with the network
idle. JW showed 00:00 and did not move; a second click did the same. Play
Video plays source A in the native player, and source B plays in the page.

What the log says: WebKit still called the page's media playing, so the
"stopped" came from the page's own report: a `pause` (or the element
muted, or `emptied`) right after `playing`. The probe did not log `pause`
then, and the app's line did not say which report it was.

What is different about source A: its video is loaded before Play
(`readyState` 4 and a `stalled` before the click), so WebKit starts the
sound at once; source B starts loading on Play (`readyState` 0). The app
activated its own non-mixable `.playback` audio session on the "playing"
report, within milliseconds of WebKit activating the session it plays
under in its GPU process. A non-mixable activation interrupts another
non-mixable session, and WebKit pauses its media on an interruption.
Source B's sound only starts a second later, after the app's activation.
That would explain a pause that only the TV shows: the simulator's audio
sessions never interrupt each other (its log had no interruption at all).
It is the likely cause, not a proven one.

Ruled out in the simulator (`WebBrowser-Testbed-BG`, Debug, the same
lists): blocking (no rule in the six built lists blocks the playlist or
the `.jpg` segments: the one `.mp4` rule for the site's frames is
first-party only, and the segment hosts are third parties); the click
(it reaches JW, as on the TV); the app's autoplay rule, menu suspension
and page full screen (each would have logged). Source A plays in the page
in the simulator, before and after the change.

Changed (branch `fix/open-bugs`): the app's audio session mixes with
others, so it cannot interrupt WebKit's; interruptions of the app's own
session are logged; the "Page media" line names the report behind it
(`Page media stopped after pause (WebKit: playing)`); the frame probe also
logs `pause`, `ended` and `volumechange`, with the time and whether the
element is muted. Open until the TV shows source A playing in the page;
if it still stops, those lines say what stopped it.
