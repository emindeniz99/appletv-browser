# Versions, the update notice, and the install guide

Built on 2026-11-15, branch `feat/versions-and-updates`, from the design
in [`2026-11-15-updates-and-versioning.md`](../../research/2026-11-15-updates-and-versioning.md)
and the owner's decisions of the same day. The rules are in
[`engine.md`](../../engine.md#updates), the request in
[`privacy.md`](../../privacy.md#requests-the-app-makes-itself), the mock in
[`testing.md`](../../testing.md#the-github-mock), releases in
[`CONTRIBUTING.md`](../../../CONTRIBUTING.md#releases) and the install guide
in the [README](../../../README.md#install).

- **Versions.** `Config/Version.xcconfig` holds `MARKETING_VERSION = 0.1.0`
  with release-please's marker and `CURRENT_PROJECT_VERSION = 1`; the
  project file's eight version lines are gone (the app said 1.0.0).
  `mise run lint:version` holds the xcconfig to the release-please
  manifest and the project file to no version.
- **release-please.** `release-please-config.json` (`simple`, tags
  `v<version>`, `bump-minor-pre-major: true`,
  `bump-patch-for-minor-pre-major: false`, notes for feat, fix, perf and
  revert), the manifest at 0.1.0, and `.github/workflows/release-please.yml`:
  Ubuntu, no checkout, `permissions: {}` at the top and contents,
  pull-requests and issues write for the job, the action pinned to
  v5.0.0's commit, skipped while the repository is private. zizmor 1.31.1
  (offline, pedantic) finds nothing. A release PR merges through
  `mise run gate`.
- **The update check.** `UpdateCheck` in BrowserCore (versions, the 5
  minute floor, GitHub's answers and their headers, the retry time, the
  notice once a calendar day per version, Skip) and `UpdateChecker` in the
  app: one `GET` at launch and at each return to the front, with GitHub's
  `Accept`, `X-GitHub-Api-Version: 2026-03-10` and the ETag, state in the
  device's suite (`updates.check`, `updates.state`). The feed is
  `UPDATE_FEED_URL`, empty in Release until the repository is public, the
  test server's mock in Debug. The notice is a 6 s toast over a page or
  the start page. Settings > About has Latest Version, Update Available
  (the update page: a QR code of the release page, Send to Phone, Skip
  This Version), Check for Updates (on by default) and Check Now.
- **The GitHub mock.** `scripts/test-server.py` answers
  `/repos/<owner>/<repo>/releases/latest` in GitHub's shape, with 304 for
  a matching ETag, 404, 403 at the primary limit and 429 with
  `retry-after`, set through `/github/release` and read through
  `/github/state`.
- **A free Apple account.** `WB_FREE_ACCOUNT = YES` in
  `Config/Local.xcconfig` builds both targets with no entitlements (no App
  Group, iCloud key-value store or User Management) and no App Group in
  either Info.plist. The app then hides the Top Shelf row and says iCloud
  isn't available to this build. `mise run lint:bundle-id` holds the
  switch's normal side to the files and the group of a paid build.
- **The install guide**, in the README: what you need, the steps, the
  free account and its limits, and Updating.

Tests: `UpdateCheckTests` in BrowserCore (25), `BrowserUITests/UpdateCheckTests`
(4) against the mock, `scripts/lint/test_version.py` (6) and three new
cases in `test_bundle_id.py`. A free-account Debug build ran in the
simulator: no entitlements but the application identifier, no App Group
in either Info.plist, the Top Shelf row hidden, iCloud "isn't available
to this build", and the update check, notice and update page as in a
normal build.

Not verified: signing with a real free account (none was tried), and the
real GitHub endpoint for this repository (it answers 404 until the flip).
The testing flags stay compiled into Release builds for now (owner).

Commits: `39639a4` (the version), `c0c6507` (release-please), `7ce1bb7`
(the rules in BrowserCore), `e75888b` (the mock), `2c84de5` (the check,
the notice and About), `bfac8c8` (the free-account switch), `d7576fa`
(docs), `90ccc26` (the install guide), `b0a162c` (Check Now hidden in a
build with no feed).
