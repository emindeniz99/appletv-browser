# Numbers from a page could stop the app

Status: fixed (23a8cec, d6b79c1, 89ed0a5)

Found by the crash audit ([`crash-audit.md`](../crash-audit.md)), before
anyone hit them; each test trapped before its fix.

- A subtitle file's hours were multiplied by 3600 in `Int`: hours past
  2.5e15 overflowed with the native player open. Fixed in `23a8cec`, which
  also clamps Continue Watching's minutes left (`Int(saturating:)`), read on
  every launch.
- The cookie banner script's duration went through `Int(_:)`, which traps
  on NaN, infinity and huge values. Fixed in `d6b79c1`.
- The phone's screen list converted UIKit frames with `Int(_:)`;
  `CGRect.null` is infinite. Fixed in `89ed0a5`.
- Now Playing's remote commands were main-actor closures with no documented
  queue, the shape of the artwork crash
  ([`2026-11-07-page-media-crash.md`](2026-11-07-page-media-crash.md)).
  They now hop to the main queue when called elsewhere, and log it
  (`1de2f42`).
