# One failed Add-ons check in e2e-secure ends the whole suite

Status: fixed (8fb09af4)

On 2026-11-15 the phone remote's full `e2e-secure` ran on
`feat/phone-edit-address` (a change to the panel's address field only, in
the tvOS 27.2 simulator `WB-Pool-tv2`, with the machine heavily loaded).
In `checkAddOns`, "Install from an address opens the TV's install sheet"
failed, and so did the two checks after it. Then `#addOnStatusClose` was
missing, the script threw, and every check after it went unrun. The rerun
passed 204/204.

Two things here: a missing element threw instead of failing one check, so
a single failure hid the rest of the suite; and the install sheet check
failed once and passed on the rerun.

**The suite stopping.** Fixed in `8fb09af4`. The check modules shared no
helper; each had its own `click`, which ran `$live(selector).click()` and
threw on a missing element. `scripts/remote/e2e-panel.mts` now holds
`click` and `typeInto` for all of them: a missing element answers false
and prints `MISSING`, and the check that needed it fails. Every group of
checks in `e2e-secure.mts` runs through `group()`, which turns any other
error into one failed check named after the group and goes on with the
next group. `e2e-panel.test.mts` covers both.

**The install sheet check, likely cause.** The Install button is disabled
until the panel has rendered the typed address (`isDisabled={busy ||
!address.trim()}` in `AddOns.tsx`). The check typed the address and
clicked Install 100 ms later. Under heavy load the render can come later
than that; the click then lands on a disabled button and does nothing.
That explains the whole run: no install request, so no sheet on the TV
(the first check fails), no `busy` refusals (the second), no install (the
third), and no status card, so no `#addOnStatusClose`. A sheet that only
opened late would have left a status card with its Close. `click` now
waits for the element to be enabled before it clicks, as `e2e-filters.mts`
already did for its Save. This is inferred from the code and the order of
the failures; it was not reproduced, and no repeated runs were made to
show it.
