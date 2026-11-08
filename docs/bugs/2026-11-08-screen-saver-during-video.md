# The screen saver came on while a page video played

Status: fixed (a773605)

On the owner's TV a page's video was playing when tvOS showed the screen
saver. The diagnostics log around it read `Page media stopped after pause
(WebKit: playing)`, then `Page media playing after volumechange`, back
and forth: the page's own player sent `pause` and `playing` reports while
WebKit said the media played the whole time.

Cause: the screen-awake flag and the audio session followed the page's
reports, and WebKit's state only overruled them when it said "none" or
"suspended" (`PageMediaSession.confirmed`). Each flapped `pause` let the
idle timer run. tvOS counts idle time from the last press, not from the
moment the flag goes off, so during a film watched without touching the
remote one flap was enough for the screen saver (the last part is
inferred, not measured).

Fixed in the commit that adds `PageMediaSession.verdict`: WebKit's
"playing" keeps the screen awake and the audio session active whatever
the reports say (unless what plays by the reports is only muted loops);
only WebKit's "none" or "suspended", or its "paused" (or no answer) with
reports saying nothing plays for 5 s, let the screen sleep. The app asks
WebKit again when that grace runs out, since WebKit does not say when its
state changes. Test `flappingReportWhileWebKitPlays` flaps a report every
10 s for 10 minutes and checks the screen is never released; with the
old rule the first `pause` released it (worked out from the old
`confirmed`, which returned the reports unchanged for "playing"; the old
code was not run against the new test).
