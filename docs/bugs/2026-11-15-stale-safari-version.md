# The browser said it was Safari 18.0 on a Safari 27.2 engine

Status: fixed (316a20e, 29d5029)

Found by the web platform measurement of 2026-11-15
(`docs/research/2026-11-15-web-platform-support.md`, on the
`docs/web-platform-support` branch). The Desktop agent was a constant,
`Macintosh ... Version/18.0 Safari/605.1.15`, and the iPad and iPhone
agents said `OS 18_0` and `Version/18.0`, while tvOS 27.2's WebKit
(8625.2.8.13.1) is the same branch as Safari 27.2. A site that reads the
version saw a browser more than a year old, and could ask for an update,
serve an older page or refuse it.

Measuring every agent the app sends found more of the same kind:

- `navigator.platform` said `MacIntel` with the iPhone and iPad agents;
  iPhone Safari says `iPhone`, iPad Safari in its mobile mode `iPad`.
- Extension background and popup pages sent WebKit's own string (no
  `Version/`, no `Safari/`) whatever the setting, and an extension's
  background `fetch` sent CFNetwork's (`Browser/1 CFNetwork/3896.200.61
  Darwin/27.2.0`).
- The app's own requests (update check, block lists, icons, add-on
  downloads, search suggestions) sent CFNetwork's default, which names the
  build number and the target's name rather than the app and its version.

**Cause.** The strings were written by hand when the project started from
Webby and never followed the system. Since Safari 26 (2025) Safari's
version is the OS release's, so a constant goes stale with every tvOS
update.

**Reproduced** on the build before the fix with the test server's
`/agent` page, the one the UI tests `UserAgentTests` read:
`Version/18.0` in the header and in `navigator.userAgent` in every mode,
and `MacIntel` with the iPhone and iPad agents. `SafariAgentTests` in
BrowserCore now hold each string, and `runningIsThisSystem` fails if a
string stops following the system.

**Fix.** `SafariAgent` in BrowserCore builds Safari's strings with the
version of the running system and Safari's frozen parts, `navigator.platform`
follows the agent through `WKWebpagePreferences._customNavigatorPlatform`,
extension pages and fetches send the browser's agent, and the app's own
requests send `AppAgent` (`WebBrowser/0.1.0 (tvOS 27.2)`). See
[`engine.md`](../engine.md#user-agent).
