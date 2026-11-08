# Turning off AVKit's Now Playing ended the app

Status: closed

Found on `feat/hide-now-playing` before it was merged, so never in a
shipped build. `AVPlayerViewController.updatesNowPlayingInfoCenter` is
iOS-only in the tvOS SDK, but the controller answered
`setUpdatesNowPlayingInfoCenter:` at run time, so the branch set it with
`setValue(false, forKey: "updatesNowPlayingInfoCenter")`. The app ended
with SIGABRT as the native player opened in a profile with Hide What's
Playing on (simulator, tvOS 27.2, `Browser-2026-11-08-215938.ips` and
`…220104.ips`).

The cause is AVKit's setter, not KVC. KVC finds `set<Key>:` first, so it
called `setUpdatesNowPlayingInfoCenter:`; both reports go from
`-[NSObject(NSKeyValueCoding) setValue:forKey:]` straight to the raise,
with no `setValue:forUndefinedKey:` in between. Sent directly through the
method's implementation, the same setter raised `NSGenericException`,
"setUpdatesNowPlayingInfoCenter is not available on this platform"
(simulator, 2026-11-08, `Browser-2026-11-08-225633.ips`,
[`research/2026-11-08-now-playing-off.md`](../research/2026-11-08-now-playing-off.md)).
On tvOS the setter raises however it is called. An answered selector is
no proof that a method works on this platform.

The call is gone: the native player gets a neutral title instead
(`docs/privacy.md`, Hide What's Playing). The concurrency lint flags every
`setValue(_:forKey:)` (`kvc-set`), which stays useful on its own: KVC
raises for a key the class does not have. The two documented Core Image
keys of the QR code are allowlisted with their reason.
