# Telling the user about a new version, and versioning (2026-11-15)

The owner's plan (2026-11-15): the repository goes public on GitHub, and
GitHub is the distribution channel. People clone or pull the source and
build it onto their own Apple TV with Xcode. The App Store and external
TestFlight are out, because the app loads WebKit, which is not public API
on tvOS. The app should say when a newer release exists. Versions start at
0.1.0 and stay below 1.0, so breaking changes stay free.

The owner changed one part the same day: the app asks GitHub at every
launch and every return from the background, but shows the notice at most
once a day. It shows the first time a new version is seen, then no more
than daily for that version, until the user updates or skips it.

No app code was written for this. Nothing was built. The measurements below
are `curl` requests against GitHub's public API and a public GitHub Pages
site, made on 2026-11-15.

## The recommendation, ranked

1. **Versions first.** One `Config/Version.xcconfig` holds
   `MARKETING_VERSION = 0.1.0`, release-please bumps it, and the 8 version
   lines in `project.pbxproj` go. Without this, nothing below has a version
   to compare.
2. **Cut v0.1.0 by hand at the public flip**, then let release-please cut
   the next one from a Linux runner. The 1,314 commits before the flip
   stay out of the first release notes.
3. **The update check**, as designed below: `GET /repos/<owner>/<repo>/releases/latest`
   at launch and on every return to the front, with a 5 minute floor
   between requests, the ETag sent back, and a back-off on 403 and 429.
   The notice is a 6 s toast at most once a calendar day per version, and
   Settings > About carries the rest: the latest version, a QR code of the
   release page, Skip This Version, and Check for Updates (on by default).
4. **An install guide** with an Updating section, and the free Apple
   account case spelled out: the current entitlements (App Group, iCloud)
   need a paid membership, according to Apple's forums.
5. **What's New after an update**, from a bundled CHANGELOG.
6. **Send Feedback** as a QR code of a prefilled GitHub issue.
7. **The CHANGELOG's first entry framed**, and a release-note line when an
   update drops data.

