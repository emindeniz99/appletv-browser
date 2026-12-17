# A typed pairing code a new user can finish typing (C59)

From the new-user walkthrough of 2026-12-17, finding 4: reading the typed
code, opening the TV's address on the phone and typing the code took a
little over a minute, and the TV refused the code. It was made from the QR
code's secret and changed with it every minute.

- The typed code has its own secret (`RemoteKeys.typedCode`) and schedule
  (`CodeSchedule(.typed)`): 3 minutes on screen, then 2 minutes of grace
  for the code it replaced. Read at any moment, it pairs for at least 2
  minutes. The QR code keeps its minute.
- It stays one-time, the guess limits are unchanged, and a right code
  still only asks "Allow a new phone?" on the TV. Remove and Forget All
  replace both codes.
- Under the code, Pair a Phone says where to type it: "No camera? Open
  http://<host>:<port> in your phone's browser and type the code."
- Security: a typed code pairs for up to 5 minutes instead of about 3, so
  the TV-wide budget allows 120 guesses in its life instead of 80
  ([`remote.md`](../../remote.md#the-typed-code), Threat model).

The approaches compared, and why the others lost, are in
[`c59-typed-pairing-code-for-new-users.md`](../candidates/c59-typed-pairing-code-for-new-users.md).

Checks: `CodeScheduleTests` (a simulated clock: the 2 minutes hold at
every second of a rotation), `ShortCodeTests`, `RemoteServerTests` (a
typed rotation's grace, Remove replacing the typed code),
`FocusTransitions.testTypedCodeAsksTheTV` (reads the code off the screen,
checks the address line), and e2e-secure's typed-code sections, which
now read the code off the screen too.

Commit: `233e9c6c`.
