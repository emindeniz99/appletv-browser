# Any paired phone could drive a profile with a PIN while it was open

Status: fixed (07609e3)

Found by the owner: while a profile with a PIN was active and unlocked on
the TV, any paired phone, another family member's too, could read its
tabs and pages and control it. The phone remote respected the PIN only
while the TV itself was locked behind its picker; a phone's session had no
lock of its own. Fixed on `fix/phone-pin-per-session`: every phone session
to a profile with a PIN starts locked (`SessionLocks`, per session, in the
server), gets only the locked state and its own pad, and is refused every
other command until that phone types the PIN; switching to a profile with
a PIN, a new PIN, Lock After and the TV's sleep lock every session again
([`remote.md`](../remote.md#profiles)). Tests: `SessionLocksTests`,
`RemoteServerTests.sessionLocks` (a second session stays locked while the
first is unlocked, over real sockets), e2e.mts and e2e-secure.mts (connect,
locked, the PIN in the panel, controls work).
