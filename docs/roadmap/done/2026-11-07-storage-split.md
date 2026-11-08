# Storage split by what may be lost

Storage split by what may be lost (owner, 2026-11-07): history (no
count limit) and every saved tab moved to a SwiftData store in
`Caches/Store`; `UserDefaults` keeps settings, up to 1,500 bookmarks,
per-site zoom and 21 fallback tabs inside 400 KB, and logs tvOS's 512 KB
warning. The old history and session keys are deleted, not moved (the
app is unreleased). A reinstall deletes the Keychain cookie copy before
the launch restore (`install.marker`).
