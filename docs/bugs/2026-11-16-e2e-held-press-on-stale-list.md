# The e2e New Private Tab check presses a screen list the TV has replaced

Status: fixed (ea9257c3)

`e2e.mts`'s "the phone lists New Tab's held item New Private Tab, and
pressing it opens a private tab" failed once in the quick tier on
2026-11-15 (the private tab never opened, and the TV still showed a screen
list), and passed on reruns.

The check finds the row in the screen list the phone holds and sends `ctl`
with that list's id. The TV pushes a new list whenever what it reads
changes (`PhoneScreen.capture`), 0.25 to 0.6 s after the change. The block
before this one closes the twenty tabs the held-menu check opened and
closes All Tabs onto the toolbar, so the list the phone holds can be one the
TV has already replaced. `PhoneScreen.press` refuses a press on an old list
with the notice `screen-changed` and nothing happens on the TV. The check
ignored that notice, then waited 8 s for a private page that could not
come.

Not confirmed from a log: no saved output of the failing run shows the
notice. The refusal path is in the code, and nothing else in the check
explains a press that did nothing while the list was there.

Fix: `pressHeldItem` waits for the first of a `screen-changed` notice or a
new screen. On a refusal it waits for the new list and presses again, up to
three times. The check's detail now counts the refused presses, so the next
failure says whether this was the cause.

Checked on 2026-11-16 in a tvOS 27.2 simulator (Release): `e2e:quick` passed
5 times in a row (62 and 71 checks), then the full `e2e` (104) and
`e2e-secure` (205).
No press was refused in those runs, so the new retry path has not run yet.
