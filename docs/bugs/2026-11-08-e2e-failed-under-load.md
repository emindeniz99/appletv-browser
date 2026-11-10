# Three phone remote e2e checks failed once under load

Status: open

A run of `scripts/remote/e2e.mts` (and the old `e2e.mjs`) on main
`f75edca`, Debug, in a fresh simulator, gave 50/53: "Menu opens the menu,
and the phone lists its controls in sections" (no focused control), "a
tap on a listed control presses it" and "Select presses the focused
control". The Mac was building and testing for three or four other agents
at the time. Not reproduced on `68e5b6c` with this branch: 53/53 five
times (Debug three times, Release once, and Release in a freshly erased
simulator). Suspected load: the three checks waited at most 8 s for focus
to land in a new screen, and printed nothing about what they saw. They now
wait up to 20 s and print, pass or fail, what the phone last saw: the
screen's id, its sections and controls, the focused control and the
elapsed time (`after 1218 ms: screen 3, 4 sections, 33 controls, focused
button …`). Open until a failing run's lines say more.

On 2026-11-10 the first press after pairing in `e2e-secure.mts` failed on
every run with a freshly installed app; its cause was the Remote Controls
Guide over the browser
([`2026-11-10-first-secure-press-guide.md`](2026-11-10-first-secure-press-guide.md)).
That is not this bug's cause: `e2e.mts` opens pages before its Menu check,
which closes the guide first.
