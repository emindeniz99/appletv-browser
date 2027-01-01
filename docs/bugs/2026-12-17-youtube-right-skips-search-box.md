# On YouTube's home page Right from Explore skips the search box and rings the microphone

Status: closed

Found in the new-user walkthrough
([`2026-12-17-new-user-walkthrough.md`](../research/2026-12-17-new-user-walkthrough.md)),
tvOS 27.2 simulator, Debug build of `037feb4a`, smart focus (the default).
Seen once.

## What happened

1. Open YouTube from the start page (`m.youtube.com`, no account).
2. Down: the ring shows on the Explore button, left of the search box.
3. Right: the ring goes to the microphone at the right end of the search
   box, past the box itself.
4. Select on the microphone opens YouTube's "Search with your voice"
   page, which says to allow the microphone in the browser's settings.
   The app has no such setting, so this is a dead end; Back closes it.
5. Left from the microphone does ring the search box.

The first walkthrough (2026-12-16, build `0fe82ec9`) reached the search
box with the same Down and Right, so this is either a change in smart
focus since then or a change in YouTube's page.

![Down rings Explore](../research/2026-12-17-new-user-walkthrough/05-youtube-down-explore.jpg)
![Right rings the microphone, not the box](../research/2026-12-17-new-user-walkthrough/06-youtube-right-skips-field.jpg)
![Left from the microphone rings the box](../research/2026-12-17-new-user-walkthrough/07-youtube-left-reaches-field.jpg)

## Why it is closed

Smart focus moves one step per Right on this row. The walkthrough's Right
most likely reached the app as a held arrow, and a held arrow moves the
ring again every 0.16 s once it has been down 0.45 s (`linkRepeatDelay`).
Measured on 2026-12-17 in a pool simulator, same tvOS, Debug build of
`27190225`, `m.youtube.com` with no account:

- The page lists the three targets in one row, in CSS pixels of a
  1097 × 617 viewport: Explore at x 103 to 143, the search box (a
  `role=button` element, "Search YouTube") at 151 to 946, the microphone
  at 954 to 994, all at y 195 to 235 (`mise run inspect`, an `eval` of
  the targets and their boxes). Nothing covers the box.
- With the ring on Explore, a plain `axe key 79` rang "Search YouTube",
  and a second one the microphone; Left walked back the same way. Two
  walks along the row gave the same steps.
- `axe key 79 --duration 0.7` from Explore rang the microphone, as in the
  walkthrough; `--duration 0.3` rang the box.
- The walkthrough ran at a load average of 30 to 385. This day's runs,
  at 70 to 150, waited up to a second for each screenshot; key events
  wait in the same simulator.

Down from the site's logo lands on Explore or on the box: their scores
differ by less than half a point, so a pixel of layout decides it. Both
are in the row; neither skips anything.

`LinkNavigationTests.youTubeSearchRow` keeps the measured row: each arrow
moves one step, and Down from the logo never reaches the microphone.
[`testing.md`](../testing.md#pressing-the-remotes-keys-in-the-simulator) now says that
an arrow can arrive as a hold on a loaded Mac, and to read the ring after
each press before calling a skip a bug.

The microphone's dead end (step 4) is YouTube asking for a microphone
the app cannot give a page; it is not part of this bug.
