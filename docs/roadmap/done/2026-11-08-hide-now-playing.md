# Hide what plays from other devices

Hide What's Playing from Other Devices (owner, 2026-11-08, branch
`feat/hide-now-playing`): per profile, on by default for a profile with a
PIN. Page media publishes the app's name only (the Media Session API off,
a neutral `title` on every media element), the native player publishes the
app's name with no site or image, and the app's Now Playing trial
publishes nothing ([`privacy.md`](../../privacy.md)). Verified in the
simulator from `mediaremoted`'s log with `scripts/sim/now-playing.py`, both
ways, for page media and the native player
([`testing.md`](../../testing.md#now-playing)). Not yet on the Apple TV
or a household iPhone; what still shows (playing or not, the time, the
app's name, remote play and pause) is listed in `privacy.md`.
