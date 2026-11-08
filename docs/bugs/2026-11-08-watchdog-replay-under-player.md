# A page's watchdog replayed its video under the native player

Status: fixed (6ee2f0a)

Found in the comparison with other TV browsers
([`research/2026-11-08-comparison.md`](../research/2026-11-08-comparison.md),
C10): a Nebula fork's author measured players with a resume watchdog that
restarted the page's video within a second of the pause, so it played and
decoded alongside the native player, with the sound doubled and stutter on
1 GB Apple TVs.

Cause: opening the native player only paused the page's video (a script's
`pause()`, or WebKit's pause-all for a video in another origin's frame).
Nothing stopped the page from calling `play()` again. Reproduced by
`PlayerAndSignIn.testWatchdogStaysPausedUnderTheNativePlayer` on `/watchdog`,
whose script plays the video 300 ms after any pause: before the fix the
page reported `paused=false` with its time running under the player.

Fixed in the commit that adds `MediaSuspension.nativePlayer`: after the
pause, the page's media is suspended (`setAllMediaPlaybackSuspended`, as
for the menu) until the player closes, Picture in Picture included, and
the suspension ends just before the page's video is moved to the player's
position. The test now finds the video paused with its time still under
the player, and at the player's position after Menu. Keep Playing is not
affected ([`engine.md`](../engine.md#page-media)).
