# A number from a page or from SponsorBlock can stop the app in the native player

Status: open

Found on 2026-12-22 by the review of everything since `00282b28`
([audit](../audits/2026-12-22-review-since-1203.md), L4), low. Line
numbers are main `70ccaf23`.

## What happens

`Int(_: Double)` stops the app on a number past `Int`'s range. The native
player's log lines do that with two numbers the app did not make:

- **The page's position.** A `<video>` that has loaded nothing keeps the
  `currentTime` a script gives it, and 1e300 comes back as 1e300, also in
  the browser's own content world. With no known duration
  `PageVideo.startTime` passes it on. When the item then fails, which the
  page's server can arrange, the player starts a new one at that position
  and logs `Int(start)`
  (`Browser/Video/NativeVideoPlayer.swift:756`, and `:777` for a new
  player). The viewer has to play that page's video in the native player.
- **A segment's end from SponsorBlock.** `SponsorBlock.segments` takes any
  finite end after the start
  (`Packages/BrowserCore/Sources/BrowserCore/SponsorBlock.swift:125`).
  The skip logs `Int(skip.to.rounded())` (`NativeVideoPlayer.swift:1065`).
  Skip Sponsored Segments is on by default. This needs SponsorBlock's
  server to send such an end. Whether it refuses one from a contributor
  was not tried.

The gain is a crash each time, nothing more.

[`crash-audit.md`](../crash-audit.md#numbers-that-trap) names this class,
and `Int(saturating:)` exists for it.

## Measured

[`numbers.swift`](../research/2026-12-22-security-review-checks/numbers.swift)
traps on 1e300, and
[`page.swift`](../research/2026-12-22-security-review-checks/page.swift)
reads 1e300 back from an empty video in the Mac's WebKit. The way through
the player is read from the code.

## Suggested fix (small)

- `Int(saturating:)` in `Browser/Video/`, also for the picture sizes in
  `StreamProbe.swift:73-74`, which come from a playlist or a file.
- A segment's end no later than the video's own length, and a page's start
  time that is not past a day or so read as 0.
- The class: a lint that refuses `Int(` over a `Double` in the app target
  unless a comment says why the value is bounded.

## To confirm in the app

A test page with a video that has `currentTime = 1e300` and an address
that answers 500 or a broken file, opened with Play Video.
