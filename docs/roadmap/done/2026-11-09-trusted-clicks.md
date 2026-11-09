# Trusted clicks

Trusted clicks (2026-11-09, branch `spike/trusted-click`): the spike for
comparison candidate C4, and the route that worked, built behind a setting
([research](../../research/2026-11-09-trusted-click.md)).

- Settings > Siri Remote > Trusted Clicks, per profile, off by default.
  With it on, WebKit clicks at the pointer as the user
  (`-[WKWebView _performInteraction:completionHandler:]`, private API), so
  `isTrusted` is true, in the page and in frames from another origin
  ([`engine.md`](../../engine.md#trusted-clicks)). Fields, sign-in forms,
  `<select>` and the second click of a double click work as before.
- The script click already carried user activation (`window.open`, full
  screen); only `isTrusted` was false. `engine.md` says so now.
- The synthesized `UITouch` of other browsers does not run on tvOS 27.2,
  and built by hand it crashes the app; `_attemptSyntheticClickAtLocation:`
  crashes it too.
- `/trusted-click` on the test server reports `isTrusted`, user activation
  and `window.open` for a button in the page and one in a frame from
  another origin.

Checked in the tvOS 27.2 simulator: `TrustedClickTests`, and by hand with
`mise run wb -- click`: 20 of 20 trusted clicks, a scrolled page, 150%
page zoom, `window.open` and full screen, a field in the page (the prompt
opens), a field and a button in `/frames?cross=1`, the shadow root button
and the `/dblclick` link set on mousemove. Not seen on the Apple TV, and
a double click with the setting on was not watched (the remote's two
quick clicks could not be sent from `wb`).

Commits: `4fe6d43` (the test page), `f49c9d7` (Trusted Clicks).
