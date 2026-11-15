# A pool simulator stops taking axe key presses until it reboots

Status: fixed (7bc9fc7)

Seen twice on 2026-11-15 (by the stage 7 part A agent and in the
coordinator's site trial), tvOS 27.2 simulators of the pool. `axe key …`
returned without an error but no press reached the app: the ring did not
move on any page and Play/Pause did nothing, while the agent channel
(`wb.mts key playpause`) still raised the toolbar. After `simctl shutdown`
and `boot` the presses arrived again.

Effect: a walk or a UI check that drives the simulator with `axe` reports
a stuck ring as if it were a bug in the app. A whole round of the site
trial gave false results this way before the cause was found.

Fixed: the pool's claim of an Apple TV simulator (`scripts/sim/pool.mts`)
checks that a key press arrives and reboots the simulator when it does not,
and says so. The check needs no app of ours: tvOS's Settings app is launched,
`axe key` Down (then Up) is pressed, and `axe describe-ui` must change; an
idle tree does not (measured: three reads 3 s apart gave the same hash, Down
and Up each gave a new one). The Home screen was no use: its tree has no
focus attribute and, with only the Settings icon, no press moves anything.
Tests with fake tools in `scripts/sim/pool.test.mts`. Details:
[`testing.md`](../testing.md#the-simulator-pool).

Verified live only on a healthy simulator (the claim printed `takes key
presses`). The fault itself could not be reproduced on demand, so the reboot
path is tested with a fake simulator that ignores presses until shut down,
not against a real stuck one.
