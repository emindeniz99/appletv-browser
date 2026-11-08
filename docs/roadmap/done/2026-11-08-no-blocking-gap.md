# No gap in blocking while block lists compile

No gap in blocking while block lists compile (2026-11-08, owner: keep the
old lists until the new ones are ready; [`2026-11-08-ads-after-new-build.md`](../../bugs/2026-11-08-ads-after-new-build.md), details in
[`engine.md`](../../engine.md#compiling-once)): a launch attaches each group's
last compiled list from the store before compiling its new JSON, a
relaunch in the middle finds them again, the smallest groups compile
first when there is nothing to keep, the update runs in a background
task, and the log's compile times leave out suspended time and give the
peak footprint. Simulator: old lists attached within a second (nothing
for 7 s before); first install blocks after 2 s (10 s before). The 482 s
"ads" compile on the TV was the app suspended in the background. WebKit
compiles one list at a time per process, so compiling in parallel or in
chunks gains nothing (Mac: 14.6 s for all six at once, 16.1 s one by
one).
