# On the first launch a held Select acts as a click

Status: fixed (8936a299)

Found on 2026-11-16 (tvOS 27.2 simulator `WB-Pool-tv1`). Whichever
link-menu UI test ran first after a fresh install failed at its hold,
"holding Select on a link opened no link menu", and passed when it was not
first (`--keep-install`). Seen by two agents with
`LinkModeTests.testHeldSelectOnALinkOpensItInANewTab` and with a new
link-menu test run alone.

What happened: the hold never began. With `-WBLogPresses YES` and a
0.7 s `axe key 40` hold 5 s after a fresh launch on `/link-actions`, the
log had `Press select began`, then `Press select ended after 0.75 s`, no
`Select hold` line, and a `linkActivated` navigation a second later: the
tap's click followed the link. The Select hold's recognizer needs the main
run loop at 0.55 s; when the main thread is busy past that point, the
press's end is handled first, the hold fails, and the tap wins.

Cause: the first launch's block-list refresh. Every list is new then, and
`BlocklistLibrary.refreshLists` ran `BlocklistRefresh.apply` on the main
actor for each one. `apply` reads the whole text (`looksLikeFilterList`
counts its rules, `expiry` reads its header): a few hundred milliseconds
for a list of megabytes, seventeen lists in the first seconds. `sample`
of the app 3 to 11 s after a fresh launch counted 723 ms of the main
thread in `refreshLists`, nearly all of it in `apply`. A later launch has
the lists cached and refreshes nothing, which is why only the first test
after an install failed.

Fix: `apply` runs in a detached task. The same `sample` then counted 12 ms
of the main thread in `refreshLists`.
`LinkModeTests.testHeldSelectOnALinkOpensItInANewTab`, run alone on a fresh
install (`mise run ui:only -- --sim <udid> LinkModeTests/testHeldSelectOnALinkOpensItInANewTab`),
failed before the fix and passed twice after it.

Related: [`2026-11-14-select-lost-after-held-menu.md`](2026-11-14-select-lost-after-held-menu.md)
lost a Select with `axe` only within about a minute of a fresh launch. That
is a lost press rather than a click, so it is not shown to be this bug,
but the same busy main thread may explain it; see that file.
