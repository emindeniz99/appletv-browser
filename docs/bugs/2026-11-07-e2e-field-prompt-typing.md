# The phone remote's field prompt and typing fail in the e2e test

Status: fixed (71a0c83, c5ec96e)

`scripts/remote/e2e.mts` failed two checks on main: "clicking a field
announces a prompt" and "text typed on the phone fills the field". The app
was not broken; the test page was out of date.

- `git bisect run` over app builds (Debug, simulator, the same e2e script
  each step) from `a10e56d` (the phone remote branch, passing) to
  `97b43c3` (failing) named `26b9ab2`, Page Margins: pages now fill the
  screen instead of starting below the TV's 60-point top inset.
- The test moves the pointer to screen y 754 and clicks. The field sat at
  page y 636 to 707. With the inset that click reached page y 694, inside
  the field; without it, page y 754, on the form under the field, where no
  prompt is right.
- Fixed in `71a0c83`: the field fills its quadrant, so the click lands in
  it under either Page Margins setting. 32 of 32 in the simulator with Full
  Screen and with Safe Area.
- Also fixed, `c5ec96e`: simulators share the Mac's loopback and the
  remote has three ports. Other agents' simulator apps held all three, so
  the app under test could not open a server, and with one free the
  script could pick another simulator's app. The script now keeps only
  the port that accepts its own token, and closes the simulator app when
  it ends.
- `57bc5c4`: on the Apple TV the script opened its pages in the owner's
  tab on screen. It now works in a tab of its own, closes it, and checks
  that the tab list is the one it found. `7d7b425`: a relaunch that serves
  nothing is a failed check, not a crash; one device run hit it once, and
  three probe relaunches and the next run answered within 2 s.
- On the Apple TV (branch at `a916c8a`, 2026-11-07): 34 of 34. Main was
  installed again afterwards.
- One simulator run in eight after the merge of `7a8b67e` still failed
  both checks in another way: the field click landed in quadrant A, as if
  the pointer had not moved down. It did not repeat in the next 15 runs;
  watch for it.
