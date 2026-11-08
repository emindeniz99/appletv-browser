# Turning off AVKit's Now Playing through KVC ended the app

Status: closed

Found on `feat/hide-now-playing` before it was merged, so never in a
shipped build. `AVPlayerViewController.updatesNowPlayingInfoCenter` is
iOS-only in the tvOS SDK, but the controller answered
`setUpdatesNowPlayingInfoCenter:` at run time, so the branch set it with
`setValue(false, forKey: "updatesNowPlayingInfoCenter")`. KVC raised
`NSUnknownKeyException` and the app ended with SIGABRT as the native player
opened in a profile with Hide What's Playing on (simulator, tvOS 27.2,
`Browser-2026-11-08-215938.ips` and `…220104.ips`). Answering a selector
does not make a key KVC-compliant.

The call is gone: the native player gets a neutral title instead
(`docs/privacy.md`, Hide What's Playing). The class: the concurrency lint
now flags every `setValue(_:forKey:)` (`kvc-set`), and the two documented
Core Image keys of the QR code are allowlisted with their reason.
