<p align="center">
  <img src="docs/icon.png" width="320" alt="The app icon: a blue compass dial on a navy tile">
</p>

# Web Browser for Apple TV

A web browser for Apple TV that you build from source and install on your
own TV, with tabs, ad blocking, a phone remote and the system's video
player.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/start-page-dark.avif">
  <img src="docs/images/readme/start-page-light.avif" alt="The start page: the toolbar over a row of favourite sites and Frequently Visited">
</picture>

It runs on the WebKit that ships with tvOS, loaded at run time, because the
tvOS SDK has no WebKit headers. That is private API, so the App Store would
not take it: you build it with Xcode and install it yourself
([Install](#install)). It needs tvOS 26 or later. All testing so far ran on
tvOS 27.2; nothing has run on tvOS 26 yet.

The app is in English, Turkish, German, French, Spanish, Italian,
Portuguese (Brazil), Dutch, Russian, Japanese, Korean and Chinese
(Simplified). It follows the Apple TV's language, or the one you pick in
Settings > General > App Language, and a phone gets the phone remote in
its own language. The translations use Apple's own terms, and no native
speaker has reviewed them yet; corrections are welcome.

## Install with an AI agent

If you use an AI coding agent such as Claude Code, Codex or Cursor, paste
this prompt into it on your Mac:

```text
Clone https://github.com/emindeniz99/appletv-browser
and follow its docs/install-with-an-agent.md
to build Web Browser and install it on my Apple TV.
Ask me before each step that needs me.
```

The agent checks the Mac, installs the pinned tools, makes the
[distribution build](#building-for-someone-else) and installs it. It stops
for what only you can do: sign in to Xcode with your Apple account, choose
the team and a bundle id, pair the TV and answer password dialogs. It never
asks for your passwords. You still need what
[What you need](#what-you-need) lists.
[`docs/install-with-an-agent.md`](docs/install-with-an-agent.md) holds the
steps; to do them yourself, see [Install](#install).

## Features

### The start page

A new tab opens on the start page: the video you left in Continue
Watching, your favourites, the pages you sent from your phone, Frequently
Visited, Save for Later and Recently Closed. Settings > Search turns each
shelf off and changes their order. The app opens on the tab you left.

### The toolbar and the sidebar

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/toolbar-sidebar-dark.avif">
  <img src="docs/images/readme/toolbar-sidebar-light.avif" alt="A page with the toolbar raised and the sidebar listing the open tabs">
</picture>

Press Play/Pause to raise the toolbar over the page: Back and Forward,
the address field with the page menu, Share, New Tab and All Tabs. Press
it again for the sidebar, with the open tabs, private tabs, Bookmarks,
Save for Later, History and Settings. The page menu has page zoom (kept
per site), Reader, Dark Pages, Hide Distracting Items, Clear Overlays,
Find on Page, Top and Bottom, Block Ads on This Site, Request Desktop
Website and the site's own settings.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/all-tabs-dark.avif">
  <img src="docs/images/readme/all-tabs-light.avif" alt="All Tabs: a grid of page pictures, four to a row">
</picture>

All Tabs shows every tab as a picture of its page, with Reopen Closed Tab
and Close All Tabs. Private tabs keep nothing after they close.

### Smart focus and the pointer

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/smart-focus-dark.avif">
  <img src="docs/images/readme/smart-focus-light.avif" alt="Smart focus: a highlight around a link on a page">
</picture>

Smart focus moves a highlight from link to link, as tvOS moves focus
between buttons. A swipe or an arrow goes to the next link, button, field
or video that way, and the page scrolls when nothing is left in that
direction. Select clicks. With Settings > Siri Remote > Text in Pictures
on, smart focus also reads text drawn in pictures and canvases, such as a
game's menu.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/pointer-dark.avif">
  <img src="docs/images/readme/pointer-light.avif" alt="The pointer over a page">
</picture>

For a site that needs a mouse, switch that site to the pointer in the
page menu (Pointer Mode). The pointer follows the Siri Remote's touch
surface or its clickpad's edges, scrolls what is under it and can drag.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/link-menu-dark.avif">
  <img src="docs/images/readme/link-menu-light.avif" alt="The link menu over a page: Open in New Tab, Open in New Private Tab, Add Bookmark, Remove from Save for Later, Share, Use Pointer">
</picture>

Hold Select on a link for its menu: Open in New Tab, Open in New Private
Tab, Add Bookmark, Save for Later and Share.

### Reader and Read Aloud

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/reader-dark.avif">
  <img src="docs/images/readme/reader-light.avif" alt="Reader showing an article, with the title it is reading aloud highlighted">
</picture>

Reader shows an article alone, in the app's type, in Automatic, Light,
Sepia, Gray or Dark. Read Aloud reads it to you and marks the paragraph it
is on; Play/Pause pauses it. A site can open in Reader every time.

### Video in the system player

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/player-dark.avif">
  <img src="docs/images/readme/player-light.avif" alt="A page's video in the system player, with a subtitle line">
</picture>

Choose Play Video in the toolbar to watch a page's video in tvOS's own
player, or set When You Start a Video to open every video there. The
page's subtitles come along in your caption style.
You get playback speeds, a subtitle delay, Picture in Picture, and the
position you stopped at, which Continue Watching shows on the start page.
A subtitle file can come from your phone.

### The phone remote

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/phone-remote-dark.avif">
  <img src="docs/images/readme/phone-remote-light.avif" alt="The TV showing a page, beside an iPhone showing the phone remote in Safari, just paired">
</picture>

Turn on Settings > Phone Remote and scan its QR code with your phone. The
phone's browser becomes a trackpad and a keyboard for the TV, with no app
to install. It also edits favourites, bookmarks, settings, profiles and
filters, backs up and restores a profile, and sends the TV's page to the
phone. Each phone pairs once, and its messages are encrypted. The remote
stays off until you turn it on, and the phone must be on the TV's
network.

### Profiles and the PIN

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/profiles-dark.avif">
  <img src="docs/images/readme/profiles-light.avif" alt="The profile picker: Who's browsing?">
</picture>

Up to five profiles, each with its own sign-ins, history, bookmarks,
settings and add-ons, and a Guest profile that keeps nothing. With one
profile, nothing about profiles shows.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/pin-dark.avif">
  <img src="docs/images/readme/pin-light.avif" alt="A profile's PIN pad with two digits typed">
</picture>

A profile can have a four-digit PIN. The PIN keeps one person out of
another's profile; it does not encrypt the profile's data.

### Ad blocking, userscripts and extensions

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/ad-blocking-dark.avif">
  <img src="docs/images/readme/ad-blocking-light.avif" alt="Settings > General > Ad Blocking with its lists and their rule counts">
</picture>

The app blocks ads and trackers with uBlock Origin's and AdGuard's
lists, EasyList and EasyPrivacy among them, compiled into WebKit's
content rules on the TV. It also runs their cosmetic rules and scriptlets.
You can choose the lists, add one by its address, write your own rules
(My Filters), and hide an element on a site. Answer Cookie Banners
refuses cookie banners for you, and links lose their tracking
parameters.

Userscripts install from a `.user.js` address, as in a userscript
manager, and get the common `GM_` functions such as
`GM_xmlhttpRequest`. Extensions work in part: WebKit's own extension
support is not in tvOS, so the app hosts a small part of the
WebExtensions API itself, enough for extensions that are mostly content
scripts
([`docs/userscript-compat.md`](docs/userscript-compat.md),
[`docs/extension-compat.md`](docs/extension-compat.md)).

### Save for Later

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/save-for-later-dark.avif">
  <img src="docs/images/readme/save-for-later-light.avif" alt="The Save for Later list with unread pages marked">
</picture>

Save for Later is Safari's Reading List for the TV. Save a page from
Share or a link from its menu. Unread pages show on the start page, and
the full list opens from the sidebar.

### And more

- Dark Pages, per site or for every site, on WebKit's own colour filter.
- Bolder Text and Hide Sticky Bars, per site or for every site.
- PDFs open in the app's own reader (PDF.js).
- Sign-in fields work with the iPhone's password AutoFill.
- Share shows a QR code of the page, or sends it to a paired phone.
- Siri opens a favourite, a website, a search or a private tab.
- Top Shelf shows your favourites and Continue Watching.
- With iCloud, each profile's settings, bookmarks and block list choices
  reach your other Apple TVs. History and tabs stay on the TV.
- Seven search engines, and your own with keywords.

### Links into the app

Another app on the Apple TV, such as a launcher, opens a page or a search
in the browser with a link:

| Link | Opens |
| --- | --- |
| `appletvbrowser://open?url=<address>` | The address, percent-encoded. Only `http` and `https` pages open. With `&resume=1`, the page's video plays from where it stopped, as from Continue Watching. |
| `appletvbrowser://search?q=<words>` | A search for the words, percent-encoded, with the search engine of the profile in front. |

The page opens in the tab on the start page, or else in a new tab. While
the profile picker is up, it waits for the profile chosen next; a profile
with a PIN opens it only after the PIN. Any other link, or an `open`
address that is not a web page, opens nothing. From the Mac, in a
simulator:

```bash
xcrun simctl openurl <sim-udid> "appletvbrowser://open?url=https%3A%2F%2Fexample.com%2F"
xcrun simctl openurl <sim-udid> "appletvbrowser://search?q=weather%20today"
```

An app opens them with `UIApplication.shared.open(_:)`. tvOS has no
Shortcuts app. On the iPhone, the phone remote's Open on TV Shortcut sends
a link to the TV ([`docs/remote.md`](docs/remote.md#shared-links)), and
Siri's App Shortcuts are listed in [`docs/engine.md`](docs/engine.md#siri).

## Install

The app is not in the App Store: it loads WebKit, which is not public API
on tvOS. You build it from this repository with Xcode and install it on
your own Apple TV. An AI coding agent can do the steps below for you:
see [Install with an AI agent](#install-with-an-ai-agent).

### What you need

- A Mac with the Xcode named in `.xcode-version` (27.2, with the tvOS 27.2
  SDK), and [mise](https://mise.jdx.dev) for the tools (Bun and uv; see
  [Toolchain](#toolchain)). The first `mise run pdfjs` downloads PDF.js
  from npm.
- An Apple TV with tvOS 26 or later, on the same network as the Mac.
- An Apple account signed in to Xcode (Xcode > Settings > Accounts):
  - **A paid Apple Developer Program membership** builds everything:
    Top Shelf, iCloud sync and one set of data per tvOS user. A build lasts
    a year before it must be installed again.
  - **A free Apple account** (a Personal Team) builds the app without
    those three, with the switch below. Apple's limits for it: a build
    stops opening 7 days after it was signed, so you build and install
    again each week; at most 3 devices; at most 10 App IDs in 7 days (this
    app uses two: the app and Top Shelf); at most 3 of your apps on one
    device ([Apple](https://developer.apple.com/support/compare-memberships/)).

### Steps

1. Clone the repository and, inside it, run `mise trust && mise install`.
2. Copy `Config/Local.xcconfig.example` to `Config/Local.xcconfig` (git
   ignores it). Set `DEVELOPMENT_TEAM` to your team ID and
   `APP_BUNDLE_ID` to an id of your own, such as `org.example.tv`
   ([Names](#names)).
3. With a free account, also add `WB_FREE_ACCOUNT = YES` to that file
   ([A free Apple account](#a-free-apple-account)).
4. Run `mise run blocklists` once, and again whenever you want newer block
   lists in the app. It fetches the filter lists, converts them and writes
   `Browser/Resources/Blocklists/` (about 49 MB, ignored by git).
   The build stops with an error while that folder is missing, and the app
   then blocks offline from the first launch. See
   [`docs/testing.md`](docs/testing.md#block-lists).
5. Run `mise run pdfjs`. It installs PDF.js, the PDF reader's engine, with
   Bun (from `mise install`) from `Vendor/pdfjs/bun.lock`, and copies it
   into `Browser/Resources/PDFjs.bundle/` (4 MB, ignored by git). The build
   stops with an error while that folder is missing or holds another
   version; run it again after a `git pull` that changes the lockfile.
   `scripts/xcodebuild.sh` runs it for you before each build it makes.
6. Pair the Apple TV with Xcode: on the TV, open Settings > Remotes and
   Devices > Remote App and Devices; on the Mac, open Window > Devices and
   Simulators in Xcode, choose the TV, press Pair and type the code the TV
   shows.
7. Build and install. Either open `Browser.xcodeproj`, choose the Browser
   scheme and your Apple TV, and press Run, or from the command line:

```bash
xcodebuild -project Browser.xcodeproj -scheme Browser -configuration Release \
  -destination 'id=<apple-tv-udid>' \
  -allowProvisioningUpdates -allowProvisioningDeviceRegistration build
xcrun devicectl device install app --device <apple-tv-udid> <path/to/Browser.app>
```

`xcrun devicectl list devices` prints the UDID. The first build with
`-allowProvisioningUpdates` registers your App IDs (and, with a paid
membership, the App Group and iCloud) with your team.
`-allowProvisioningDeviceRegistration` registers the Apple TV named in
`-destination`; without it, the profile lacks a TV your team has never had,
such as a new account's first one. In the Xcode app nothing more is needed:
Xcode registers the TV you choose
([Apple](https://help.apple.com/xcode/mac/current/en.lproj/dev60b6fbbc7.html)).

The project uses synchronized folders for `Browser/`, `TopShelf/` and
`BrowserUITests/`, so a file added to one of them is in the build without
editing the project.

The scripts and `mise run` tasks take their locks (one build at a time, a
limit on test runs) through `scripts/lock.sh`, which uses devlock, a lock
tool that is not published yet, when a Mac has it. Without it, the scripts
run without locks, and nothing here needs it. `mise run fresh-clone-check`
checks that a new clone installs, lints, tests and builds this way
([`docs/testing.md`](docs/testing.md#locks)).

Without the TV, run it in a tvOS 27.2 simulator: build with
`-destination 'platform=tvOS Simulator,id=<sim-udid>'`, then
`xcrun simctl install <sim-udid> <path/to/Browser.app>` and
`xcrun simctl launch <sim-udid> "$(scripts/bundle-id.sh)"`. A link opens in the app
with `xcrun simctl openurl <sim-udid> "appletvbrowser://open?url=<encoded-url>"`
([Links into the app](#links-into-the-app)).

### A free Apple account

Apple's capability table for tvOS lists App Groups, iCloud key-value
storage and User Management for paid memberships only
([Apple](https://developer.apple.com/help/account/reference/supported-capabilities-tvos);
it marks App Groups as allowed for a free account, while an Apple engineer
on the forums says they need a paid team, so the switch leaves them out
too). With `WB_FREE_ACCOUNT = YES` in `Config/Local.xcconfig` the app and
Top Shelf are built with no entitlements at all, and:

- **No Top Shelf.** The extension is still in the app but has no App Group
  to read, so tvOS shows its default picture; Settings > Appearance hides
  the Top Shelf row.
- **No iCloud sync.** Settings > iCloud says iCloud isn't available to
  this build; everything stays on this Apple TV.
- **One set of data for every tvOS user** of the Apple TV, since the app no
  longer runs as the current user. The app's own profiles still work.

Everything else is the same. Nobody has tried a build with a free account
for this project yet: if Xcode still refuses to sign, its message names
the capability.

### Updating

Once this repository has published a release, Settings > About says when
a newer one is out (it asks GitHub; turn Check for Updates off to stop
it), and its Update Available page shows a QR code of the release page.
To install a new version:

1. `git pull` (or check out the release's tag, such as `git checkout v0.2.0`).
2. Run `mise install` and `mise run pdfjs` and, if you want newer block
   lists, `mise run blocklists`.
3. Build and install as in [Steps](#steps), with the same `APP_BUNDLE_ID`
   and team. Installing over the old app keeps its data; deleting the app
   first loses it.

Read the release's notes first: the app is below 1.0, and a release may
change how it keeps settings or data without moving the old ones over.

### Building for someone else

The Release build from [Steps](#steps) keeps the testing flags (`-WB…`,
[`docs/testing.md`](docs/testing.md#launch-flags-in-release-builds)). From
a Mac paired with the TV, a launch with them can turn on a test phone that
reads and presses what is on screen, Safari's page inspector and other test
hooks. That is fine on your own TV. For an Apple TV that is not yours, make
the distribution build, which compiles all of them out:

```bash
mise run build:distribution
xcrun devicectl device install app --device <apple-tv-udid> <the path it prints>
```

It is the Release build with `Config/Distribution.xcconfig` added, so it
needs the same `Config/Local.xcconfig`. After building, it reads the
binaries and fails if a flag's name is still in them
([`docs/testing.md`](docs/testing.md#the-distribution-build)). A build
from the Xcode app is never a distribution build. Read
[`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md) before you give the app
to anyone: three of its parts are GPL-3.0.

## Privacy

- **No analytics and no server of ours.** Apart from the pages you open,
  the app sends only the requests [`docs/privacy.md`](docs/privacy.md)
  lists, such as the block lists, site icons from the sites themselves
  and the update check to GitHub. Search suggestions are on: what you
  type goes to the chosen search engine as you type, in private tabs too,
  without cookies. Turn them off in Settings > Search.
- **Recent Searches stay on the TV.** The search screen shows a
  profile's last five searches from normal tabs; Remove History Items,
  Clear History or Clear Recent Searches removes them. They are never kept from a private tab or
  Guest, and never go to iCloud.
- **Private tabs and Guest keep nothing.** They use WebKit's in-memory
  store, and the diagnostics log never records a private tab's address.
- **Each profile keeps its own sign-ins and site data.** A profile switch
  closes every tab, private ones included, and silences the old pages.
- **iCloud sync stays in your account.** It never carries history, tabs,
  cookies, PINs or paired phones; it does carry the names of sites you
  changed a setting for. Settings > iCloud turns it off.
- **Feedback goes through GitHub.** Settings > About > Send Feedback shows
  a GitHub form as a QR code; you read and send it with your own account,
  and the app sends nothing.
- **Known limits.** A page can still tell that it runs in this browser
  from a few functions the browser replaces for full screen and media
  keys. A profile backup from the phone is not encrypted.
  [`docs/privacy.md`](docs/privacy.md) has the details.

## Toolchain

Xcode is pinned in `.xcode-version`, Bun and uv in `mise.toml`, Python in
`.python-version`; every pin is a release at least seven days old. Install
[mise](https://mise.jdx.dev), then once per checkout:

```bash
mise trust && mise install
```

The scripts under `scripts/` are TypeScript run by Bun, with no runtime
dependencies; their packages are type declarations for `bun check` and
Google's DESIGN.md linter. Bun also installs PDF.js from
`Vendor/pdfjs/bun.lock` (`mise run pdfjs`) and builds the phone remote's
panel. `scripts/touch/atv.py` runs through uv from its own lock, with
dependencies at least seven days old (`exclude-newer`). `mise tasks` lists
the commands. Details, and why some Python scripts stay on
`/usr/bin/python3`: [`docs/testing.md`](docs/testing.md#toolchain).

## Tests

Logic that needs no UIKit lives in the local package `Packages/BrowserCore`,
and its Swift Testing tests run on the Mac:

```bash
mise run test        # swift test --package-path Packages/BrowserCore, under the native-tests lock
```

They also run in a tvOS simulator: from `Packages/BrowserCore`, run
`xcodebuild test -scheme BrowserCore -destination 'platform=tvOS Simulator,id=<sim-udid>'`.
The page scripts' rules (which fields count, what Enter submits, which frame
owns a video) run in JavaScriptCore against stand-in elements.

For the app itself, [`docs/test-pages.md`](docs/test-pages.md) is the fixed
list of pages to check after engine and input changes, and
`mise run test-server` serves the local ones to the simulator or the TV.

## Names

- The name shown on the TV is `APP_DISPLAY_NAME` in `Config/App.xcconfig`.
  Change it there; nothing else repeats it.
- The bundle id is `APP_BUNDLE_ID`. The default, `local.appletvbrowser` in
  `Config/Signing.xcconfig`, is for the simulator. A build for the Apple TV
  needs an id of your own: copy `Config/Local.xcconfig.example` to
  `Config/Local.xcconfig` (git ignores it) and set your team and
  `APP_BUNDLE_ID = <your.id>` there.
- Everything else follows it: the Top Shelf extension is `<your.id>.topshelf`
  and the App Group the two share is `group.<your.id>` (both targets'
  entitlements, and `WBAppGroup` in both Info.plists). Code takes the id from
  the running bundle; scripts take it from `scripts/bundle-id.sh`, which reads
  the two xcconfig files. `mise run lint` fails on any other file that names
  the default.
- Top Shelf needs the App Group, and an App Group needs an explicit App ID,
  so it works on a device only with your own id. The first Release build for
  the device with automatic signing and `-allowProvisioningUpdates` (the
  build in `scripts/device/install.sh`) registers the App ID, its Top Shelf
  child and the App Group with your team. `scripts/xcodebuild.sh` refuses
  `-allowProvisioningUpdates` with the default id, so the default is never
  registered by accident.
- The app also carries the iCloud key-value store's entitlement
  (`$(TeamIdentifierPrefix)$(APP_BUNDLE_ID)`), so the App ID needs the iCloud
  capability with Key-value storage. The same build adds it when Xcode has
  your account; without it the build stops with "doesn't include the iCloud
  capability". Then build once in Xcode, or turn on iCloud for the App ID
  at developer.apple.com ([`storage.md`](docs/storage.md#icloud)).

## Strings

UI text lives in `Browser/Resources/Localizable.xcstrings`, in English,
Turkish, German, French, Spanish, Italian, Portuguese (Brazil), Dutch,
Russian, Japanese, Korean and Chinese (Simplified); the Top Shelf
extension uses the same catalog, and the phone remote has one table per
language. After adding or changing text in
code, run `bash scripts/strings-sync.sh` to pull it into the catalog (Xcode
does this itself when you build in the IDE; set `DERIVED_DATA` to build
somewhere other than `build/strings-sync`), then add the translations.
`mise run lint` fails on any string of a committed catalog, the phone panel
or the loader that lacks a translation in a shipped language
(`lint:strings`, `scripts/l10n/l10n.py validate`). Log lines for the
diagnostics log stay English. [`docs/localization.md`](docs/localization.md)
says how a string gets its translations and how a language is added.

## Formatting

`.swift-format` (4-space indent, 120 columns) matches the existing code. Format
with `xcrun swift-format format --in-place --recursive Browser BrowserUITests TopShelf Packages scripts`
and check with `xcrun swift-format lint --recursive Browser BrowserUITests TopShelf Packages scripts`,
which prints nothing today. Two folders with Swift files are left out on
purpose: `Vendor` (third-party code, kept byte for byte) and `docs` (research
probes, kept as they ran). `mise run lint` runs it with `--strict`, together
with the concurrency lint below, `bun check` over the TypeScript scripts and
the other checks `mise tasks` lists as `lint:*`, and fails on any finding.

`scripts/lint/concurrency-callbacks.py` checks for code that can
stop the app: closures handed from main-actor code to system APIs that call
back on their own queues (the Now Playing artwork crash), every
`MainActor.assumeIsolated`, and `try!`, `as!`, `fatalError`, force unwraps
and the like outside tests. It prints nothing today; a finding is fixed, or
listed with its reason in `scripts/lint/concurrency-callbacks.allow`
([`docs/crash-audit.md`](docs/crash-audit.md)).

## Diagnostics

Engine, page and video failures and a marker per launch go to
`Library/Caches/Diagnostics/` (at most 256 KB; private tabs' pages are never
written). Settings > Advanced shows its size and clears it. Copy it off the TV:

```bash
xcrun devicectl device copy from --device <apple-tv-udid> \
  --domain-type appDataContainer --domain-identifier "$(scripts/bundle-id.sh)" \
  --source Library/Caches/Diagnostics --destination ./wb-diagnostics
```

## Docs

- [`docs/TARGET.md`](docs/TARGET.md): the choice made at every layer.
- [`docs/ROADMAP.md`](docs/ROADMAP.md): the plan, the known limits and the
  open work; what each finished step did is in
  [`docs/roadmap/done/`](docs/roadmap/done/).
- [`DESIGN.md`](DESIGN.md): how every screen looks and behaves.
- [`docs/BUGS.md`](docs/BUGS.md): how bugs are kept, one file each in
  [`docs/bugs/`](docs/bugs/).
- [`docs/device-checklist.md`](docs/device-checklist.md): what only the
  Apple TV can prove, in order, with how to check each.
- [`docs/install-with-an-agent.md`](docs/install-with-an-agent.md): the
  install steps an AI coding agent follows, with the stops where it asks you.
- [`docs/testing.md`](docs/testing.md): setting up the tools, the
  simulator, the test server and the Apple TV for testing.
- [`docs/test-pages.md`](docs/test-pages.md): the fixed test pages.
- [`docs/engine.md`](docs/engine.md): how the app loads and drives WebKit,
  blocking, userscripts and extensions, and video.
- [`docs/userscript-compat.md`](docs/userscript-compat.md) and
  [`docs/extension-compat.md`](docs/extension-compat.md): how 30 popular
  userscripts and 22 popular extensions run.
- [`docs/remote.md`](docs/remote.md): the phone remote, its pairing and
  its encryption.
- [`docs/remote-controls.md`](docs/remote-controls.md): every Siri Remote
  input in every screen, what it does and which are free.
- [`docs/privacy.md`](docs/privacy.md): every request the app makes on its
  own, what it keeps, and what a private tab changes.
- [`docs/storage.md`](docs/storage.md): where data lands on the TV, the
  Keychain copy of the sign-ins, the defaults budget and the diagnostics log.
- [`docs/localization.md`](docs/localization.md): the twelve languages and
  how a string is translated.
- [`docs/SOURCES.md`](docs/SOURCES.md): the public repositories we track,
  and the filter lists the app blocks with.
- [`docs/audits/`](docs/audits/): what was read before third-party code
  came in, and what was found.
- [`CONTRIBUTING.md`](CONTRIBUTING.md): commits, merging, continuous
  integration and releases.
- [`SECURITY.md`](SECURITY.md): how to report a security problem
  privately.

## Credits

The app started as [Webby](https://github.com/soitswxlfee/Webby) by Jayden
Leybourne (MIT), and its history is kept here. Webby's own guide is in
[`docs/webby-guide.md`](docs/webby-guide.md). The engine, the interface
and the privacy model have since been rewritten. The block lists, the
converter and the other third-party parts are listed with their licences
in [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md).

## Licence

This repository's own code is MIT ([`LICENSE`](LICENSE), with Webby's
notice kept). Three bundled parts, AdGuard's converter, Scriptlets and
Extended CSS, are GPL-3.0, so a built app as a whole is GPL-3.0. Read
[`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md) before you give the
app to anyone.
