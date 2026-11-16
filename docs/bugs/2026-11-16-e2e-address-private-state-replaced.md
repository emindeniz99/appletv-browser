# The e2e private-tab address check is undone by the TV's next state

Status: fixed (64666633)

`e2e-address.mts`'s "over a private tab the field starts empty: the phone
never gets its address" failed once in e2e-secure on 2026-11-15 with the
edited address in the field, and passed on reruns.

The check gives the panel a private tab's state by hand (no `page`, the
site marked private), waits for the field's placeholder to stop naming the
site, focuses the field, and expects it empty. It runs right after the
previous check's Open loaded the edited address on the TV, while the TV is
still sending states for that load (its title, its icon). The failing run
spent the whole 3 s waiting for the placeholder, which never changed: a
real state with the page in it reached the panel after the made-up one, and
the focus filled the field from it. The panel did what it should with the
state it had.

Fix: for the length of the check, the page wraps the panel's message
handler so every state the TV sends reaches the panel as a private tab's,
and keeps the last real one. Afterwards it puts the handler back and hands
the panel that last real state. The check now also fails when the
placeholder still names the site, and its detail shows the placeholder.

Checked on 2026-11-16 in a tvOS 27.2 simulator (Release): `e2e:quick` passed
5 times in a row (62 and 71 checks), then the full `e2e` (104) and
`e2e-secure` (205).
