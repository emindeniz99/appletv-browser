# One-time pairing code

One-time pairing code (branch `feat/remote-one-time-code`, owner's
request of 2026-11-08: "the pairing code should always change";
[`remote.md`](../../remote.md#the-one-time-code), `a52b4c7`):
- A phone's enrolment uses the code up: the TV makes a new one and the
  Phone Remote screen shows it at once. A second phone with the old code
  (a photo of the QR code) gets 4410 and reads "This code was already
  used. Scan the code on the TV again."; the last 8 used codes are
  remembered in memory to tell them apart. Remove and Forget All Phones
  still replace the code.
- Lifetime: the code lives in memory only (new at every launch; the old
  Keychain item is deleted) and is replaced two minutes after the Phone
  Remote screen closes. It does not change while on screen.
- A refused secure session (4401, 4410, 4429) now also closes its QUIC
  connection two seconds later, so it does not hold one of the four
  places for the 60 s idle timeout.
- 119 BrowserRemote tests (842 in the package); the paired-phones UI
  test now reads each code off the Phone Remote screen (a screenshot and
  a QR detector), so the second phone needs the new code and the old one
  is refused; `scripts/remote/e2e.mts` 61/61 and `e2e-secure.mts` 20/20
  in the simulator (it reads the new code off a simulator screenshot
  with `scripts/remote/qr-read.swift`). Not checked on the Apple TV; the
  two-minute expiry is tested through the server's replacement, not by
  waiting in the app.
