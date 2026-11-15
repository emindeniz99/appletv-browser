# Web Browser for Apple TV

A private web browser for Apple TV, built on [Webby](https://github.com/jleybourne/Webby)
(MIT). It needs tvOS 26 or later and runs on the system WebKit, loaded at run
time because the tvOS SDK has no WebKit headers.

What it does: tabs and private tabs, a pointer driven by the Siri Remote's
touch surface or its clickpad's edges, with scroll and drag modes, page videos in the native player with subtitles in the system
caption style, playback speeds and resume positions, sign-in prompts that work
with AutoFill, ad and tracker blocking, favourites, history, Find on Page, a
reader view, dark pages, larger and bolder text
without sticky bars (Reading), Top and Bottom, a QR code of the page for a phone,
and English and Turkish. Logins are backed up
to the Keychain, and a small diagnostics log stays on the TV.

## Build and install

Build with the Xcode named in `.xcode-version` (27.2, tvOS 27.2 SDK).

1. Copy `Config/Local.xcconfig.example` to `Config/Local.xcconfig` and set your
   team ID. Git ignores that file.
2. Run `scripts/blocklists/build.sh` once, and again whenever you want newer
   block lists in the app. It fetches the filter lists, converts them and
   writes `Browser/Resources/Blocklists/` (about 32 MB, ignored by git). The
   build stops with an error while that folder is missing, and the app then
   blocks offline from the first launch. See
   [`docs/testing.md`](docs/testing.md#block-lists).
3. Open `Browser.xcodeproj`, or build it with `xcodebuild` as below. The
   project uses synchronized folders for `Browser/`, `TopShelf/` and `BrowserUITests/`,
   so a file added to one of them is in the build without editing the project.
4. Pair the Apple TV with Xcode (Window > Devices and Simulators), then build
   and install:

```bash
xcodebuild -project Browser.xcodeproj -scheme Browser -configuration Release \
  -destination 'id=<apple-tv-udid>' -allowProvisioningUpdates build
xcrun devicectl device install app --device <apple-tv-udid> <path/to/Browser.app>
```

`xcrun devicectl list devices` prints the UDID.

Without the TV, run it in a tvOS 27.2 simulator: build with
`-destination 'platform=tvOS Simulator,id=<sim-udid>'`, then
`xcrun simctl install <sim-udid> <path/to/Browser.app>` and
`xcrun simctl launch <sim-udid> "$(scripts/bundle-id.sh)"`. A link opens in the app
with `xcrun simctl openurl <sim-udid> "appletvbrowser://open?url=<encoded-url>"`.

## Toolchain

Xcode is pinned in `.xcode-version`, Bun and uv in `mise.toml`, Python in
`.python-version`; every pin is a release at least seven days old. Install
[mise](https://mise.jdx.dev), then once per checkout:

```bash
mise trust && mise install
```

The scripts in `scripts/remote` and `scripts/monkey` are TypeScript run by
Bun with no runtime dependencies; the only package is type declarations for
`bun check`. `scripts/touch/atv.py` runs through uv from its own lock, with
dependencies at least seven days old (`exclude-newer`). Details, and why some
Python scripts stay on `/usr/bin/python3`:
[`docs/testing.md`](docs/testing.md#toolchain).

## Tests

Logic that needs no UIKit lives in the local package `Packages/BrowserCore`,
and its Swift Testing tests run on the Mac:

```bash
mise run test        # swift test --package-path Packages/BrowserCore, under devlock's native-tests lock
```

They also run in a tvOS simulator: from `Packages/BrowserCore`, run
`xcodebuild test -scheme BrowserCore -destination 'platform=tvOS Simulator,id=<sim-udid>'`.
The page scripts' rules (which fields count, what Enter submits, which frame
owns a video) run in JavaScriptCore against stand-in elements.

For the app itself, [`docs/test-pages.md`](docs/test-pages.md) is the fixed
list of pages to check after engine and input changes, and
`/usr/bin/python3 scripts/test-server.py` serves the local ones to the
simulator or the TV.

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

UI text lives in `Browser/Resources/Localizable.xcstrings`, in English and
Turkish; the Top Shelf extension uses the same catalog. After adding or
changing text in code, run `bash scripts/strings-sync.sh` to pull it into the
catalog (Xcode does this itself when you build in the IDE; set `DERIVED_DATA`
to build somewhere other than `build/strings-sync`), then add the Turkish.
`mise run lint` fails on any string of a committed catalog that has no
translated Turkish (`lint:strings`, `scripts/lint/strings-turkish.py`).
Log lines for the diagnostics log stay English.

## Formatting

`.swift-format` (4-space indent, 120 columns) matches the existing code. Format
with `xcrun swift-format format --in-place --recursive Browser TopShelf Packages scripts`
and check with `xcrun swift-format lint --recursive Browser TopShelf Packages scripts`,
which prints nothing today. `mise run lint` runs it with `--strict`, together
with the concurrency lint below and `bun check` over the TypeScript scripts,
and fails on any finding.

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
- [`docs/ROADMAP.md`](docs/ROADMAP.md): the steps, the known limits and
  what waits for an App ID; what each finished step did is in
  [`docs/roadmap/done/`](docs/roadmap/done/).
- [`docs/BUGS.md`](docs/BUGS.md): how bugs are kept, one file each in
  [`docs/bugs/`](docs/bugs/).
- [`docs/device-checklist.md`](docs/device-checklist.md): what only the
  Apple TV can prove, in order, with how to check each.
- [`docs/testing.md`](docs/testing.md): setting up the tools, the
  simulator, the test server and the Apple TV for testing.
- [`docs/test-pages.md`](docs/test-pages.md): the fixed test pages.
- [`docs/engine.md`](docs/engine.md): how the app loads and drives WebKit,
  and how video works.
- [`docs/userscript-compat.md`](docs/userscript-compat.md): how 30 real
  userscripts run, before and after the second userscript round.
- [`docs/remote-controls.md`](docs/remote-controls.md): every Siri Remote
  input in every screen, what it does and which are free.
- [`docs/privacy.md`](docs/privacy.md): every request the app makes on its
  own, what it keeps, and what a private tab changes.
- [`docs/storage.md`](docs/storage.md): where data lands on the TV, the
  Keychain copy of the logins, the defaults budget and the diagnostics log.
- [`docs/SOURCES.md`](docs/SOURCES.md): the public repositories we track,
  and the filter lists the app blocks with.
- [`docs/audits/`](docs/audits/): what was read before third-party code
  came in, and what was found.
- [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md): the filter lists'
  licences and the third-party code in the app (three GPL-3.0 parts: read
  it before giving the app to anyone).
- [`docs/webby-guide.md`](docs/webby-guide.md): Webby's original guide to how
  the app works.
- [`LICENSE`](LICENSE): MIT for this repository's own code (Webby's notice
  kept); a built app is GPL-3.0 as a whole because of three bundled parts.
