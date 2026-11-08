# Pages loaded ads for 8 minutes after a new build

Status: fixed (b2d5db1)

After an install whose bundled block lists differed from the compiled
ones, the TV's log showed `Block list ads: compiled 117992 rules in
482.5 s`, then the other five groups in 0.9 to 9.9 s. No list was
attached until the first one compiled, so pages loaded with ads.

Cause: two things. A launch attached only lists compiled under their new
names, though the store still held the six lists the last run used (the
log removed them at the end, `Removed old block list
wb-blocklist-ads-9d8f6d2a743820ac` and five more); with every group's
JSON new, nothing was attached until ads compiled. And the 482.5 s was
not a slow compile: the app went to the background one second after
launch and stayed there 468 s (`App in the background` 08:59:30 to
`App in front` 09:07:18), suspended, and the compile finished 14 s after
it came back. The log's clock counted the suspension. The JSON is not
slow to compile: the same file compiles in 5.0 s on a Mac (264 MB
footprint), and the earlier build's ads group compiled in 9.9 s on the TV.
The first launch of that build had ended 12 s in, during the ads compile
(a relaunch), and its temporary file was swept at the next launch.

Fixed in `b2d5db1`: a launch attaches each group's
previous list from the store before anything compiles, swaps in each new
list as it compiles, and removes the old ones only when every group is
done, so a relaunch in the middle finds them again; with no previous list
(first install) the smallest groups compile first; the update runs in a
background task; the compile time leaves out time the app was suspended
and logs the peak footprint. Tests: `BlocklistSwapTests`. In the
simulator, a list change now has the old lists attached within the launch
second instead of nothing for 7 s, and a first install blocks with its
first group after 2 s instead of 10 s ([`engine.md`](../engine.md#compiling-once)).
Not yet seen on the TV.
