# Code rotation on screen

Code rotation on screen (branch `feat/remote-code-rotation`, owner's
request of 2026-11-08: a photo of the QR code on an idle screen must
stop working; [`remote.md`](../../remote.md#the-one-time-code), `0d1049c`):
the code on the Phone Remote screen changes every minute, silently (no
countdown, owner's choice), and the code it replaced still pairs one
phone for 15 s, for a camera that was reading it. Both are single named
constants in `CodeSchedule`, which the app drives with its state tick.
The one-time rule, the two minutes after the screen closes, and Remove
and Forget All replacing the code are unchanged.
- Unit tests for the schedule with the times passed in, and for the
  grace in `RemoteKeys` and the server (128 BrowserRemote tests, 880 in
  the package); the paired-phones UI test waits for a real rotation on
  screen and checks the old code pairs at once and not 17 s later;
  `scripts/remote/e2e.mts` 61/61 and `e2e-secure.mts` 20/20 in the
  simulator; the Release build for tvOS builds. Not checked on the
  Apple TV.
