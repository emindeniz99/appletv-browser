# C58: teach the remote on the first launch

Area: Input. From the new-user walkthrough
([`research/2026-12-17-new-user-walkthrough.md`](../../research/2026-12-17-new-user-walkthrough.md),
finding 1); no row in the comparison's candidates table.

**What tripped.** Nothing on the first launch says what the remote's
buttons do in this app: Play/Pause raises the toolbar and then the
sidebar, held Select opens a link's menu, held Play/Pause plays a video
full screen, and Back on a first page leaves the app. The Remote
Controls Guide explains all of it on one screen, but it is the last row
of Settings > Siri Remote, below ten switches, and since design stage 6d
nothing opens it by itself. The 6 s toast "Press Play/Pause for the
toolbar" on a profile's first web page exists (`TeachingHint`), and both
walkthroughs (2026-12-16 and this one) missed it.

**Options.**

- Show the Remote Controls Guide once, on a profile's first launch, with
  Done focused (what the app did before stage 6d).
- A line on the start page, under the toolbar, until the first time
  Play/Pause is used: "Play/Pause: toolbar and tabs. Hold Select on a
  link: more."
- Keep the toast and make it longer and larger.

Effort XS to S. Risk low: the guide already exists. The UI tests that
broke when the guide opened at every fresh install (2026-11-10) would
need the launch argument that skips it.
