# C18: Siri skip and seek for page media

Area: Video. Row C18 of the candidates table in
[`research/2026-11-08-comparison.md`](../../research/2026-11-08-comparison.md#candidates).

Done on 2026-11-16 in the simulator, the TV check open
([`2026-11-16-siri-seek-page.md`](../done/2026-11-16-siri-seek-page.md)).
Not through the app's own `MPRemoteCommandCenter`, as the row suggested:
the commands go to WebKit's Now Playing player, and the browser answers
them with media session handlers that seek by `MediaSeek.target`.
