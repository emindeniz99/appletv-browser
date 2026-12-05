# Installing with an AI coding agent

This page is for an AI coding agent (Claude Code, Codex, Cursor and the
like) that a person asked to build Web Browser and install it on their
Apple TV. It follows the same path as the README's [Install](../README.md#install)
section, with the distribution build ([Building for someone
else](../README.md#building-for-someone-else)), so a person can follow it
by hand too.

Work from the root of the clone. Every command below runs there.

## Rules for the agent

- **Stop and ask** at each step marked **Person**. Say what they need to
  do, wait for their answer, then go on.
- **Never handle the person's secrets.** Don't ask for, type or store their
  Apple account password, a one-time code or their Mac login password. They
  sign in to Xcode and answer macOS password dialogs themselves.
- **Don't change system or security settings:** no `xcode-select -s`, no
  firewall, Gatekeeper, privacy or keychain changes.
- **No `sudo`.** If a fix needs it, show the person the exact command and
  let them run it.
- **Install only what this page lists** (Xcode's tvOS platform, mise, and
  the tools `mise install` pins). Ask before you install anything else, and
  before a download of more than 1 GB.
- **Write only `Config/Local.xcconfig`.** Git ignores it. Don't edit
  tracked files, commit or push.
- Before each command, tell the person in one line what it does.

## 1. Check the Mac

1. Xcode. The version the project needs is in `.xcode-version`:

   ```bash
   cat .xcode-version
   xcodebuild -version
   ```

   The first line of `xcodebuild -version` must say `Xcode` and that
   version. If `xcodebuild` says it needs Xcode and only the Command Line
   Tools are selected, list the Xcode apps with
   `mdfind "kMDItemCFBundleIdentifier == com.apple.dt.Xcode"` and put
   `DEVELOPER_DIR=<that Xcode>.app/Contents/Developer` in front of your
   commands, which needs no `sudo`. With no Xcode at all,
   or another version, **Person:** install the pinned version from the Mac
   App Store or developer.apple.com/download. A newer Xcode may build too,
   but nobody has checked; ask before you try one.
2. Xcode's first launch:

   ```bash
   xcodebuild -checkFirstLaunchStatus
   ```

   A non-zero exit means components or the licence are pending.
   **Person:** open Xcode once and accept what it asks.
3. The tvOS platform:

   ```bash
   xcodebuild -showsdks | grep appletvos
   ```

   It must print a line ending in `-sdk appletvos<version>`, such as
   `appletvos27.2` for Xcode 27.2. If it prints nothing, **Person:**
   install tvOS in Xcode > Settings > Components, or agree to
   `xcodebuild -downloadPlatform tvOS` (several GB).
4. mise, which installs the other tools at pinned versions:

   ```bash
   mise --version
   ```

   If it is missing, ask the person first, then install it with
   `brew install mise` when Homebrew is there (`brew --version`). Otherwise
   point them to [mise's install page](https://mise.jdx.dev/getting-started.html)
   and let them choose; don't pipe a downloaded script into a shell
   yourself.

The build needs nothing else: not devlock, axe, ffmpeg or the other test
tools in [`testing.md`](testing.md#tools).

## 2. Clone and install the tools

```bash
git clone https://github.com/emindeniz99/appletv-browser.git
cd appletv-browser
mise trust && mise install
```

`mise install` downloads Bun and uv (versions in `mise.toml`) and Python
(`.python-version`). Then fetch the two inputs git ignores:

```bash
mise run blocklists
mise run pdfjs
```

`mise run blocklists` compiles a Swift tool, downloads the filter lists
and writes `Browser/Resources/Blocklists/` (about 49 MB). `mise run pdfjs`
installs PDF.js from npm into `Browser/Resources/PDFjs.bundle/`. Both need
the network.

## 3. Account, team and bundle id

1. **Person:** sign in to Xcode with an Apple account: Xcode > Settings >
   Accounts > +. Ask whether the account has a paid Apple Developer Program
   membership or is free, and read what a free one changes:
   [A free Apple account](../README.md#a-free-apple-account). In short: no
   Top Shelf, no iCloud sync, and the build stops opening 7 days after it
   was signed, so they reinstall each week. Nobody has installed this app
   with a free account yet, and Apple's page on those limits does not name
   tvOS, so tell the person it may fail at signing.
2. Find the team ID. Xcode keeps the signed-in teams in its preferences:

   ```bash
   defaults read com.apple.dt.Xcode IDEProvisioningTeamByIdentifier | grep -E 'teamID|teamName|isFreeProvisioningTeam'
   ```

   Show the team names and ask which to use. `isFreeProvisioningTeam = 1`
   marks a free account. If the command prints nothing, ask the person for
   the team ID (a paid team's is on developer.apple.com under Account >
   Membership details).
3. **Person:** choose a bundle id, such as `com.<their-name>.webbrowser`.
   It must be unique across all of Apple's developers, so not the
   repository's default and not an example. The Top Shelf extension gets
   `<id>.topshelf`.
4. Write `Config/Local.xcconfig`:

   ```bash
   cp Config/Local.xcconfig.example Config/Local.xcconfig
   ```

   Then set, on lines of their own (uncomment the two example lines):

   ```text
   DEVELOPMENT_TEAM = <team-id>
   APP_BUNDLE_ID = <bundle-id>
   WB_FREE_ACCOUNT = YES
   ```

   Leave out `WB_FREE_ACCOUNT = YES` with a paid membership. Check the id
   with `scripts/bundle-id.sh`; it must print the person's id.

## 4. Pair the Apple TV

**Person:** turn on the Apple TV, on the same network as the Mac. On the
TV, open Settings > Remotes and Devices > Remote App and Devices. In Xcode,
open Window > Devices and Simulators, choose the TV and press Pair, then
type the code the TV shows.

Then find the TV's identifier:

```bash
xcrun devicectl list devices
```

Its row names the TV and shows it as available and paired. The
`Identifier` column shows the UDID, marked as one; the next steps call it
`<apple-tv-udid>`. If that column shows an ECID or a CoreDevice identifier
instead, the build's `--device` may not find the TV: then take the `id`
of the `platform:tvOS` line that
`xcodebuild -project Browser.xcodeproj -scheme Browser -showdestinations`
prints.

## 5. Build

```bash
mise run build:distribution -- --device <apple-tv-udid>
```

This is the build meant for other people: Release, with the testing flags
and agent access compiled out, followed by a check of the binaries
([`testing.md`](testing.md#the-distribution-build)). `--device` builds for
this TV and lets Xcode register it with the team, which a new account
needs. The TV must be awake. A first build from a fresh clone took about
2.5 minutes on the Mac this page was checked on, and the clone's `build/`
folder grew to about 1.2 GB. The last line it prints is the path of
`Browser.app`.

The line `lock.sh: devlock is not installed` is expected; the build needs
no lock tool. macOS may ask whether `codesign` may use a key in the
keychain. **Person:** type the Mac login password in that dialog and
choose Always Allow.

## 6. Install and open

```bash
xcrun devicectl device install app --device <apple-tv-udid> <path the build printed>
xcrun devicectl device process launch --device <apple-tv-udid> "$(scripts/bundle-id.sh)"
```

If the launch says the system is asleep, ask the person to wake the TV and
run the launch again. If tvOS refuses to open the app or asks to trust the
developer or to turn on Developer Mode, **Person:** accept it on the TV.
Nobody has checked yet which of these prompts a new Apple TV shows, so
report the exact message.

## 7. Check it

1. The app runs once:

   ```bash
   xcrun devicectl device info processes --device <apple-tv-udid> | grep Browser.app/Browser
   ```

   It prints one line.
2. **Person:** on the TV, open the app's sidebar (press Play/Pause twice),
   then Settings > About. Version shows the version in
   `Config/Version.xcconfig` and the commit that `git rev-parse --short=12 HEAD`
   prints.

## Updating later

```bash
git pull
mise install
mise run pdfjs
mise run blocklists
mise run build:distribution -- --device <apple-tv-udid>
```

Then install and launch as in step 6. Keep `Config/Local.xcconfig` as it
is: the same team and bundle id install over the old app and keep its
data. Deleting the app first loses it. `mise run blocklists` is optional;
it fetches newer lists. Read the release notes first: below 1.0 a release
may drop old settings ([Updating](../README.md#updating)).

With a free account, repeat the build and install every 7 days, even with
no `git pull`.

## When something fails

| What you see | What to do |
| --- | --- |
| `-allowProvisioningUpdates with the default bundle id` | `APP_BUNDLE_ID` is missing from `Config/Local.xcconfig` (step 3). |
| `The block lists are missing from Browser/Resources/Blocklists` | Run `mise run blocklists`. |
| `mise run pdfjs failed` | Check the network and run `mise run pdfjs` again. |
| Bun says `lockfile had changes` | Another Bun comes first on `PATH`. Run the step through `mise run`, as written here. |
| Signing asks for a development team, or finds no account or certificate | **Person:** sign in to Xcode (step 3); check `DEVELOPMENT_TEAM` against the team ID. |
| The bundle id is not available | Another developer has it. Choose a new one in `Config/Local.xcconfig`. |
| A capability such as App Groups or iCloud is not supported for the team | A free account: add `WB_FREE_ACCOUNT = YES` ([A free Apple account](../README.md#a-free-apple-account)). |
| The App ID lacks the iCloud capability (paid account) | See [Names](../README.md#names): build once in Xcode, or turn on iCloud for the App ID at developer.apple.com. |
| The team has reached its App ID limit | Free accounts get 10 App IDs per 7 days, and this app uses two. Wait, or use a paid membership. |
| `Unable to find a device matching the provided destination specifier` | Wake the TV, check it is on the Mac's network and paired (step 4), and check the UDID. |
| The profile does not include the device | Build with `--device <apple-tv-udid>` (step 5) so Xcode registers the TV. |
| The app stopped opening after a week | A free account's build expires 7 days after signing. Build and install again. |

For any other error, show the person the first `error:` lines of the
output, and don't work around signing or security checks.
