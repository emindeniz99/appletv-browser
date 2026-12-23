# The cookie prehide test failed when the page drew too few frames

Status: fixed (c687dc72)

`PageIsolationTests/testThePageCannotSeeTheCookieBannerPrehide` failed in two
of four runs on 2026-12-22 on the branch that names a window only for its
own page, and in none of six without that change: "the prehide did not end
after the answer". The prehide had ended.

## Cause

`/cookie-prehide` looked at its banner only when it drew a frame. On the busy
Mac it drew one frame before the banner was answered. It never saw the dark
filter go, so it could not report that it came back, and the test read the
missing report as a prehide that never ended. One of the six good runs drew
its second frame 66 ms before the answer.

Replayed outside the browser, with a prehide that works and no frame between
5 ms and 760 ms, the page's old script gives the reports of the failed runs:
`start`, `clicked`, `done`.

## Not the window change

The page opens in a tab of the browser's own, not a page's window. There the
change names the same address at the same moments, and it does not touch
Answer Cookie Banners. Measured in the tvOS 27.2 simulator on 2026-12-23, 20
launches of each app in turn:

| Median (least to most) | Without the change | With it |
| --- | --- | --- |
| Frames before the answer | 23 (5 to 26) | 22.5 (6 to 27) |
| Banner hidden | 51.5 ms (50 to 85) | 51 ms (50 to 75) |
| Banner answered | 550 ms (541 to 595) | 551 ms (539 to 586) |
| Filter back | 557.5 ms (546 to 598) | 562 ms (550 to 597) |

## Fix

The page also looks every 50 ms and at the moment a button is pressed. It
reports how many frames came before the answer (`early`) and how often it
looked after it (`looks`). The test fails with "too few looks" when it cannot
judge, apart from "the prehide did not end".

In the replay the new script sees the prehide end, also when its timers wait
as long as its frames.

## Checked

- Eleven runs of the test in the simulator with the window change: all
  passed. The page's other three cases pass.
- The test still fails when it should. With the prehide's sheet left out of
  the app: "the banner showed before it was answered". With the sheet never
  taken out: "the prehide did not end after the answer".

Not checked: the stall itself in the simulator. The Mac was quiet, and the
page never drew fewer than five frames before the answer.
