# A fresh install crashed at its first launch, and hid it

Status: fixed (737255a)

Found by `ProfileTests` in the simulator after deleting the app, and by
the block list agent on its fresh simulator: the first launch died with
SIGSEGV on a WebKit work queue inside `removeDataStoreWithIdentifierImpl`.
The profiles build removed the feasibility probe's identifier store from
`AppDelegate`, before WebKit had made any data store. The flag that runs
the removal once was set before it, so every later launch skipped it and
nothing reported the first (the crash marker's line in the diagnostics log
was the only trace). Fixed on `feat/profiles`: the probe's folders go with
the old layout's at launch without WebKit; the identifier store goes only
once a profile's store exists, only when `fetchAllDataStoreIdentifiers:`
lists it, and the flag is set after WebKit answered. The class: a launch
that runs only once must not be the only launch a test sees, so the profile
UI tests run on a fresh install (testing.md, Profile tests).
