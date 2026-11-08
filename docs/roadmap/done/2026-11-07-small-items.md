# Small items

Small items (2026-11-07; details in [`engine.md`](../../engine.md#remote-input)):
- A thumb brushing the touch surface while the clickpad's edges move
  the pointer (`4dbe5af`): an arrow press undoes the last 0.15 s of
  touch, touch is ignored while an arrow is held and needs 60 touch
  points of travel for 0.5 s after; Settings > Touch Surface > Clicks
  Only. On the TV with pyatv, taps stepped in a straight line, swipes
  still moved, and a small swipe right after an arrow moved nothing.
  Open in [`2026-11-07-stray-thumb-moves-pointer.md`](../../bugs/2026-11-07-stray-thumb-moves-pointer.md) with a test for the owner's thumb.
- A tab's scroll position comes back after its engine was dropped or the
  page reloaded (`8df25a9`); checked in the simulator.
- Play/Pause or a swipe up closes a tab card in All Tabs (`b2bb8e3`).
  Play/Pause closed cards on the TV and in a focus UI test; the swipe is
  unchecked on hardware (pyatv swipes move no focus in panels).
- On Launch: Last Session or Home Page (`16cf22d`), in the old Restore
  Tabs key. Clear History On Exit (`13a3501`, [`privacy.md`](../../privacy.md)),
  checked in the simulator.
- A typed address that cannot be reached asks "Search for '…'
  instead?" (`ea81fa4`); shown in the simulator.
- This Site > Go to, the site's front page (`0178aa2`), with a focus UI
  test. Left and Right change a Settings choice in place, with ‹ ›
  (`d6cf2a0`), checked in the simulator.
- Fit to Width (`6dd6a81`): This Site applies and keeps it for the
  site; Settings > Fit Narrow Pages to Width fits on load. On the TV
  hurriyet.com.tr went to 150% and filled the width.
- The Top Shelf extension no longer copies AdGuard's page scripts, and
  its target builds again (`a536b8b`, found by agent D). Turkish
  strings (`179e1e1`).
