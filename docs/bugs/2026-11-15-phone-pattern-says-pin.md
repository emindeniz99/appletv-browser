# The phone said PIN and digit for a profile locked with a pattern

Status: fixed (ddf28c84)

The owner saw it on the phone (2026-11-15). For a profile locked with a
pattern, the phone's lock screen showed the arrows with "The PIN unlocks
this phone, and the TV too if it waits for it…" under them, and the sheet
that mirrors the TV's pad said "Each digit goes to the TV encrypted…". The
panel picked the hint without looking at the pad's kind.

**Fix.** `LockScreen` and `PinSheet` pick the pattern's hint when the pad
says `kind: "pattern"`: "The pattern unlocks this phone…" and "Each step
goes to the TV encrypted…", in English and Turkish.

The lock screen and the sheet are two pads by design. The lock screen
unlocks this phone's session (`sessionPIN`); the sheet types on the TV's own
pad (`pin`), which the TV shows for a switch or over its locked picker. When
the TV waits for the profile the phone just unlocked, the right entry on the
lock screen already unlocks the TV or finishes its pad (`PhoneRemote.unlockTV`),
so the sheet does not follow it. Not reproduced: the steps that showed both
for one unlock are not known yet.
