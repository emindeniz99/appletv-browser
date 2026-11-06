# Web Browser for Apple TV

A private web browser for Apple TV, built on [Webby](https://github.com/jleybourne/Webby)
(MIT). It needs tvOS 26 or later.

## Build and install

1. Copy `Config/Local.xcconfig.example` to `Config/Local.xcconfig` and set your
   team ID. Git ignores that file.
2. Generate the Xcode project: `xcodegen generate`.
3. Pair the Apple TV with Xcode (Window > Devices and Simulators), then build
   and install:

```bash
xcodebuild -project Browser.xcodeproj -scheme Browser -configuration Release \
  -destination 'id=<apple-tv-udid>' -allowProvisioningUpdates build
xcrun devicectl device install app --device <apple-tv-udid> <path/to/Browser.app>
```

`xcrun devicectl list devices` prints the UDID.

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
with `xcrun swift-format format --in-place --recursive Browser Shared TopShelf scripts`
and check with `xcrun swift-format lint --recursive Browser Shared TopShelf scripts`.

## Docs

- [`docs/TARGET.md`](docs/TARGET.md): where the app is headed, layer by layer.
- [`docs/ROADMAP.md`](docs/ROADMAP.md): the order we get there in.
- [`docs/SOURCES.md`](docs/SOURCES.md): the public repositories we track.
- [`docs/webby-guide.md`](docs/webby-guide.md): Webby's original guide to how
  the app works.
