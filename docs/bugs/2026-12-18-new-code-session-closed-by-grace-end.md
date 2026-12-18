# A phone that just opened a session with the code on screen is closed when a grace ends

Status: fixed (01ccc384)

Found by reading the phone remote's server on 2026-12-18, after the typed
code got its own schedule. Never seen on the TV; the package test below
reproduces it.

## What happened

The code on screen rotates every minute, and the code it replaced still
pairs for a short grace. A transfer secret (the Home Screen copy's) lasts
ten minutes. When either ends, the server closes the sessions that held
it. It also closed every session holding the code on screen, which had
not changed: a phone that had just scanned the new QR code, or typed the
new typed code, and had not yet sent its enrolment got 4401 and forgot
the code. The window is short (from the session's start to its
enrolment), but a grace ends every minute.

With the typed code's own schedule, replacing one code after the screen
closed also closed the sessions on the other.

## Cause and fix

`RemoteServer.revokeLost` decides which sessions lost their token. A
session on a code on screen holds only the code's kind (`.code`,
`.typedCode`), not its secret, and the function counted that kind as
lost every time. That is right for Remove, Forget All and an expired
code, which replace the code; it is wrong when `endGrace` calls it for a
grace or a transfer that ended.

Each caller now says which codes it replaced (no default value), so a
session on a code that still opens stays.

`RemoteServerTests.endingGraceKeepsCodesOnScreen` drives the timing with
a simulated clock (the server now takes one), with no sleeps. It opens a
session with the QR code on screen and one with the typed code on
screen, then ends a transfer, the QR grace and the typed grace in turn.
Before the fix both sessions were closed and neither enrolled; after it
the QR session enrols and the typed one waits for the TV.
