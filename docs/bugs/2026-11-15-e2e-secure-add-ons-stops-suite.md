# One failed Add-ons check in e2e-secure ends the whole suite

Status: open

On 2026-11-15 the phone remote's full `e2e-secure` ran on
`feat/phone-edit-address` (a change to the panel's address field only, in
the tvOS 27.2 simulator `WB-Pool-tv2`, with the machine heavily loaded).
In `checkAddOns`, "Install from an address opens the TV's install sheet"
failed, and so did the two checks after it. Then `#addOnStatusClose` was
missing, the script threw, and every check after it went unrun. The rerun
passed 204/204.

Two things here. The install sheet check failed once and passed on the
rerun, cause unknown. And a missing element throws instead of failing one
check, so a single failure hides the rest of the suite. Next: make the
Add-ons steps fail their check and go on, and if the install sheet check
fails again, keep the TV's screenshot at that step.
