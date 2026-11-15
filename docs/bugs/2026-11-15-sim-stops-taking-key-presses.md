# A pool simulator stops taking axe key presses until it reboots

Status: open

Seen twice on 2026-11-15 (by the stage 7 part A agent and in the
coordinator's site trial), tvOS 27.2 simulators of the pool. `axe key …`
returned without an error but no press reached the app: the ring did not
move on any page and Play/Pause did nothing, while the agent channel
(`wb.mts key playpause`) still raised the toolbar. After `simctl shutdown`
and `boot` the presses arrived again.

Effect: a walk or a UI check that drives the simulator with `axe` reports
a stuck ring as if it were a bug in the app. A whole round of the site
trial gave false results this way before the cause was found.

Next: the pool's claim (`scripts/sim/pool.mts`) checks that a key press
arrives (for example Play/Pause through `axe`, then the toolbar's focus
through the agent channel) and reboots the simulator when it does not, and
says so in its output.
