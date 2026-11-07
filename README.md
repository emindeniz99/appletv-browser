# Web Browser for Apple TV

A private web browser for Apple TV, built on [Webby](https://github.com/jleybourne/Webby)
(MIT). It needs tvOS 26 or later.

## Build and install

Build with the Xcode named in `.xcode-version` (27.2, tvOS 27.2 SDK).

1. Copy `Config/Local.xcconfig.example` to `Config/Local.xcconfig` and set your
   team ID. Git ignores that file.
2. Open `Browser.xcodeproj`, or build it with `xcodebuild` as below. The
   project uses synchronized folders for `Browser/`, `Shared/` and `TopShelf/`,
   so a file added to one of them is in the build without editing the project.
3. Pair the Apple TV with Xcode (Window > Devices and Simulators), then build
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
`xcrun simctl launch <sim-udid> local.appletvbrowser`.

## Tests

Logic that needs no UIKit lives in the local package `Packages/BrowserCore`,
and its Swift Testing tests run on the Mac:

```bash
swift test --package-path Packages/BrowserCore
```

They also run in a tvOS simulator: from `Packages/BrowserCore`, run
`xcodebuild test -scheme BrowserCore -destination 'platform=tvOS Simulator,id=<sim-udid>'`.

## Names

- The name shown on the TV is `APP_DISPLAY_NAME` in `Config/App.xcconfig`.
  Change it there; nothing else repeats it.
- The bundle id is `APP_BUNDLE_ID` in `Config/Signing.xcconfig`
  (`local.appletvbrowser`). You can override it in `Config/Local.xcconfig`.

## Strings

UI text is English and lives in `Browser/Resources/Localizable.xcstrings`.
After adding or changing text in code, run `bash scripts/strings-sync.sh` to
pull it into the catalog (Xcode does this itself when you build in the IDE).

## Formatting

`.swift-format` (4-space indent, 120 columns) matches the existing code. Format
with `xcrun swift-format format --in-place --recursive Browser Shared TopShelf Packages scripts`
and check with `xcrun swift-format lint --recursive Browser Shared TopShelf Packages scripts`.

## Docs

- [`docs/TARGET.md`](docs/TARGET.md): where the app is headed, layer by layer.
- [`docs/ROADMAP.md`](docs/ROADMAP.md): the order we get there in.
- [`docs/SOURCES.md`](docs/SOURCES.md): the public repositories we track.
- [`docs/engine.md`](docs/engine.md): how the app loads and drives WebKit.
- [`docs/privacy.md`](docs/privacy.md): every request the app makes on its
  own, what it keeps, and what a private tab changes.
- [`docs/storage.md`](docs/storage.md): where data lands on the TV and what
  a system purge takes.
- [`docs/webby-guide.md`](docs/webby-guide.md): Webby's original guide to how
  the app works.
