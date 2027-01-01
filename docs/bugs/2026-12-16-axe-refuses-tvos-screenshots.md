# axe 2.2 no longer takes screenshots or reads the screen of an Apple TV simulator

Status: fixed (beba6e1f)

Found in the first-time user's walkthrough
([`2026-12-16-first-time-walkthrough.md`](../research/2026-12-16-first-time-walkthrough.md)),
with the Homebrew `axe` 2.2.0 on the Mac and a tvOS 27.2 simulator.

## What happened

```text
$ axe screenshot --udid <sim-udid> --output shot.png
Error: This simulator has no built-in touch display, as on Apple TV. AXe supports iPhone and iPad simulators.
```

`axe describe-ui` fails with the same message. `axe key` still works and
exits 0, so remote presses go on working while reading the screen does not.

[`testing.md`](../testing.md#pressing-the-remotes-keys-in-the-simulator) names `axe
screenshot` and `axe describe-ui` for the simulator, and the pool's key
check on a new claim compares `axe describe-ui` before and after a press
([`testing.md`](../testing.md#the-simulator-pool), `scripts/sim/pool.mts`).
With axe 2.2 that check cannot read the tree; the docs say it then checks
nothing and says so, so a simulator that stopped taking key presses is
handed out unchecked.

## What works instead

- Screenshots: `xcrun simctl io <sim-udid> screenshot shot.png` (a
  3840 × 2160 PNG; `sips -Z 960` makes it cheap to read).
- The screen as text: `mise run wb -- ui`
  ([`testing.md`](../testing.md#reading-the-screen-as-text)), which needs a
  launch with agent access.

## Possible fix

Change the two `axe screenshot` and `axe describe-ui` lines in
`testing.md` to the commands above, and give the pool's key check another
reader (a `simctl io` screenshot compared before and after the press would
do, since the check only asks whether anything changed). Or pin axe below
2.2 if an earlier release still reads tvOS; that was not checked here.

## Fix

The pool's key check reads the screen with `xcrun simctl io <udid>
screenshot` and compares a hash of the picture before and after Down and
Up. Settings at rest gave the same picture three times in a row on
tvOS 27.2, and each press changed it. A claim on 2026-12-17 said
`WB-Pool-tv1 takes key presses` again; before the fix the same claim said
the screen could not be read and then, wrongly, that it took key presses.
That second line went too: a check that could not run now says only that.

[`testing.md`](../testing.md#pressing-the-remotes-keys-in-the-simulator) names
`simctl io` for screenshots and `mise run wb -- ui` for the screen as
text; `axe` stays for key presses, which 2.2 still sends. An older axe
was not tried.
