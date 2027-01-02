# Userscripts on the TV

The 30 popular userscripts of the
[compatibility list](../../userscript-compat.md#2027-01-02-on-the-apple-tv) ran
on the Apple TV, where they had run only in the simulator: 16 work, 8 partly, 5
do nothing and one is no longer served. None did less than in the simulator.

`mise run tv-check -- --userscripts` runs them again, for a new tvOS or a change
to userscripts ([`testing.md`](../../testing.md#the-apple-tv-check)).

Commits: `49b5c8d5` (the check).