The ranked list of the other pre-public work is in
[More of the same kind](#more-of-the-same-kind-ranked).

## 1. Asking GitHub for the latest release

### The endpoint

| Question | Answer | Source |
| --- | --- | --- |
| What `GET /repos/{owner}/{repo}/releases/latest` returns | "the most recent non-prerelease, non-draft release", sorted by `created_at`, which is the date of the release's commit | [Get the latest release](https://docs.github.com/en/rest/releases/releases#get-the-latest-release) |
| Can a release be held back from "latest"? | Yes: `make_latest` on create or update takes `true` (the default for a new published release), `false` or `legacy`. Drafts and prereleases can never be latest | [Create a release](https://docs.github.com/en/rest/releases/releases#create-a-release) |
| Fields the app needs | `tag_name` (such as `v0.2.0`), `html_url` (the release page), `published_at`, `draft`, `prerelease`; `body` holds the notes in Markdown | same |
| The web link to the latest release | `https://github.com/<owner>/<repo>/releases/latest`. Measured: it answers 302 to `/releases/tag/<tag>` | [Linking to releases](https://docs.github.com/en/repositories/releasing-projects-on-github/linking-to-releases); measured |
| Size of the answer | 2,271 bytes for a release with short notes (measured on a public repository). It grows with the notes | measured |

### Headers

- **`User-Agent` is required.** "Requests with no `User-Agent` header will
  be rejected"; an invalid one gets 403. `URLSession` always sends one (the
  app name, build, CFNetwork and Darwin versions), so this is met without
  code. [Getting started](https://docs.github.com/en/rest/using-the-rest-api/getting-started-with-the-rest-api),
  [Troubleshooting](https://docs.github.com/en/rest/using-the-rest-api/troubleshooting-the-rest-api)
- **`X-GitHub-Api-Version: 2026-03-10`.** Without the header GitHub
  answers as `2022-11-28`, which is supported until 2028-03-10. A version
  lives at least 24 months after the next one. Send `2026-03-10`.
  [API versions](https://docs.github.com/en/rest/about-the-rest-api/api-versions)
- **`Accept: application/vnd.github+json`**, the header the docs use. Send
  it on every request, the same each time: measured, a conditional request
  without it got 200 instead of 304, because the ETag differs with the
  media type.

### The rate limit, and what a 304 costs

- **60 requests an hour, per IP address**, for unauthenticated requests:
  "Unauthenticated requests are associated with the originating IP
  address." [Rate limits](https://docs.github.com/en/rest/using-the-rest-api/rate-limits-for-the-rest-api)
- **A 304 is free only with a token.** The docs: a conditional request
  does not count against the primary rate limit if it returns 304, when
  "the request was made while correctly authorized with an `Authorization`
  header." [Best practices](https://docs.github.com/en/rest/using-the-rest-api/best-practices-for-using-the-rest-api)
- **Measured, without a token: every 304 counts.** Four conditional
  requests with the stored ETag each returned 304, and
  `x-ratelimit-remaining` fell by one each time (59, 58, then 55, 54, as
  other requests ran between). So an ETag does not keep the app inside the
  limit. It still saves the body and the decoding, so the app sends it.
- **The API's own cache header** is `cache-control: public, max-age=60`
  (measured). Asking more often than once a minute can only return the
  same answer.
- **Since 2025-05-08 GitHub has tightened unauthenticated limits** on the
  REST API, on HTTPS clones and on `raw.githubusercontent.com` downloads,
  citing scraping. The post gives no numbers for `raw`.
  [Changelog](https://github.blog/changelog/2025-05-08-updated-rate-limits-for-unauthenticated-requests/)

**What every launch and return costs.** One Apple TV in an evening of
switching between the browser and a video app might return 10 to 20
times an hour. Unbounded, that is a third of the hour's budget for one TV.
The budget is shared by everything on the household's IP address: other
Apple TVs with this app, scripts and tools that call the API without a
token, and on a carrier-grade NAT, the neighbours. The worst case is the
developer's own Mac: a UI test run relaunches the app for every test, and
the simulators share the Mac's IP with the TV.

**The floor is worth it.** With at most one request every 5 minutes per
device, one TV makes at most 12 an hour, and five busy TVs fit in 60. The
floor costs nothing the user can see: a release is not something that
needs noticing within a minute, and GitHub caches its answer for a minute
anyway. Five minutes also covers the quick back-and-forth case the owner
named. The check is also off in Debug builds and in UI tests (see
[Tests](#tests)), so test runs never reach GitHub.

**On 403 or 429**, GitHub sends `x-ratelimit-remaining: 0` and
`x-ratelimit-reset` (a Unix time), or `retry-after` for a secondary limit.
The app stores the later of the two and makes no request before it, Check
Now included. Measured headers on 2026-11-15: `x-ratelimit-limit: 60`,
`x-ratelimit-used`, `x-ratelimit-reset`.

### While the repository is private

- **The API answers 404**, "to avoid confirming the existence of private
  repositories" ([Troubleshooting](https://docs.github.com/en/rest/using-the-rest-api/troubleshooting-the-rest-api)).
  Measured on 2026-11-15 against this repository: 404.
- **A token in the app is not acceptable**, and a fine-grained read-only
  token would still be extractable from every build.
- So the check is useless until the flip. Ship the feed address empty
  until then (the check is off when it is empty, like
  `PHONE_REMOTE_LOADER_URL`), and set it in the commit that goes with the
  flip. A 404 is treated as "no answer": no notice, no error shown.

### A static feed instead

| Feed | Limit | Cache | Needs | Notes |
| --- | --- | --- | --- | --- |
| `api.github.com/.../releases/latest` | 60 an hour per IP; 304 counts (measured) | `max-age=60`, ETag | Nothing: works the day the repository is public | Only published, non-draft, non-prerelease releases; gives the release page and notes |
| A file in the repository through `raw.githubusercontent.com` (for example `.release-please-manifest.json` on `main`) | Unauthenticated downloads are limited since 2025-05; no published numbers | `max-age=300`, ETag, 304 (measured) | Nothing; the repository must be public | The manifest changes when the release PR merges, a minute before the release exists, so a link built from it can 404 briefly. The block list catalog already comes from this host |
| `latest.json` on GitHub Pages | No published request limit; "rate limits may apply" (429); 100 GB a month soft bandwidth; 10 builds an hour soft, none with an Actions deploy | `max-age=600`, ETag (measured on a Pages site) | A Pages deploy step in the release workflow | [Pages limits](https://docs.github.com/en/pages/getting-started-with-github-pages/github-pages-limits). On GitHub Free, Pages works for public repositories only (second-hand; see [Not verified](#not-verified)) |
| The planned public HTTPS page for the phone loader | Its host's | Its host's | The loader's host decided | [`remote.md`](../remote.md) names GitHub Pages of this repository as the likely place, so this is the row above |

**The choice:** start with the API, which needs nothing and gives the
release page. The app reads one address, `UPDATE_FEED_URL` in
`Config/App.xcconfig`, and parses the GitHub release shape. If the shared
IP ever bites, or once the loader is on Pages, the release workflow writes
the same JSON (`gh api repos/<owner>/<repo>/releases/latest`) to
`latest.json` on Pages and the address changes in one line. A fork changes
the address to its own repository the same way.

## 2. How others do it

| Who | What it asks | When | How it tells you | How it avoids nagging | Source |
| --- | --- | --- | --- | --- | --- |
| NuvioTVOS (a tvOS app, sideloaded or built with Xcode) | GitHub `releases/latest`, tag against the running version | At launch, at most once a day (as proposed) | A small notice you can dismiss, with the version and a QR code or link to the release page; Settings shows the current and the latest version | Skip This Version; a setting to turn it off; nothing downloaded | [Issue #325](https://github.com/bobsupra/NuvioTVOS/issues/325), opened and closed as done 2026-10-24. The code itself was not read |
| GHKit (a Swift library for tvOS, iOS and macOS apps released on GitHub; used by the tvOS app TVGemist) | The app's GitHub releases | Daily by default, from `viewDidLoad` | A prompt: "New release available", "You are %i releases behind" | The interval | [GHKit](https://github.com/4np/GHKit). Old (Swift 4) |
| Stats (macOS, from GitHub) | Its own server first, then `api.github.com/repos/<repo>/releases/latest`; `tag_name` against `"v" + CFBundleShortVersionString` | On its schedule | Its updater window | | [`Updater.swift`](https://raw.githubusercontent.com/exelban/stats/master/Kit/plugins/Updater.swift) |
| Sparkle (macOS) | An appcast feed the developer hosts | Every 86,400 s by default, at least an hour apart; at launch or when the user returns to the app | An alert, or "gentle reminders": a title bar button, a Dock badge, a notification | Skip (never this version again), Dismiss (remind later), Install; automatic checks are off until the user agrees, which Sparkle asks on the second launch | [Customization](https://sparkle-project.org/documentation/customization/), [Gentle reminders](https://sparkle-project.org/documentation/gentle-reminders/), [`SPUUserUpdateChoice`](https://sparkle-project.org/documentation/api-reference/Enums/SPUUserUpdateChoice.html) |
| Siren (App Store apps, iOS and tvOS 17+) | The App Store listing | `immediately` (every launch), `daily` or `weekly`; the default rules are daily | An alert: force (1 button), option (Update, Next time), skip (Update, Next time, Skip this version), or none so the app draws its own | Default rules: daily, with Skip; waits a day after the listing changes, since the binary reaches the CDN later | [Siren](https://github.com/ArtSabintsev/Siren), [`Rules.swift`](https://raw.githubusercontent.com/ArtSabintsev/Siren/master/Sources/Models/Rules.swift) |
| AltStore sources | A JSON file the developer hosts: per app a `versions` array (newest first) with `version`, `buildVersion`, `date`, `localizedDescription`, `downloadURL`, `minOSVersion` | AltStore refreshes its sources | Updates in AltStore, not in the app | Hides an update the device's OS cannot run | [Make a source](https://faq.altstore.io/developers/make-a-source). The format names only iOS |

What they agree on: compare the tag with `CFBundleShortVersionString`,
never download or install anything, link to the release page, offer Skip
This Version, and keep a place in Settings that shows both versions and
turns the check off. Sparkle and Siren show at most daily by default.

**AltStore and SideStore on tvOS.** AltServer's release notes say it
installs to Apple TVs on tvOS 9.3 or later, from a Mac only, after the TV
is paired with Xcode ([AltServer notes](https://faq.altstore.io/release-notes/altserver)).
There is no AltStore app on the TV, and a source's format names only iOS.
An atvloadly issue reports that with the tvOS 26.4 betas, Apple TVs
stopped showing up in several sideloading tools
([#86](https://github.com/bitxeno/atvloadly/issues/86)). Not tried here.

## 3. Getting a new version onto an Apple TV

**Xcode, the path the README describes.** Pair the TV once: Mac and TV on
the same network, Window > Devices and Simulators in Xcode, Settings >
Remotes and Devices > Remote App and Devices on the TV, then Pair and the
code ([Xcode Help](https://help.apple.com/xcode/mac/current/en.lproj/devbc48d1bad.html)).
Then `git pull`, build, install. Installing over the existing app with the
same bundle id and team keeps its data (standard behaviour, not measured
for this note); deleting the app first loses it.

**A free Apple account (Personal Team):** Apple says up to 10 App IDs and
3 devices, each expiring after 7 days, up to 3 apps per device, and
"Provisioning profiles that enable apps to be installed on a device will
expire 7 days from issuance. You'll need to rebuild and reinstall your app
to your device after expiration."
([Compare memberships](https://developer.apple.com/support/compare-memberships/))
This app needs two App IDs (the app and Top Shelf). There is a larger
problem: an Apple engineer on the forums says App Groups needs a paid
team, and other threads say the same of iCloud
([forum](https://developer.apple.com/forums/thread/834802)). This app's
Top Shelf needs an App Group and its sync needs iCloud key-value storage
(README, Names), so a free account cannot sign today's build. A
free-account build would need both entitlements left out, through
`Config/Local.xcconfig`. Not tried.

**A paid membership:** profiles last a year, and a team can register 100
Apple TVs a membership year for Ad Hoc builds
([Devices](https://developer.apple.com/help/account/devices/devices-overview)).
An Ad Hoc `.ipa` signed by the owner would install only on TVs the owner
registered, so it suits friends, not the public.

**Nothing better exists for strangers:**

- **TestFlight internal testing** needs every tester to be a user of the
  owner's App Store Connect team, up to 100 per group; builds last 90 days
  ([Internal testers](https://developer.apple.com/help/app-store-connect/test-a-beta-version/add-internal-testers)).
  The upload also goes through App Store Connect's processing, where a
  private-API finding could stop it (not tried).
- **Apple Configurator** prepares and updates Apple TVs and adds profiles.
  Adding an `.ipa` to an Apple TV with it is described only by third
  parties, and the `.ipa` still has to be signed for that TV. A forum
  thread reports pairing trouble since tvOS 26.4
  ([forum](https://developer.apple.com/forums/thread/841129)).
- **Re-signing tools** (Sideloadly, atvloadly, AltServer) install an
  `.ipa` signed with the user's own account, free accounts with the
  7 day limit. They would need a published `.ipa`, which means a macOS
  build in CI and shipping a GPL-3.0 binary
  ([`THIRD_PARTY_NOTICES.md`](../../THIRD_PARTY_NOTICES.md)). Out of scope
  for a source-only channel.

**What the notice points to:** the release page (`html_url`), as a QR code
for the phone, and Send to Phone when a phone is paired. The release page
has the notes; the install guide's Updating section says how to build the
new version. The TV shows no Markdown notes itself: they are long, and the
TV cannot act on them.

## 4. Versioning

### release-please for a project below 1.0

| Option | What it does | For this project |
| --- | --- | --- |
| `bump-minor-pre-major` | A breaking change (`!` or `BREAKING CHANGE:`) bumps the minor while the version is below 1.0.0 | **true.** Without it, the first `feat!:` makes 1.0.0 |
| `bump-patch-for-minor-pre-major` | `feat` bumps the patch below 1.0.0 | **false.** Then `fix` makes 0.1.1 and `feat` 0.2.0, so the minor says "new things". The other reading (minor means breaking, as Cargo treats 0.x) carries no signal here: 298 `feat` commits and one `!` in the last two weeks, and data changes ship without a marker |
| `release-type: simple` | Keeps `version.txt` and `CHANGELOG.md` | Enough; the Xcode version comes through `extra-files` |
| `extra-files` with `"type": "generic"` | Replaces the version on any line marked `x-release-please-version`; the regex is `major.minor.patch` with optional prerelease and build parts | `Config/Version.xcconfig` |
| `include-component-in-tag: false` | Tags as `v<version>` | Tags `v0.1.0`, `v0.2.0` |
| `changelog-sections` | Which commit types appear in the notes | `feat`, `fix`, `perf` shown; `docs`, `test`, `chore`, `refactor` hidden |

Sources: [manifest releaser](https://github.com/googleapis/release-please/blob/main/docs/manifest-releaser.md),
[customizing](https://github.com/googleapis/release-please/blob/main/docs/customizing.md),
[generic updater](https://raw.githubusercontent.com/googleapis/release-please/main/src/updaters/generic.ts).

`Config/Version.xcconfig`, included from `Config/App.xcconfig`:

```
MARKETING_VERSION = 0.1.0 // x-release-please-version
CURRENT_PROJECT_VERSION = 1
```

`//` starts a comment in an xcconfig, so the marker does not reach the
value. The 8 lines in `project.pbxproj` that set `MARKETING_VERSION`
(`1.0.0` at project level, `1.0` for the UI tests) and
`CURRENT_PROJECT_VERSION` (`1`) have to go: a build setting in the project
file wins over the xcconfig it is based on. Both Info.plists already read
`$(MARKETING_VERSION)` and `$(CURRENT_PROJECT_VERSION)`, so the app and Top
Shelf stay equal, as an extension's version must match its app's.

`CURRENT_PROJECT_VERSION` stays `1` and nothing bumps it. Nothing reads it
for distribution, and the commit in `build-info.json` already tells builds
apart. Apple's archived key reference wants a build version whose first
number is above zero, so `0.1.0` would be a poor build number
([Info.plist keys, archived](https://developer.apple.com/library/archive/documentation/General/Reference/InfoPlistKeyReference/Articles/CoreFoundationKeys.html)).
If TestFlight ever happens it needs a rising number; that is the time to
add one.

### Making releases without a Mac

`googleapis/release-please-action` runs on `ubuntu-latest`. On each push to
`main` it updates one release PR (version, `CHANGELOG.md`, the xcconfig
line). Merging that PR tags the commit and creates the GitHub release with
that version's changelog section as its notes. GitHub attaches the source
archives itself. Nothing is compiled, so no macOS runner is needed
([action](https://github.com/googleapis/release-please-action)).

What the playground's earlier releases learned, in short:

- It needs `contents: write` and `pull-requests: write` in that workflow's
  own `permissions:` block, the repository default token left read-only,
  and the setting "Allow GitHub Actions to create and approve pull
  requests". Pin the action to a commit SHA. Releases made with
  `GITHUB_TOKEN` start no other workflow.
- **Bootstrap at 0.1.0 by hand.** At the flip, set
  `.release-please-manifest.json` to `{".": "0.1.0"}` and create the
  `v0.1.0` release yourself (`gh release create v0.1.0 --notes …`), with
  one paragraph saying it is the first public release. release-please then
  counts from that tag; without it the first notes would list 1,314
  commits back to Webby's first one.
- **Merge one release PR at a time**, and wait for the job between merges.
- **The merge gate.** `mise run gate` is the only way a branch reaches
  `main` (AGENTS.md). A release PR merged on GitHub skips it. Either merge
  it through the gate (`mise run gate -- release-please--branches--main`,
  a real merge commit) or write down that a version-and-changelog-only PR
  is the exception.
- **A lint check** that `Config/Version.xcconfig` and
  `.release-please-manifest.json` name the same version, so a hand edit to
  one fails `mise run lint`.

### Reading and comparing versions

- The running version is `Bundle.main` `CFBundleShortVersionString`, which
  `SettingsView.shortVersion` already reads.
- The latest is `tag_name` without its leading `v`.
- Compare as three integers, never as strings: `0.10.0` is newer than
  `0.9.9`. A missing patch counts as 0 (`0.2` equals `0.2.0`).
- Anything that does not parse, either side, means no notice. A fork with
  its own scheme then stays quiet rather than nagging.
- A running version above the latest (the owner's builds from `main`
  after a bump, or a branch) means no notice.
- Prereleases never come from this endpoint. If the feed ever changes,
  `draft` or `prerelease` true is ignored too.

## 5. The recommended design

### Where it lives

- **`Packages/BrowserCore`: `UpdateCheck`**, with no networking and no
  UIKit: the version parser and comparison, "is a request due", the
  response handling (200, 304, 403, 404, 429 and their headers in, new
  state out) and the notice policy. All of it is pure and tested on the
  Mac.
- **`Browser/Store/UpdateChecker.swift`**, the thin app part: one request
  through `URLSessionConfiguration.browserEphemeral`, the stored state in
  `UserDefaults`, and the hooks.
- **The feed address** is `UPDATE_FEED_URL` in `Config/App.xcconfig`,
  passed through Info.plist as `WBUpdateFeedURL` and read in `AppInfo`,
  like `PHONE_REMOTE_LOADER_URL`. Empty means the check is off: Debug
  builds, a fork that wants none, and the time before the flip.

### When it runs

- At launch and on `willEnterForegroundNotification`, which the block
  lists and the phone remote already observe.
- Only when Check for Updates is on, the feed address is set, at least
  5 minutes have passed since the last request, and the stored retry time
  has passed.
- Settings > About > Check Now ignores the 5 minutes, not the retry time.
- Never from a UI test: the check is off when the feed address is empty,
  and a launch flag `-WBUpdateFeedURL <address>` points it at the test
  server for the tests that need it.

### What is stored

App-wide in `UserDefaults`, not per profile and not in iCloud. A few
hundred bytes:

| Key | Holds |
| --- | --- |
| `updates.lastRequest` | When the last request was made |
| `updates.etag` | The ETag of the last 200 |
| `updates.latest` | The latest release seen: version, release page address, published time |
| `updates.retryAfter` | No request before this time (from a 403 or 429) |
| `updates.noticeShown` | The version the toast last showed and the local date it showed |
| `updates.skipped` | The version the user skipped |
| `updates.lastRunVersion` | The version of the last launch, for What's New |

`updates.latest` and `updates.noticeShown` clear when the running version
reaches the latest. Nothing names a page, a tab or a profile, so private
tabs change nothing here.

### When the notice shows

The owner's rule, made exact:

1. The latest version is newer than the running one, and it is not the
   skipped version.
2. It has not shown today for this version (the TV's local calendar date,
   not 24 hours: a TV used at 20:00 each evening would otherwise miss
   every other day by minutes).
3. A newer version than the one last shown shows at once, even on a day
   something already showed.
4. The moment is right: a page or a start page is in front. Not over the
   native player, an alert, the profile picker or the PIN pad. If the
   answer arrives at a wrong moment, it waits for the next return or the
   next page load.

### What it looks like (DESIGN.md)

**The toast.** DESIGN.md's toasts report a result and never ask; the three
hints use a 6 s toast. The notice is a report, so it is a 6 s toast, with
no button:

> Version 0.3.0 is out. Settings > About shows how to update.

Turkish (a draft for the owner): "0.3.0 sürümü çıktı. Nasıl güncelleneceği
Ayarlar > Hakkında'da."

**Settings, first page.** The About row's value is the version, as today.
With an update it reads "Update Available".

**Settings > About**, a list panel with `info.circle.fill`:

| Row | Value or action | Explanation under the picture |
| --- | --- | --- |
| Version | `0.1.0 (1), a1b2c3d4e5f6 2026-11-15T…` (today's row) | |
| Latest Version | `0.3.0`, "Up to Date", "Not Checked Yet" or "Couldn't Check" | When GitHub was last asked |
| Update Available | Pushes the update page; shown only when newer | |
| Check for Updates | On or Off | "Asks GitHub for the newest version when the app opens. GitHub sees this Apple TV's IP address. Nothing about your pages is sent." |
| Check Now | Button | |

**The update page**, pushed from Update Available. It follows "A pushed
page looks like the page that pushed it", with its picture replaced the way
Website Settings shows its site:

- The leading plate holds a QR code of the release page
  (`PageQRCodeView`'s code), and under it in Callout "Version 0.3.0".
- The explanation: "Scan with your iPhone to read what's new and how to
  update. You build the new version on a Mac with Xcode, as before."
- Rows: Send to Phone (when a phone is paired), and Skip This Version. Skip asks nothing; the version comes back only if
  a newer one appears.

Draft Turkish row names: Latest Version "En Yeni Sürüm", Up to Date
"Güncel", Update Available "Güncelleme Var", Check for Updates
"Güncellemeleri Denetle", Check Now "Şimdi Denetle", Skip This Version "Bu
Sürümü Atla".

### The setting and its default

**Check for Updates, on by default.** Reasons: the people who build this
app from GitHub already chose GitHub; the app already asks
`raw.githubusercontent.com` for the block list catalog by default, so
GitHub sees the TV's IP address either way; and without the check, users
of a source-only app stay on old builds without knowing. Sparkle asks on
the second launch instead. The owner decides; if the answer is "ask", the
question is a one-time alert on the second launch, as Sparkle's is.

### What it sends, and the privacy line

One `GET` to `api.github.com`, with the app's user agent (app name, build,
CFNetwork and Darwin versions), `Accept`, `X-GitHub-Api-Version` and the
stored ETag. No cookies, no token, nothing about pages, tabs, profiles or
the phone.

The row for [`privacy.md`](../privacy.md#requests-the-app-makes-itself):

| Request | When | Goes to | Private tab |
| --- | --- | --- | --- |
| Update check | At launch and each return to the front, at most once every 5 minutes, while Settings > About > Check for Updates is on; and Check Now | `api.github.com`: this repository's latest release. The app's user agent and the last answer's ETag; no cookies | not per tab |

And the sentence under the table: "Because it runs at every return to the
front, GitHub can see roughly when this Apple TV's browser is in use, as
well as its IP address and the app's version." That is the cost of the
owner's every-launch rule over a daily check, and the reason the setting
exists. GitHub's handling of what it logs is in its
[privacy statement](https://docs.github.com/en/site-policy/privacy-policies/github-general-privacy-statement).

### Tests

Swift Testing in `BrowserCore`, each saying why:

- `0.10.0` is newer than `0.9.9`: string order would miss every release
  after 0.9.
- `v0.2.0`, `0.2.0` and `0.2` parse; `nightly`, an empty tag and
  `0.2.0-beta.1` do not, and give no notice: a fork's own tags never nag.
- A running version above the latest gives no notice: the owner's builds
  from `main` stay quiet.
- No request within 5 minutes of the last; Check Now bypasses that but not
  a retry time; a 403 or 429 with `x-ratelimit-reset` or `retry-after`
  stores it: the shared IP budget.
- A 304 keeps the stored latest; a 404 changes nothing and shows nothing:
  the repository before the flip.
- The notice: first sight shows; the same version the same local day does
  not; the next local day does, even 23 hours later; a newer version shows
  at once; a skipped one never; reaching the latest clears it.
- The request carries the same `Accept` and the stored ETag: without the
  same `Accept`, GitHub answers 200 (measured).

A UI test with `-WBUpdateFeedURL` against the test server (a newer release
in the GitHub shape): the toast shows, About shows Update Available, Skip
This Version hides it, and a second launch the same day shows no toast.

A lint check: the xcconfig version equals the release-please manifest.

## More of the same kind, ranked

The owner asked what else of this kind should be done before the public
release. Ranked by what a stranger who builds the app needs first:

1. **Versions and the first release** (section 4). Everything else here
   names a version. Small.
2. **An install guide**, `docs/install.md`, from the README's build steps:
   Xcode and its pairing, a paid and a free account (7 days, 3 apps, and
   the App Group and iCloud entitlements a free account cannot sign, with
   the switch that leaves them out), the block lists step, and an Updating
   section: `git pull`, build, install over the old app with the same
   bundle id so the data stays. Small to medium; the free-account switch is
   the medium part and needs a try on a free account.
3. **The update check** (section 5). Medium.
4. **Release notes that warn about data.** The app makes breaking changes
   without migrations (AGENTS.md). A release whose changes reset settings
   or data says so in its notes, first line. A commit footer such as
   `Data: …` that a changelog section picks up would make it routine.
   Small.
5. **About: version, build and commit.** Mostly there: the Version row
   already shows `0.1.0 (1)` and the commit and build time from
   `build-info.json`. Add Latest Version (section 5), the source address as
   a QR code, and the licence line (a built app is GPL-3.0 as a whole).
   Small.
6. **Send Feedback.** Settings > About > Send Feedback shows a QR code of
   `https://github.com/<owner>/<repo>/issues/new` with `template`, `title`
   and `body` filled in: the version, build, commit and tvOS version.
   GitHub fills an issue from those query parameters, and an overlong URL
   gets 414 ([creating an issue from a URL](https://docs.github.com/en/issues/tracking-your-work-with-issues/using-issues/creating-an-issue#creating-an-issue-from-a-url-query)).
   Never the diagnostics log: it holds addresses of normal tabs, and a QR
   code holds under 3 KB anyway. The user attaches the log by hand
   if they choose. Needs an issue form in `.github/ISSUE_TEMPLATE/`. Small.
7. **What's New after an update.** When `updates.lastRunVersion` differs
   from the running version, a 6 s toast "Updated to 0.3.0" and a What's
   New row in About showing that version's section of a bundled
   `CHANGELOG.md`, read on the TV with no request. Small to medium.
8. **The CHANGELOG framed.** One paragraph at the top: 0.1.0 is the first
   public release, and the history before it is in git. The playground's
   flatbuffers release found that generated notes inherit
   pre-publication history and read as migrations. Very small.
9. **`SECURITY.md` and private vulnerability reporting.** The app runs
   third-party code (userscripts, extensions) and a LAN server (the phone
   remote). Private reporting can be turned on only after the repository
   is public. Very small.
10. **The existing pre-public list** in the roadmap: the history check,
    recreating the GitHub repository, gitleaks and trufflehog over the
    history, `/security-review`, the sweep for folder paths and device
    names, and least-privilege Actions. The release-please workflow is the
    first Actions workflow, so the Actions item now applies.
11. **The testing flags in Release builds.** The roadmap says a build
    handed to anyone else compiles them out. With source distribution
    nobody is handed a build: each user builds their own, and only their
    own paired Mac can pass a launch argument. Worth the owner's second
    look; the conservative answer is still to compile `-WBAgentAccess`
    and `-WBInspectable` out of Release unless a local xcconfig turns them
    on.

## Not verified

- Whether a free Apple account can sign this app's tvOS build at all. The
  App Group and iCloud limits come from Apple's forums, not a capability
  table: the table's marks did not come through in text, and nothing was
  tried with a free account.
- Whether tvOS needs Developer Mode turned on for an Xcode build. Apple's
  page did not load as text.
- That installing a new build over the old one keeps the app's data. It is
  the normal behaviour for the same bundle id and team; not measured for
  this note.
- That GitHub Pages works only for public repositories on GitHub Free:
  second-hand sources quote GitHub's line; GitHub's page was not read.
- `raw.githubusercontent.com`'s unauthenticated limit: GitHub published no
  number.
- NuvioTVOS's notice as built: only the issue was read, not the code.
- Whether App Store Connect processing would reject this app for TestFlight
  internal testing.
- Apple Configurator adding an `.ipa` to an Apple TV: third-party
  descriptions only.
- Whether AltServer still reaches Apple TVs on tvOS 26.4 and later.

## Sources

GitHub:

- [Get the latest release](https://docs.github.com/en/rest/releases/releases#get-the-latest-release),
  [Create a release](https://docs.github.com/en/rest/releases/releases#create-a-release)
- [Rate limits for the REST API](https://docs.github.com/en/rest/using-the-rest-api/rate-limits-for-the-rest-api)
- [Best practices: conditional requests](https://docs.github.com/en/rest/using-the-rest-api/best-practices-for-using-the-rest-api)
- [Getting started: User-Agent](https://docs.github.com/en/rest/using-the-rest-api/getting-started-with-the-rest-api),
  [Troubleshooting: 404 for private resources](https://docs.github.com/en/rest/using-the-rest-api/troubleshooting-the-rest-api)
- [API versions](https://docs.github.com/en/rest/about-the-rest-api/api-versions)
- [Updated rate limits for unauthenticated requests, 2025-05-08](https://github.blog/changelog/2025-05-08-updated-rate-limits-for-unauthenticated-requests/)
- [GitHub Pages limits](https://docs.github.com/en/pages/getting-started-with-github-pages/github-pages-limits)
- [Linking to releases](https://docs.github.com/en/repositories/releasing-projects-on-github/linking-to-releases)
- [Creating an issue from a URL query](https://docs.github.com/en/issues/tracking-your-work-with-issues/using-issues/creating-an-issue#creating-an-issue-from-a-url-query)
- [GitHub General Privacy Statement](https://docs.github.com/en/site-policy/privacy-policies/github-general-privacy-statement)

release-please:

- [release-please-action](https://github.com/googleapis/release-please-action)
- [Manifest releaser](https://github.com/googleapis/release-please/blob/main/docs/manifest-releaser.md),
  [Customizing](https://github.com/googleapis/release-please/blob/main/docs/customizing.md),
  [generic updater](https://raw.githubusercontent.com/googleapis/release-please/main/src/updaters/generic.ts)

Apple:

- [Compare memberships](https://developer.apple.com/support/compare-memberships/)
- [Devices overview](https://developer.apple.com/help/account/devices/devices-overview)
- [Add internal testers](https://developer.apple.com/help/app-store-connect/test-a-beta-version/add-internal-testers)
- [Pair a wireless device with Xcode](https://help.apple.com/xcode/mac/current/en.lproj/devbc48d1bad.html)
- [Information Property List Key Reference (archived)](https://developer.apple.com/library/archive/documentation/General/Reference/InfoPlistKeyReference/Articles/CoreFoundationKeys.html)
- Forums: [App Groups and a personal team](https://developer.apple.com/forums/thread/834802),
  [Apple Configurator and Apple TV](https://developer.apple.com/forums/thread/841129)

Other projects:

- [NuvioTVOS issue #325](https://github.com/bobsupra/NuvioTVOS/issues/325)
- [GHKit](https://github.com/4np/GHKit)
- [Stats, `Updater.swift`](https://raw.githubusercontent.com/exelban/stats/master/Kit/plugins/Updater.swift)
- Sparkle: [customization](https://sparkle-project.org/documentation/customization/),
  [gentle reminders](https://sparkle-project.org/documentation/gentle-reminders/),
  [`SPUUserUpdateChoice`](https://sparkle-project.org/documentation/api-reference/Enums/SPUUserUpdateChoice.html)
- Siren: [README](https://github.com/ArtSabintsev/Siren), [`Rules.swift`](https://raw.githubusercontent.com/ArtSabintsev/Siren/master/Sources/Models/Rules.swift)
- AltStore: [Make a source](https://faq.altstore.io/developers/make-a-source),
  [AltServer release notes](https://faq.altstore.io/release-notes/altserver)
- [atvloadly](https://github.com/bitxeno/atvloadly), [issue #86](https://github.com/bitxeno/atvloadly/issues/86)
