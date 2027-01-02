# Testing setup

How to set up everything this project is tested with, from a fresh Mac. The
README has the build and unit test commands; this page covers the rest: the
simulator, driving it from the command line, the test server, and the Apple
TV itself. What to check lives in [`test-pages.md`](test-pages.md) and
[`device-checklist.md`](device-checklist.md).

## Tools

| Tool | What for | Install |
| --- | --- | --- |
| Xcode (version in `.xcode-version`) | build, simulator, `devicectl`, `xcstringstool`, `swift-format` | Mac App Store or `xcodes install` |
| [mise](https://mise.jdx.dev) | Bun, uv and Python at the versions the repository pins, and the `mise run` tasks | `brew install mise`, then `mise trust && mise install` in the checkout |
| tvOS simulator runtime | the simulator | Xcode > Settings > Components |
| [axe](https://github.com/cameroncooke/AXe) | taps on the iPhone simulator, for the README's screenshots. Not for Apple TV simulators ([bug](bugs/2027-01-01-axe-refuses-tvos-keys.md)) | `brew install cameroncooke/axe/axe` |
| ffmpeg | renders the test video on the server's first run; reads the video `menu-flash` records; scales the README screenshots | `brew install ffmpeg` |
| cwebp, avifenc, ssimulacra2 | the README screenshots: WebP and AVIF encoders and the score that picks their quality ([README screenshots](#readme-screenshots)) | `brew install webp libavif jpeg-xl` |
| `/usr/bin/python3` | the test server and the crash report reader (standard library only) | ships with macOS |
| devlock (optional) | the shared `native-tests`, `xcode-build`, `remote-e2e` and `appletv` locks, and the simulator pool ([Locks](#locks)) | recommended for a Mac that runs several builds or agents at once (link once published) |

## Toolchain

`mise.toml` pins Bun and uv, `.python-version` pins Python (3.14.11) and
`.xcode-version` pins Xcode. Every pin is a release at least seven days old
on the day it was set. mise's release-age filter does not apply to exact
versions, so check the release date before raising one.

The common commands are mise tasks (`mise tasks` lists them):

| Task | What it runs |
| --- | --- |
| `mise run test` | every BrowserCore package test, under `scripts/lock.sh run native-tests … -- timeout 1200 swift test`, built into `$WB_WORK_ROOT/swiftpm/<checkout folder>`; arguments after `--` go to `swift test` (a later `--scratch-path <dir>` wins) |
| `mise run test:only -- <filter>` | only the package tests whose suite or test name matches (`swift test --filter`), same lock and build folder ([Iterating on a change](#iterating-on-a-change)) |
| `mise run build:sim -- <sim-udid>` | the build to iterate with: Debug, for that one simulator, through the compile cache |
| `mise run build:distribution [-- --unsigned \| --device <udid>]` | the build for other people: Release for the Apple TV with every testing flag and agent access compiled out, then its binary check ([The distribution build](#the-distribution-build)); `mise run lint:distribution` is the unsigned build and the check |
| `mise run ui:only -- --sim <udid> <Class>[/<test>]` | only those UI tests, each class on a fresh install, building the app and the tests only the first time or with `--build` |
| `mise run sim -- claim tv\|ios "<reason>"`, `release <udid>`, `status` | the simulator pool ([The simulator pool](#the-simulator-pool)) |
| `mise run full-check` | the milestone check: lint, every package test, the UI test classes, `e2e` and `e2e-secure` in two pool simulators ([The milestone check](#the-milestone-check)) |
| `mise run fresh-clone-check [-- --keep]` | clones HEAD and, with devlock hidden, installs, builds, lints and tests it as a new contributor would ([The fresh-clone check](#the-fresh-clone-check)) |
| `mise run lint` | `swift-format lint --strict`, the concurrency lint, `lint:strings` (every string of the catalogs, the phone panel and the loader in every shipped language, `scripts/l10n/l10n.py validate`), `bun check` (the scripts, the phone remote's loader and its React panel) `lint:loader` (the built loader and panel match their source), `lint:docs` (bugs and roadmap items, [`BUGS.md`](BUGS.md)) and `lint:doc-refs` (every task, path and heading the README, `AGENTS.md`, `CONTRIBUTING.md` and [`install-with-an-agent.md`](install-with-an-agent.md) name exists); exits non-zero on any finding |
| `mise run loader` | builds the phone remote's loader from `Packages/BrowserCore/Loader/src` and its panel from `Packages/BrowserCore/PhonePanel` ([`remote.md`](remote.md#the-loader), [The panel](remote.md#the-panel)) |
| `mise run pdfjs` | installs PDF.js from `Vendor/pdfjs/bun.lock` and copies what the PDF reader loads into `Browser/Resources/PDFjs.bundle` (git ignores it); `scripts/xcodebuild.sh` runs it before every build, and the app target's "Check PDF.js" phase stops a build without it ([`engine.md`](engine.md#pdfs)) |
| `mise run test-server` | the test server, on `/usr/bin/python3` |
| `mise run wb -- …`, `e2e -- …`, `e2e-secure -- …`, `monkey -- …`, `vectors` | the TypeScript scripts below, on the pinned Bun; `e2e` and `e2e-secure` under the `remote-e2e` lock |
| `mise run e2e:quick -- --sim <udid>` | the core paths of both phone remote suites, about a minute ([Two tiers](#two-tiers-and-how-long-the-checks-take)) |
| `mise run atv -- …` | the pyatv helper, through uv |
| `mise run atv:deps-check` | after a change to `atv.py.lock`: loads the pyatv stack, round-trips every MRP message pyatv builds and runs pair-setup's SRP between pyatv's client and its fake device; no TV, no network |
| `mise run menu-flash -- <sim-udid>` | records the toolbar while focus moves and fails on buttons that flash white ([Menu buttons flashing white](#menu-buttons-flashing-white)) |
| `mise run owner-hold -- start\|stop\|claim …` | the owner's hold on the TV, and taking it over once they left ([Sharing the TV with the owner](#sharing-the-tv-with-the-owner)) |
| `mise run test:scripts` | the scripts' own tests: the owner-hold rule, `atv.py`'s sleep, wake and key-hold steps, the String Catalog merge driver, the translations tool, the docs lint and the converter update against hostile tags (unittest, pinned Python), and the reference rule reader, the remote's language match, the panel's count forms, the Bun pin guard and the PDF reader's sums and Find on Page (`bun test`) |
| `mise run bugs [-- --open]`, `mise run roadmap [-- done\|candidates]` | the bugs in `docs/bugs/`, newest first, and the finished roadmap items and candidates ([`BUGS.md`](BUGS.md), [`ROADMAP.md`](ROADMAP.md)) |
| `mise run inspect -- …` | the Web Inspector client |
| `mise run rule-compare`, `mise run test:scripts` | the conversion against uBO's and AdGuard's reading, and the reference reader's tests ([Comparing the conversion](#comparing-the-conversion-with-ubos-and-adguards-reading)) |
| `mise run smoke -- --sim <udid>` | the site smoke corpus in your own simulator ([Site smoke corpus](#site-smoke-corpus)) |
| `mise run gate -- <branch> [--install] [--e2e] [--ui-smoke]` | merges a branch into main only after lint, a Release device build and every package test pass, with `--e2e` also the phone remote's quick tier in a simulator, with `--ui-smoke` the UI test cases in `scripts/gate/ui-smoke.txt` ([Merging a branch](#merging-a-branch)) |

Tasks run from the repository root, so relative paths in their arguments
start there.

### Locks

Builds, test runs, the phone remote's e2e runs and every Apple TV step take
a named lock through `scripts/lock.sh run <name> "<reason>" <ttl_s> -- <command>`:
`xcode-build`, `native-tests`, `remote-e2e`, `appletv` and the merge gate's
`merge-gate`. With devlock installed (link once published), that is exactly
`devlock run`: the command waits for a free slot, and when it ends devlock
stops whatever it left running, a test host included. devlock is
recommended for a Mac that runs several builds or agents at once, and
optional otherwise. Without it, `scripts/lock.sh` runs the command directly
and says once on stderr that no lock is held; nothing then stops two runs
from overlapping. `mise run lint` (`lint:devlock`) fails on a direct
`devlock run` anywhere else. The [simulator pool](#the-simulator-pool) is
the one part that needs devlock.

**TypeScript scripts.** `scripts/remote/*.mts` and `scripts/monkey/run.mts`
are TypeScript run by Bun. At run time they depend on nothing: Node's
built-in modules, the global `WebSocket` and `fetch`, and the vendored
`nacl.js`. `.mts` keeps them explicit ES modules, so Node 24 runs them too
(`node scripts/remote/vectors.mts` printed the same bytes). Run them through
`mise run` or `mise exec`: the shebang's `bun` is whichever comes first on
`PATH`, which can be an older one from Homebrew. That is not always enough:
from a non-interactive `zsh -c` (a background job's shell), `mise exec`
kept `/opt/homebrew/bin` ahead of the pinned Bun, so `lint:ts` ran Bun
1.3.14, which has no `bun check`, and failed after 70 ms with no message
(2026-11-08). A script that runs tasks from such a shell puts
`$(mise where bun)/bin` first on `PATH` itself, as `scripts/merge-gate.sh`
does, or runs under `zsh -f`. A zsh script that read `~/.zshenv` ran
`mise run loader` with Bun 1.3.14 on 2026-12-02, and `bun install
--frozen-lockfile` failed with "lockfile had changes". The tasks that install
Bun packages (`loader`, `deps:scripts`) now start with
`scripts/bun-pinned.sh`, which stops with that explanation when the Bun first
on `PATH` is not the pinned one.

The only dependency is type declarations for `bun check`, which has no Bun
or Node types built in: `scripts/package.json` lists `@types/bun`,
`bun-types`, `@types/node` and `undici-types` at exact versions, and
`scripts/bun.lock` holds them. They are `.d.ts` files only, with no install
scripts. The one other package is Google's `@google/design.md` linter
(0.5.0, for `mise run lint:design`); its bundled `dist/index.js` imports
only Node's built-in modules, so the nine packages installed with it are
never loaded. `mise run deps:scripts` (a step of `mise run lint`) installs
them all with `--frozen-lockfile` into `scripts/node_modules` (ignored by
git); nothing else needs them.
`scripts/bunfig.toml` refuses a package younger than seven days
(`minimumReleaseAge = 604800`, in seconds; it refused a three-day-old
`undici-types` when tried), never runs lifecycle scripts (`ignoreScripts`)
and writes exact versions. Keep `trustedDependencies` empty.

The phone remote's panel is the one place with runtime packages: React,
React Aria Components and Lucide, bundled into the panel's `app.js`
([`remote.md`](remote.md#the-panel)). `Packages/BrowserCore/PhonePanel`
has its own `package.json`, `bun.lock` and a `bunfig.toml` with the same
three rules (it refused lucide-react 1.70.0, two days old, on
2026-11-08). `mise run deps:panel` installs them with `--frozen-lockfile`
into `PhonePanel/node_modules` (ignored by git); `lint:ts`, `lint:loader`
and `mise run loader` depend on it. One task installs each folder, as mise
runs a run's tasks at once: when `lint:ts` and `lint:loader` each installed
the panel, the second install deleted Lucide's icons under the first one's
bundle on a fresh checkout (`lint:bun-installs`,
[the bug](bugs/2026-12-05-panel-install-race.md)).
Homebrew's Bun 1.3.14 reads the 1.4.4 lockfile as changed and refuses the
frozen install, so these tasks fail with "lockfile had changes" when that
Bun comes first on `PATH` (the non-interactive shell above).

**Python.** `scripts/touch/atv.py` declares pyatv in a PEP 723 header with
`exclude-newer = "7 days"`, and `scripts/touch/atv.py.lock` holds its 31
packages with hashes; `mise run atv` runs it with `--locked`, so a stale
lock fails. `scripts/device/owner-hold.py` and
`scripts/touch/atv_deps_check.py` declare the same header, and their locks
are links to `atv.py.lock`, so all three run the same audited packages.
The header also caps srptools below 2: pyatv 0.18.0's pairing breaks on
2.0.0 ([audit](audits/2026-12-05-tv-script-deps.md)). After updating the
lock (`uv lock --script scripts/touch/atv.py --upgrade`), run
`mise run atv:deps-check`, then a pairing-free swipe, click and
`owner-hold` claim on the TV.
`UV_PYTHON_DOWNLOADS=never` (in `mise.toml`) keeps uv on the
Python mise installed. The other scripts use the standard library only:

- `scripts/lint/concurrency-callbacks.py` and
  `scripts/inspect/web-inspector.py` run on the pinned Python through their
  tasks, with `-I`; both still run on `/usr/bin/python3` (3.9).
- `scripts/test-server.py` stays on `/usr/bin/python3`: Homebrew's 3.15
  once did not accept the simulator's connections (The test server, below),
  and the system Python is the one checked with the Apple TV.
- `scripts/device/crash_report.py` stays on `/usr/bin/python3 -I`:
  `crashes.sh` and `install.sh` run it and need nothing installed.
- `scripts/typing/field_writes.py` runs inside lldb's own Python.

### Work folder

`WB_WORK_ROOT` is where the scripts put large build and download folders:
the block list builder and its downloads (`blocklists/`), the vendoring
script's temporary checkout (`vendor-tmp/`), and a `DerivedData/` that
`scripts/device/crashes.sh` searches for dSYMs (the folder itself and each
folder in it). It defaults to `build/` in the checkout, which git ignores.
Put it on an external disk if the internal one is tight. The value is
specific to one machine, so it belongs in your own mise config, not the
repository's: `[env] WB_WORK_ROOT = "/Volumes/<disk>/appletv-browser"` in
`~/.config/mise/config.toml` (or a `mise.local.toml` next to `mise.toml`).
mise applies it to `mise run` tasks, for example `mise run blocklists`;
a script started without mise falls back to `build/`.

Builds go into `DerivedData/<checkout folder>` and `swiftpm/<checkout folder>`
there, and stay when the worktree is removed. `mise run prune-builds` lists
those whose worktree is gone, with their sizes, and
`mise run prune-builds -- --yes` deletes them. It keeps every checkout
`git worktree list` names and the merge gate's own (`merge*`). The gate
says so at its end when there is more than 20 GB of them.

### Compile cache

`scripts/xcodebuild.sh` runs `xcodebuild` with the arguments you give it,
plus Xcode's compilation cache: `Config/CompileCache.xcconfig` (passed with
`-xcconfig`, so the package targets get it too) and a cache folder at
`$WB_WORK_ROOT/xcode-cas`. Every checkout with the same `WB_WORK_ROOT`
shares that folder, so a worktree's first build takes what another
worktree, the merge gate or an earlier commit already compiled. The merge
gate and `scripts/device/install.sh` build through it. Use it for your own
builds too, under the `xcode-build` lock:

```bash
scripts/lock.sh run xcode-build "<who>: <what>" 1800 -- \
  scripts/xcodebuild.sh -project Browser.xcodeproj -scheme Browser \
  -destination 'platform=tvOS Simulator,id=<sim-udid>' -derivedDataPath <dir> build
```

Cache keys use paths relative to the checkout, DerivedData and Xcode
(prefix mapping), so the cache hits whatever the worktree or DerivedData
folder. Package targets compile with the project file as their working
directory; the xcconfig maps it through `WORKSPACE_DIR`, and without that
all eight package targets missed in a second worktree. Builds from the Xcode
app do not use the cache, and nothing in `Browser.xcodeproj` changes.

The folder is capped: past `COMPILATION_CACHE_LIMIT_SIZE` (10 GB, raised from
3 GB at the owner's request on 2026-11-08) the cache starts a new generation
that keeps the previous one as its upstream, and the script then deletes older
generations (`xcrun llvm-cas --cas $WB_WORK_ROOT/xcode-cas/builtin --prune`),
so it stays under about 20 GB on the work disk.
A cap far below one build's size defeats the cache: with 300 MB it started
a new generation on every build and reverting a change missed.

Measured on 2026-11-08 (Xcode 27.2, Release for `generic/platform=tvOS`
unless noted; seconds of `xcodebuild`, lock waits not counted):

| Build | No cache | Cache |
| --- | ---: | ---: |
| Fresh DerivedData, empty cache | 69 | 73 (fills the cache) |
| The same commit in a second worktree, fresh DerivedData | 69 | 15 (0 misses) |
| Debug, `generic/platform=tvOS Simulator`, second worktree | 40 | 24 (0 misses) |
| A one-line change in the app target, then the build | 40 | 39 |
| That change undone, then the build (switching back) | 33 | 6 |

A real change compiles its module either way; the cache pays off when the
compiled code was seen before: another worktree, a branch switched back to,
a rebuilt merge worktree. One Release build filled 290 MB; Release and
Debug simulator builds of two worktrees, 830 MB. The products are signed
as before (`codesign --verify --deep --strict` passed on a cached Release
build).

Debug info then names files as `/^src/…` instead of the checkout's path.
lldb still breaks on symbols and file names; to see source by full path,
`settings set target.source-map /^src <checkout>`.

SwiftPM has no such cache from the command line (Swift 6.4.2): `swift build`
passes no build settings to its build engine and ignores them in the
environment, and `-Xswiftc -cache-compile-job` stops with "stat cache file
not found". `swift test --scratch-path` keeps an incremental build per
scratch folder, which the merge gate reuses.

### A new worktree

Git ignores four things a build needs: `Browser/Resources/Blocklists/`
(built by `mise run blocklists`, [Block lists](#block-lists)), the PDF.js
bundle (`mise run pdfjs`), `Config/Local.xcconfig` and `mise.local.toml`.
A new worktree has none of them, so run this once after `mise trust &&
mise install`:

```bash
mise run setup
```

It copies the block lists and the two files from the repository's main
checkout, and bundles PDF.js when the bundle is missing or not the version
`Vendor/pdfjs/package.json` names (`scripts/worktree-inputs.sh`). The merge
gate runs it on its merge tree and the milestone check on its checkout, so
neither fails at its first build. On 2026-11-15 the milestone check in a new
worktree ran lint and every package test, then failed at the UI build for
want of the block lists.

### Iterating on a change

While a change is in progress, run what it touches and nothing more. Every
package test runs in the merge gate; the UI test classes and the full phone
remote suites run in [the milestone check](#the-milestone-check). Take a
simulator from [the pool](#the-simulator-pool) first.

```bash
export DEVLOCK_TOKEN=<your-task>
udid=$(mise run sim -- claim tv "<task>: <what for>")
app=$(mise run build:sim -- "$udid")                  # Debug, this simulator only
xcrun simctl install "$udid" "$app"
mise run test:only -- RemoteKeysTests                 # a suite, a test, or a regex: 'A|B'
mise run ui:only -- --sim "$udid" FocusTransitions/testMenuHome
mise run e2e:quick -- --sim "$udid"                   # only for the remote, its panel, the loader, profiles
mise run lint
mise run sim -- release "$udid"
```

- **The build.** `build:sim` builds Debug for one simulator: one architecture
  (arm64) and no whole-module optimisation, through the compile cache, into
  `$WB_WORK_ROOT/DerivedData/<checkout folder>`. Run through mise it takes
  `WB_WORK_ROOT` from `mise.local.toml`, so the cache is the shared one; a
  bare `scripts/xcodebuild.sh` from a shell without that variable fills
  `build/xcode-cas` in the checkout instead. Release, `generic/platform=tvOS`
  or the TV's id are for a build that goes onto the TV.
- **Package tests.** `test:only` passes its argument to `swift test
  --filter` under the `native-tests` lock, with the same build folder as
  `mise run test`, so the two never compile the package twice.
- **UI tests.** `ui:only` builds the app and the UI tests (Debug, the same
  DerivedData as `build:sim`, so after it only the tests compile) the first
  time, then runs `xcodebuild test-without-building -only-testing:…` under
  the `native-tests` lock. Pass `--build` after changing the app or the
  tests; it does not notice by itself. Each class starts on a fresh install:
  the script uninstalls the app, resets the simulator's keychain and privacy
  grants, as a pool claim does, and installs the build again, then runs that
  class's tests. A class that failed halfway once left a PIN-locked profile,
  and the next two classes failed in full
  ([`2026-11-15-ui-failed-pin-test-locks-later-classes.md`](bugs/2026-11-15-ui-failed-pin-test-locks-later-classes.md)).
  Every class runs after one failed; the exit status says whether any did.
  `--keep-install` runs them all in one xcodebuild run on the app as it is
  installed, the old behaviour. A minute for each test of the class, at
  least 1800 s, bounds a class's run, or `WB_UI_TIMEOUT` (seconds). A test
  that skipped itself or never ran (a renamed one) fails the run and is
  named, as in [the milestone check](#the-milestone-check). It starts this checkout's test
  server for the run on a free port from 8300 (HTTPS on the next one) and
  passes it as `TEST_RUNNER_WB_SERVER`. It used to reuse whatever answered
  on 8200, often another worktree's server, which lacked the branch's new
  pages. The port counts only once its own server listens on it: two runs
  started together once picked the same port, and one ran its tests
  against the other's server until that run ended (2026-12-17). A
  `TEST_RUNNER_WB_SERVER` you set yourself is kept. `--release` builds and tests Release,
  as the milestone check does.
- **Before handing back:** `mise run lint`, the change's own tests and a
  Debug simulator build pass, and the hand-back names the tests that ran.

Measured on 2026-11-08 (load average 15 to 25): after a one-line change
in a test file, `test:only -- RemoteKeysTests` (9 tests) took 4 to 6 s
where `mise run test` (1,102 tests) took 34 s; in a new build folder, where
the whole package compiles, `test:only` took 44 s. The Debug build for one
simulator took 32 s in a new worktree with empty DerivedData, the cache
filled by other worktrees. `ui:only -- --sim <udid>
FocusTransitions/testMenuHome` took 39 s the first time (the UI tests built,
the app already built) and 19 s the second (the test itself 11.5 s); the
command this page gave before, `xcodebuild test` for the same test, took
116 s with new DerivedData and 32 s the second time, with no test server
running, so the test failed after 5 s.

### Timing in tests

The package tests run in parallel, and a CI runner can be starved for longer
than any bound a test sets: on 2026-12-17 a task that does nothing took 33.8 s
to be waited for, and a `< .seconds(30)` check failed although the code was
right. So a package test judges by what happened, never by how much wall time
passed: a signal the code gives (a gate the test holds, a count the stub server
keeps), the CPU time the work took (`threadCPUTime` in BrowserCoreTests), or,
for something that should happen, a wait with a budget only a hang reaches
(`poll(until:)` in RemoteServerTests, a minute) that returns as soon as it
does. A check that nothing arrives waits out a short window instead
(`RawClient.arrived(within:)`); a starved run only makes it longer.
A suite's `.timeLimit` catches a hang only when the test can stop: Swift
Testing records the limit and cancels the test, then waits for its tasks,
and a task suspended in a continuation that nothing resumes never ends
(measured 2026-12-17, a run that hung 7 minutes past its 1-minute limit).
A stand-in for a callback that never comes resumes on cancellation
(`withTaskCancellationHandler`), as `ProfileLeaveTests` does. A stand-in
in a task of its own, as in `DeadlineTests`, gets no cancellation from the
test, so the test passes its own on (`task.cancel()` in its `onCancel`). A
callback the code answers before it returns is read at once, with no
continuation (`FetchRedirectGuardTests`). `mise run lint:test-continuations`
(in `mise run lint`) fails on a continuation in a package test outside a
cancellation handler's operation; a deliberate one carries
`// continuation-ok: <why>` on its line or the line above. It also fails
on a duration as long as the file's own time limit or longer, because
`Deadline.wait` ignores cancellation: a test that gives it a day waits a
day once Deadline breaks (`// time-limit-ok: <why>` for a deliberate one).
`mise run lint:wall-time` (in `mise run lint`) fails on an `#expect` or
`#require` that compares elapsed wall time with a bound; a deliberate one
carries `// wall-time-ok: <why>` on its line or the line above.

### Merging a branch

`scripts/merge-gate.sh` (`mise run gate -- <branch>`) is how a branch
reaches main. In a scratch worktree (`$WB_WORK_ROOT/merge-worktree`) it
makes a real merge commit of the branch onto `origin/main`, copies in what
git ignores but a build needs (`Config/Local.xcconfig`, `mise.local.toml`,
the bundled block lists), and runs `mise run lint` and `mise run test:scripts`
(CI's "Scripts' tests" step, which the gate skipped until 2026-12-18, when
a test counting the app's marked alert lists failed main's CI for four
merges in a row while every gate passed), then a Release build for
the Apple TV and every package test at the same time, each under its own
lock (`xcode-build`, `native-tests`). When one of the two fails, the gate
stops the other (devlock ends what it started) and says which failed. When
the merge touches `scripts/blocklists/` or `Packages/BrowserCore/`, it also
runs `mise run build:tools` after the lint. That task compiles the block
list builder and `rule-dump`, which link BrowserBlocking but which the app
build and the package tests never compile. On 2026-11-09 a merge (e13edd9)
broke the builder and every gate step still passed; the next
`mise run blocklists` was the first thing to fail. The gate pushes and
fast-forwards this checkout only if every step passes; `--install` then
puts the merged build on the TV.
Your checkout and its uncommitted work are never touched.

**It compiles the UI tests too.** Beside the Release build and the package
tests, a third job builds the UI test target: a Debug `build-for-testing`
for the simulator (arm64 only, as `build:sim` builds, so the app's sources
come mostly from the compile cache), into
`$WB_WORK_ROOT/DerivedData/merge-uitests`, under its own `xcode-build`
lock. It runs no test. Neither of the other two jobs compiles that target,
and on 2026-11-15 two merges that crossed broke it on main: one moved the
focus helpers from `ToolbarPath` to `FocusLook`, the other added a call to
the old place in `TapToClickUITests`. Every gate passed, and the next
agent's `ui:only --build` was the first thing to fail (`TEST BUILD
FAILED`). A failure now stops the gate with `UI TESTS DO NOT COMPILE` and
the first errors. With `--e2e` the Release simulator build is a
`build-for-testing` instead, which compiles the UI tests as well, and the
Debug job is skipped.

Without `--ui-smoke` (below) the UI tests do not run there, so what the
browser's scripts replace in the page's world is also checked by a package
test the gate always runs:
`PageWorldScriptsTests` runs the page-world scripts as the app injects them
(`PageWorldScripts`) against stand-ins of WebKit's prototypes and fails on
any built-in they replace that is not on its allowed list, each entry with
its reason. On 2026-12-16 the subtitle hook's four readers reached main
past the gate, and only `PageIsolationTests` noticed
([`2026-12-17-fetched-subtitle-hooks-on-every-page.md`](bugs/2026-12-17-fetched-subtitle-hooks-on-every-page.md)).

**`--ui-smoke` runs a few UI tests.** Add it for a branch that touches the
page-world scripts (`PageWorldScripts`, userscripts), a page's windows
(`window.open`, pop-ups) or the video shim. After the builds, and before
the e2e checks when `--e2e` is given too, the gate claims a simulator from
[the pool](#the-simulator-pool) and runs the cases in
`scripts/gate/ui-smoke.txt`, one per line with its reason. They run on
the gate's own UI test build, the Debug one or with `--e2e` the Release
simulator build, so nothing is built twice: the merged tree's
`scripts/ui/only.sh --derived-data <dir>` runs them with
`test-without-building`, each class on a fresh install with the merged
tree's test server. A case counts only on its own `passed` line, so a
renamed case that runs nothing stops the gate (`these cases did not
run`), and `scripts/gate/ui-smoke-step.test.mts` checks that every listed
case exists. The step is `scripts/gate/ui-smoke-step.sh`, this checkout's
copy; the list comes from the merged tree, so a branch that renames a case
renames it there too. The pool needs devlock, so without it the gate
stops before it merges. A docs-only merge skips the smoke. Log:
`merge-logs/ui-smoke.log`.

A failure is judged as the e2e step's is, by the load during the run
(below). With the load under the limit throughout it stops the gate
before the push. While the load reached the limit, the step keeps the log,
releases the simulator, waits for a quiet Mac (at most 15 minutes), and
runs the failed cases once more. A pass then lets the merge through, and
the gate prints `UI smoke passed on the second run` with the cases that
failed the first time, so a flaky pass stays visible. A second failure
stops the gate.

Measured on 2026-12-17, three cases, no quiet Mac that day: in a gate run
(throwaway clone, local origin) the step took 229 s at a load of 350 to
511. Of that, the claim took about 90 s to slim and boot a shut-down pool
simulator, xcodebuild's run 136 s, the tests 39 s. Run alone again on the
same build with the simulator still booted, it took 103 s at a load
falling from 155 to 48 (tests 26 s). Expect about 2 minutes when a pool
simulator is booted, and a minute or two more when one has to boot.

Measured on 2026-11-15 (load average 45 to 140, other agents building), in
a throwaway clone with a local origin and its own `WB_WORK_ROOT` sharing
the compile cache: a branch that put the broken call back failed after
120 s with `UI TESTS DO NOT COMPILE` and the two errors, nothing pushed;
a branch that compiled passed in 178 s (lint 11 s, the Release build done
after 34 s, the UI tests after 70 s, the package tests after 161 s). The
`xcode-build` lock lets one build run at a time, so the UI test job waits
for the Release build or the other way round; the package tests took
longer than both, so the job added no time to that run. On its own, the
Debug `build-for-testing` took 60 s in new DerivedData and 7 s again with
nothing changed. With `--e2e`, a Release `build-for-testing` for the
simulator after a Release `build` in the same folder took 30 s (16 and
10 s once both were warm), which is what the UI tests add there.

With `--e2e` it also builds Release for the simulator, the UI tests
included (into `$WB_WORK_ROOT/DerivedData/merge-sim`), creates a simulator `MergeGate-e2e`
(slim with the pool's profile before its first boot, [Slim simulators](#slim-simulators)),
runs the phone remote's quick tier (`mise run e2e:quick`, about a minute)
and deletes the simulator, before it pushes (not for a docs-only merge,
which skips the builds). Use it for a branch that
touches the remote, the panel, the loader or profiles; it adds the
simulator build (a few minutes the first time, less once its DerivedData
exists). It is not on by default: most branches do not touch the remote,
and the full suites remain the check before merging one that does.

**It judges the checks by the load they ran under.** The checks have
timeouts of seconds and run on the same Mac as other branches' builds and
UI tests and other projects' simulators; under load a different one timed
out each time
([`2026-11-15-e2e-fails-under-heavy-load.md`](bugs/2026-11-15-e2e-fails-under-heavy-load.md)),
and the load can rise after they start
([`2026-11-21-e2e-load-rises-during-run.md`](bugs/2026-11-21-e2e-load-rises-during-run.md)).
The e2e step is `scripts/gate/e2e-step.sh`, this checkout's copy, so a
branch cannot change how it is judged. After the simulator is booted and
the app installed, `scripts/gate/wait-for-quiet.mts` looks at the one-minute
load average at once and every 15 s until it is under 2 times the logical
cores (20 on this 10-core Mac), printing `[load]` lines with the load and
the seconds waited. A quiet Mac costs no time. After 15 minutes it stops
waiting, prints `WARNING: load … is still not under 20`, and the checks run
anyway. `scripts/gate/watch-load.mts` then runs them and looks at the load
every 5 s, the first look and one after the end included; its `[load]` line
(start, highest and when, end) goes into the gate's output and the log.

- A failure with the load under the limit at every look is the branch's:
  `E2E FAILED with the load under the limit throughout`.
- A failure while the load reached the limit keeps its log, and the checks
  run once more on a new simulator, after another wait. A second one stops
  the gate with `E2E FAILED twice, each time while the Mac was busy: not
  yet a verdict on the branch`: run the gate again when the Mac is quieter.
- A pass counts on any Mac. When the load reached the limit, the gate adds
  `passed on a busy Mac`. A check that proves a refusal with the TV's
  answer, its log or a barrier cannot pass by mistake there; the few that
  rest on a fixed wait say so at the end of their line (`a fixed wait of
  N s: <why>`), and those can
  ([`2026-11-21-e2e-refusal-checks-pass-under-load.md`](bugs/2026-11-21-e2e-refusal-checks-pass-under-load.md),
  [Refusal checks](#refusal-checks)).

`WB_GATE_LOAD_MAX` and `WB_GATE_LOAD_WAIT_S` change the limit and the longest
wait. The limit is a judgement: failures were seen from a load of 41 up
(passes also happened at 195), and a gate with nothing else running
measured 15 to 25. Nothing holds other agents back during the checks: the
gate takes no `native-tests` slot for them (the bug file compares that), and
a `remote-e2e` lock held by another e2e run delays them after the wait. On a
busy Mac the e2e step can take 35 to 45 minutes: two waits and two runs.

A release-please PR merges through the gate too
([`CONTRIBUTING.md`](../CONTRIBUTING.md#releases)):
`mise run gate -- origin/release-please--branches--main`.

On conflicts it stops and names the files. The stopped merge moves to a
worktree of its own branch, `$WB_WORK_ROOT/merge-held/<branch>` (slashes
become dashes), so a gate queued behind it cannot start over it. Resolve
them there, commit, and run it again with `--continue`, which moves the
merge back and starts at the lint. `--continue` also picks up a merge
whose lint or tests failed. It stops when that worktree holds another
branch's merge, when the branch has moved on since, or when anything there
is not committed: the steps read the files, and the push sends a commit.
At the end the gate pushes the commit it started with, and stops when the
worktree changed meanwhile
([bug](bugs/2026-12-22-merge-gate-continue-pushes-other-than-it-tested.md)). The
logs are in `$WB_WORK_ROOT/merge-logs`, and the gate prints each step's
time (lock waits included). Every run writes the same log files, so a failed
step's log is also kept as `merge-logs/failed/<time>-<branch>-<step>.log`,
and the failure message names that copy (`scripts/gate/keep-log.sh`). Run it
in the background.

Measured on 2026-11-08 in a throwaway clone with a local origin, on
branches that each changed one line of BrowserCore (so both the Release
build and the package tests had to compile), with warm DerivedData and
compile cache, load average 15 to 25. One step after the other the gate
took 94 and 95 s; side by side it took 61 and 70 s (lint 5 to 10 s, the
build done after 37 to 39 s, the tests after 52 to 57 s). Swap use did not
grow during the runs. A branch whose app target did not compile failed
after 37 s, with the tests stopped and their lock released at once. Before
the compile cache, a code merge took 2 minutes 20 s.

The gate merges String Catalogs (`*.xcstrings`) with
`scripts/git/merge-xcstrings.py` ([String Catalog
merges](#string-catalog-merges)), so two branches that add strings do not
stop it.

A merge that changes only files under `docs/` and Markdown files at the
root (`README.md`, `AGENTS.md` and the like) takes a fast path: the lint
runs, the Release build and the package tests do not, and `--install`
installs nothing, since the app did not change. No build step or test reads
those files. Any other file, including the old side of a file moved into
`docs/`, takes the full path. The gate prints which path it took and, for
the full one, the first file that made it full. The fast path took 11 s
on 2026-11-08.

### The milestone check

`mise run full-check` (`scripts/full-check.sh`) runs everything the
repository can test without the Apple TV: `mise run lint`, every package
test, the distribution build and its binary check (`lint:distribution`,
[The distribution build](#the-distribution-build)), a Release build of the app and the UI tests,
every UI test class but `Monkey`, `RemotePresses` and `ReadmeScreenshots`,
each on a fresh install (`ui:only`, below), and the phone remote's full `e2e`
and `e2e-secure` on that build. The UI classes and the remote's suites run in
three pool simulators at the same time (`WB_UI_SIMS=2` or `1` on a Mac short
of memory). They are jobs, the longest
first: a simulator that is done with one takes the next, and a class longer
than 10 minutes is several jobs (`scripts/ui/classes.py jobs`, with the
seconds of each class in `scripts/ui/seconds.txt`). The script reads the classes from
`BrowserUITests/`, so a new class joins the check without an edit. Each step
runs under its own lock, every step runs even after one failed, and it ends
with one line per step and its time; the exit status is non-zero when any
failed. Logs: `$WB_WORK_ROOT/full-check/<checkout folder>/`; a failed step's
log is also kept in its `failed/` folder under the time and commit, so the
next run cannot overwrite it.

A test that skipped itself or never ran does not pass. xcodebuild ends with
0 for both, so the log of each run is read again (`scripts/ui/results.py`):
every declared test must have run, and the log of all jobs together once more
against every declared test of every class, so that no job can go missing. A
skipped one must be on the short
list in `scripts/ui/known-skips.txt`, with the reason it gave. The summary
names each test left out and why, the allowed ones too
([bug](bugs/2026-12-23-full-check-passes-with-skipped-tests.md)). A line in
that list needs a limit of the simulator that no code can change.

A run in which every step passed is recorded, and the merge gate merges a
release PR only when `main`'s code has such a record
([Releases](../CONTRIBUTING.md#releases),
`scripts/gate/full-check-passed.sh`). The record is for a commit, so a
checkout with anything else in it is not recorded, a new file nobody added to
git included; the check says so as it starts and at its end.

```bash
DEVLOCK_TOKEN=<your-task> mise run full-check
```

It is for the end of a batch of work and before the repository goes
public, not for every branch: the merge gate already runs every package
test. The first run, on 2026-11-08, took 29 minutes: lint 5 s, the package
tests 32 s, the build and 55 UI tests 26 minutes, `e2e` 102 s and
`e2e-secure` 56 s. Two checks failed, both open bugs:
`testHoldPlayPauseOpensMenuWhileMediaPlays`
([`2026-11-08-held-play-pause-missed.md`](bugs/2026-11-08-held-play-pause-missed.md))
and e2e's profile deletion
([`2026-11-08-e2e-profile-delete-alert.md`](bugs/2026-11-08-e2e-profile-delete-alert.md)). The monkey test and `RemotePresses` (presses on the Apple TV) are not
part of it.

Until 2026-11-15 it ran only three UI classes. The check on that day ran
the other seven by hand, and `StorageSurvivalTests` failed in a path the
three never took
([`2026-11-15-ui-storage-survival-play-pause-address.md`](bugs/2026-11-15-ui-storage-survival-play-pause-address.md)).
From that day's logs, the ten classes take about 58 minutes of test time
(`FocusTransitions` 1,908 s, `SmartFocusTests` 407 s, `PlaybackHardening`
390 s, `ProfileTests` 192 s, `SidebarTests` 167 s, `TabHistoryTests` 164 s,
`PlayerAndSignIn` 105 s, `StorageSurvivalTests` 86 s, `AllTabsTests` 22 s,
`TrustedClickTests` 14 s), the seven added classes about 21 of them, plus
a reinstall and an xcodebuild start for each class.

On 2026-12-23 the classes took 3 h 40 min in one simulator, and the fixed
bound of 2700 s a class ended `PlaybackHardening` with 28 of its 124 tests
never run. So the bound now follows the number of tests, a run it ends says
so in the summary, and the classes were split over two simulators, as many
tests in each. On 2027-01-02 that took 2 h 6 min, and one simulator worked
9 minutes longer than the other. As jobs in three simulators it took 90
minutes the same evening
([the Mac's load and memory](research/2027-01-02-ui-test-time.md#three-simulators)).

#### Where the UI tests' time goes

[The note of 2027-01-02](research/2027-01-02-ui-test-time.md) has it by class,
with the script that reads it from a log. Three rules came out of it:

- **Wait with `waitForExistence`, `waitForNonExistence` or
  `PredicateExpectation`** (`BrowserUITests/Waits.swift`). They look at once
  and then every 0.1 s, where XCTest's own look for the first time after a
  second. The first two take the place of XCTest's by their names;
  `lint:ui-waits` fails on an `XCTNSPredicateExpectation`. A press keeps its
  second: none of them ends sooner than that after one, because tvOS drops a
  press that comes while the screen still moves.
- **Walk a list with `FocusLook.walk`, close the native player with
  `FocusLook.pressMenu`.** The walk stops at the list's end. Menu is
  pressed again after three seconds, or sooner when a button of the
  browser's own took focus: only that says that the player is gone.
- **A fixed pause is for what must not happen** (no second request, no alert),
  or for a film that has to play on. For what should happen, wait for it. That
  goes for the app's log too: `waitForAppLog`, not one read after a wait that
  now ends at once. `testOwnTrackAfterTheFetchedFileTakesItsPlace` read it
  before the app had the page's track, and failed the first full check with
  the new waits.

### The fresh-clone check

`mise run fresh-clone-check` (`scripts/fresh-clone-check.sh`) checks what
someone who has just cloned the repository gets. It clones this checkout's
HEAD with `git clone --no-local` into `$WB_WORK_ROOT/fresh-clone-<time>/repo`
(default `build/`), so the clone has no `Config/Local.xcconfig`, no
`mise.local.toml` and no block lists, and runs in it, each step only after
the one before passed:

1. `mise trust && mise install`
2. `mise run blocklists`
3. `mise run pdfjs`
4. `mise run lint`
5. `mise run test`
6. a Debug build for the tvOS simulator with signing off
   (`CODE_SIGNING_ALLOWED=NO`, `generic/platform=tvOS Simulator`, arm64)

Every step runs with devlock hidden from `PATH` and without `WB_WORK_ROOT`,
so the locks fall back ([Locks](#locks)) and every build lands inside the
clone, starting cold. It prints each step's result and time, keeps the logs
in `fresh-clone-<time>/logs/` and deletes the clone at the end, passed or
not, unless `-- --keep`. Only committed work is checked.

```bash
mise run fresh-clone-check
```

The package tests run without the `native-tests` lock there, so run nothing
else heavy at the same time. Run it before the repository goes public and
after a change to the toolchain, the setup steps or the locks, next to the
milestone check.

### String Catalog merges

`Browser/Resources/Localizable.xcstrings` is one JSON file with its keys
sorted, so two branches that each add a string usually change neighbouring
lines, and git's line merge calls that a conflict. `.gitattributes` gives
`*.xcstrings` the `xcstrings` merge driver, `scripts/git/merge-xcstrings.py`:
a three-way merge of the JSON, string by string and, inside a string,
language by language and field by field. Only a value both sides changed
differently (two translations of one string) still stops the merge, and the
driver names it. It writes the file the way Xcode does, so a clean merge
leaves no formatting diff.

The merge gate passes the driver with `git -c`. For your own merges (main
into a branch), set it once per clone; worktrees share the setting:

```bash
git config merge.xcstrings.driver '/usr/bin/python3 -I scripts/git/merge-xcstrings.py %O %A %B %P'
```

Without it git falls back to its line merge. `mise run test:scripts` runs
the driver's tests: real git merges in a scratch repository on top of the
app's own catalog, where two neighbouring new strings conflict without the
driver and merge with it.

### Project file order

Xcode rewrites `Browser.xcodeproj/project.pbxproj` whenever it opens the
project. It sorts the objects in each `/* Begin … section */` by ID and
sorts a `membershipExceptions` list case-insensitively. An entry added in
any other order comes back as a change nobody made. That change marks the
build stamp `-dirty` and blocks fast-forwards. It happened with the
exception list (8de3fb3) and with a package product dependency on
2026-11-09.

`lint:pbxproj` (`scripts/lint/pbxproj-order.py`, part of `mise run lint`)
fails on either kind of misordering. `mise run lint:pbxproj -- --fix` writes
Xcode's order: applied to the misordered file, the result matched Xcode's
own rewrite byte for byte. So after editing the project file by hand, run
the fix rather than opening Xcode to tidy it.

## Block lists

The app bundles its ad and tracker block lists, built from their sources
by `scripts/blocklists/build.sh`:

```bash
scripts/blocklists/build.sh
```

1. It builds `blocklist-builder` (`scripts/blocklists`), which uses the same
   BrowserCore and BrowserBlocking code as the app to read, group and convert
   the lists. The converter is AdGuard's SafariConverterLib, linked at the
   revision `Packages/BrowserCore/Package.swift` pins (v4.3.4, `44a3ba4`), with
   its dependencies at the revisions in the committed `Package.resolved`
   (`--force-resolved-versions` refuses anything else).
2. The builder fetches the default lists with their `!#include` files,
   applies uBlock Origin's `!#if` conditions (only `env_safari` is true),
   converts each list alone for its rule count, converts each group for
   Safari 26, and writes `blocklist-<group>.json`, both catalogs and
   `blocklist-manifest.json` (addresses, fetch time, SHA-256 of each list
   and group, rule counts) to `Browser/Resources/Blocklists/`.

The build and the downloads live in `$WB_WORK_ROOT/blocklists`
([Work folder](#work-folder)); `BLOCKLIST_WORK` moves them on their own. A
run takes about 30 seconds once the builder is built.

Git ignores the output: three JSON files of 1 to 10 MB each would bloat the
history at every refresh. The Browser target's "Check Block Lists" build
phase stops the build with an error naming the script while the manifest is
missing, and prints a note once it is older than 14 days. The build never
fetches anything itself.

### Comparing the conversion with uBO's and AdGuard's reading

`mise run rule-compare` (`scripts/blocklists/compare.mts`) checks that each
rule of the built groups reaches WebKit and the page meaning what it means
in uBlock Origin or AdGuard. The scriptlet bug of 2026-11-08 changed what 149
of 776 shipped rules did without any test noticing ([`2026-11-08-scriptlet-backslash.md`](bugs/2026-11-08-scriptlet-backslash.md));
this is the check that would have caught it. Run it after `mise run
blocklists`, and after any change to the converter, `ConverterInput` or
`Badfilter`:

```bash
mise run rule-compare                  # the groups in $WB_WORK_ROOT/blocklists/lists
mise run rule-compare -- --update      # accept the current differences as the baseline
mise run rule-compare -- --lists <dir> --work <dir> --no-build
```

Two readings of each `group-<name>.txt` (the exact text the converter gets):

- **The pipeline's**, from `rule-dump` (`scripts/blocklists/RuleDump`, built
  with the builder's package): what `ConverterInput` and `Badfilter` drop or
  route, the converter's rewrite and parse, whether the group's conversion
  wrote the rule to the advanced rules, and what the engine reads back from
  that text, down to a scriptlet's name and arguments and whether AdGuard's
  library has that name. It also writes the group's JSON.
- **The reference**, `scripts/blocklists/reference.mts`, which uses no
  converter code: uBO's argument rules (`arglist-parser.js`,
  `static-filtering-parser.js`), AdGuard's (AGTree's scriptlet body parser
  and `removeQuotesAndUnescape`), the rule syntax and modifiers from both
  projects' documentation, and which selector operators WebKit, Extended CSS
  and only uBO have. `mise run test:scripts` holds it to cases from those
  parsers, the 2026-11-08 bug's rule first.

A third check asks WebKit itself: `selector-check.swift` runs every hiding
selector of the JSON through `document.querySelector` in an offscreen
WKWebView on the Mac. WebKit drops a `css-display-none` rule whose selector
list does not parse, and the converter joins up to 250 selectors into one
rule, so one bad selector loses the rest; the summary counts those rules
per group.

`exception-scope.swift`, next to it, asks WebKit how far an exception
reaches: it loads the test server's `/my-filters` with a block, a hiding
rule and `ignore-previous-rules` rules in several arrangements (another
list, before, after) and prints what the page reports. My Filters'
exceptions go after every group's rules because of its answer
([`engine.md`](engine.md#my-filters)). Run it with the test server up:
`xcrun swiftc -O -o <dir>/exception-scope scripts/blocklists/exception-scope.swift`,
then `<dir>/exception-scope http://127.0.0.1:8000`.

Each disagreement gets a cause and a kind: `changed` (the rule means
something else on the page), `misread` (the pipeline runs a rule its own
syntax rejects), `dropped` (the reference reads it, the pipeline loses it)
and `expected` (a documented loss: HTML filtering, raw JavaScript,
modifiers WebKit cannot express, scriptlet names AdGuard's library lacks).
The run prints a table per group, network rules by kind, and writes every
rule behind each cause to `<work>/findings.jsonl` (default
`$WB_WORK_ROOT/rule-compare`). That file holds rule text with site names;
keep it out of the repository.

`scripts/blocklists/rule-compare-baseline.json` keeps every cause's count
and, for `changed` and `misread`, a SHA-256 prefix of each rule (never the
text). A run fails on a cause the baseline lacks and on a `changed` or
`misread` rule it did not accept; counts that move with new lists only
print. Accept a difference with `--update` and say why in the commit. The
first run on the 2026-11-08 lists takes about 25 s (the dump about 13 s for
all six groups). With the old backslash bug put back in the vendored parser
it failed with 18 uBO and 5 AdGuard rules whose arguments differ.

What it found on the 2026-11-08 lists, and what is left in the baseline:

| Cause | Rules | Status |
| --- | ---: | --- |
| Hiding selectors WebKit rejects in the JSON, and valid selectors lost with them | 344, 520 | fixed (`b519419`, [`2026-11-08-hiding-rule-parse-failure.md`](bugs/2026-11-08-hiding-rule-parse-failure.md)) |
| Scriptlet exception written with another alias than its rule (`#@#+js(set, …)` for `+js(set-constant, …)`): the engine matches exceptions by text, so it turns nothing off | 8 | fixed (`a2e5bf5`, [`2026-11-08-scriptlet-exception-alias.md`](bugs/2026-11-08-scriptlet-exception-alias.md)) |
| Rule mixing page-level options and content types (`@@…$script,xhr,ghide`, `$xhr,popup`): the converter keeps only the page-level part | 12 | open |
| uBO scriptlet rule with a regex domain: the rewrite takes the first `(` of the line, so the name is garbage and the rule is skipped | 5 | open, known |
| `$denyallow` with uBO's `from=`, and uBO's `$top`: dropped as unsupported | 29 | open |
| uBO domain with a path (`site/path##…`): kept as a hostname with a slash, matches nothing | 6 | open |
| Non-ASCII URL pattern: dropped (the converter wants punycode) | 5 | open |
| uBO `*` mixed with negated domains (`*,~a.example##…`): dropped | 2 | open, known |
| Scriptlet arguments that differ from uBO's or AdGuard's reading | 0 | the check above |

### Site smoke corpus

`mise run smoke` (`scripts/smoke/sites.mts`) opens the mainstream sites in
`scripts/smoke/sites.json` (news, video, shopping, reference; keep it to
well-known sites) in your own simulator, each in a fresh launch of the
installed app, once with blocking on and once off (`-settings.blockAds NO`),
so a wall the site puts up itself is told apart from one a rule causes:

```bash
xcrun simctl install <sim-udid> <path/to/Browser.app>   # a build with the bundled lists
mise run smoke -- --sim <sim-udid>                       # both passes, against the baseline
mise run smoke -- --sim <sim-udid> --pass on --only bbc  # one site, blocking on
mise run smoke -- --sim <sim-udid> --update              # write the baseline
```

A first launch waits for "Block lists ready" (the compile and the advanced
rules engine), then each site launches with `-WBOpenURL`, `-WBPageProbe` and
`-WBPageProbeDelay 8`. The probe reports the page's `readyState` and text
length, whether a 600-point scroll moved it (or it fits the screen), a scroll
lock (`overflow: hidden` or a fixed body on a page taller than the screen), a
blur on the page or on a fixed layer, and how much of the screen the largest
fixed layer covers. The diagnostics log adds the scriptlets and CSS each
page got (`Advanced rules for …`), every rule the advanced rule guard
found, and web content process ends. A site counts as loaded with more than
200 characters of text, and as covered when a fixed layer takes more than
half the screen. The run prints one line per site and pass, then the sites
that are worse with blocking on than off, and writes
`$WB_WORK_ROOT/site-smoke/<time>/results.json`.

`scripts/smoke/sites-baseline.json` keeps each site's verdicts and the
guard's reasons per pass, nothing of the page. A run fails when a site is
worse than the baseline (no longer loads or scrolls, newly locked, blurred
or covered) or the guard stops a rule the baseline does not list. Sites
change by the day: rerun a site that fails once before calling it a
regression.

First run, 2026-11-08 (simulator `WebBrowser-Testbed-Cmp`, Apple TV 4K
(2nd generation), tvOS 27.2, Release, the lists of that day with the hiding
rule fix): 16 of the 20 sites loaded, scrolled and were neither locked,
blurred nor covered, with blocking on and off alike; each got 4 to 36
scriptlets with blocking on (YouTube 73 over its redirects). The guard
stopped no rule and no web content process ended. The four others are the
same with blocking off, so the sites' own: IMDb and weather.com scroll an
inner element, not the window, so the probe's scroll does not move them;
YouTube's signed-out home has under 200 characters of text, and Amazon
showed a check page of 30 elements in both passes. eBay once showed a short
page with blocking on and a full-screen layer with it off; three runs of
both passes after that were fine, so it is in the baseline as fine. A second
full run against the baseline passed, with Amazon loading in both passes
this time: such pages come and go. A full run of both passes took about 13
minutes.

## The simulator pool

Agents take a simulator from a small pool instead of creating one per task:
`WB-Pool-tv1` to `WB-Pool-tv5` (Apple TV 4K (2nd generation), tvOS 27.2)
and `WB-Pool-ios1` (iPhone 17 Pro, iOS 27.2). `scripts/sim/pool.mts`
creates each the first time it is claimed. The third Apple TV came on
2026-11-14, when three agents building design stages side by side kept
waiting for two (owner's decision); the fourth and fifth the same day, once
the simulators ran [slim](#slim-simulators) at half the memory.

```bash
export DEVLOCK_TOKEN=<your-task>                       # one per agent, see below
udid=$(mise run sim -- claim tv "<task>: <what for>")  # or ios; prints the UDID once it is booted
mise run sim -- status                                  # each simulator's state and holder
mise run sim -- release "$udid"                         # when done; --erase wipes it
```

The pool needs devlock: only its locks say which simulator is free. Without
devlock, `mise run sim` fails and says so. Use a simulator of your own then
(`xcrun simctl list devices tvOS` lists them) and pass its UDID to
`mise run build:sim -- <udid>` and `mise run ui:only -- --sim <udid> <Class>`.
`mise run full-check` claims from the pool, so it needs devlock too.

- **One holder each.** Each simulator has its own devlock lock,
  `sim-<name>`, taken with `devlock acquire`, so it outlives the command (ttl
  3 hours; a fourth argument sets it in seconds). `DEVLOCK_TOKEN` must name
  your task: subagents of one session share the session id, and with it
  would all hold the same simulator. Claiming again with the same token
  renews the lock and returns the same simulator. Use only the simulator you
  claimed, never another, claimed or not.
- **Waiting.** When every simulator of the kind is claimed, `claim` waits
  and tries again every 5 s (`--no-wait` fails instead); run it in the
  background then. A holder past its ttl whose session still runs is named
  with its socket: ask it, never break its lock.
- **Clean on both ends.** `release` uninstalls every app that is not the
  system's (the app and the UI test runner, with their data), resets the
  keychain (`simctl keychain reset`) and the privacy grants (`simctl privacy
  reset all`). A claim does the same, for a
  simulator whose last holder never released it. A check that needs a fresh
  install's first launch gets one with every claim. What a task leaves in a
  system app stays (on the iPhone, Safari's history); `release --erase`
  wipes the whole simulator, and the next boot then takes longer.
- **Its own phone-remote ports.** Simulators share the Mac's loopback, so
  each pool simulator has a range of its own: WB-Pool-tv1 47811 to 47813,
  WB-Pool-tv2 47821 to 47823, WB-Pool-ios1 47831 to 47833, WB-Pool-tv3
  47841 to 47843, WB-Pool-tv4 47851 to 47853, WB-Pool-tv5 47861 to 47863
  (`portBases` in
  `scripts/sim/pool.mts`; TCP for the page and the WebSocket, UDP for the
  secure transport). A claim writes the base into the simulator's global
  defaults (`simctl spawn <udid> defaults write -g WBRemotePortBase -int
  <n>`), which every launch there reads, a UI test's or a launch by hand
  included. The scripts also pass it as `-WBRemotePortBase <n>` and look
  for the app only there: `scripts/sim/ports.mts <udid>` prints the base,
  the pool's by the simulator's name, or for any other simulator one
  from 48000 to 48990 derived from its UDID. `e2e`, `e2e-secure`,
  `e2e:quick`, `wb -- launch` and the monkey pass it; `ui:only` hands it
  to the UI tests as `TEST_RUNNER_WB_REMOTE_PORT_BASE`, which
  `PhoneClient.portArguments` adds to the launch and `PhoneClient.connect`
  uses. On the TV (`--device`) no base is passed: a launch with the test
  secret listens on 47801 to 47803, and a normal launch on the TV's own
  port ([`remote.md`](remote.md#when-the-server-runs)).
- **Booted or shut down.** `release` shuts the simulator down, except that
  one idle Apple TV simulator stays booted while at least half the Mac's
  memory is available (`sysctl kern.memorystatus_level` at 50 or more). A
  claim takes a booted free simulator before a shut-down one. The iPhone is
  always shut down.

Measured on 2026-11-08 (tvOS 27.2, the Debug app, from the command to the
app launched; load average 35 to 55 unless noted):

| Path | Ready, app launched | Afterwards |
| --- | ---: | ---: |
| Before: `simctl create`, boot, install, launch | 11 to 12 s (11 to 26 s over ten runs at other loads) | shutdown and delete 3.5 s |
| Pool, simulator shut down | 6.6 s (5.6 to 11.7 s without the script) | release 2.8 s |
| Pool, simulator kept booted | 2.0 to 2.1 s | release 1.3 s |
| iPhone 17 Pro: create and boot / boot again | 36 to 38 s / 6 to 9 s | |

Under a load average of 150 to 260 (Spotlight indexing and other agents'
builds), a shut-down pool simulator took longer than a new one: 24 to 25 s
against 11 to 16 s. Booting from shut down, `bootstatus` returned after 1
to 2 s on some runs and the install then waited 10 to 13 s; on others
`bootstatus` itself took 13 s. So a shut-down simulator saves little over a
new one; the booted one is the fast path (measured at load average 40 to
55 only).

Why not all of them booted: an idle booted Apple TV simulator's 126
processes had a footprint of 3.9 to 4.1 GB (`footprint`), and the Mac's
used memory fell by 1.0 to 1.7 GB when one shut down (measured with other
agents running, so only roughly); an idle iPhone simulator's footprint was
6.0 to 7.3 GB. On a 16 GB Mac shared with builds, one idle simulator is the
limit.

**Key presses.** A booted Apple TV simulator sometimes stops taking key
presses until it reboots, while the agent channel still works
(`docs/bugs/2026-11-15-sim-stops-taking-key-presses.md`). A new claim of one
(not a renewal, which would put Settings in front of the holder's app)
launches tvOS's Settings app, which needs none of ours, presses Down (then
Up) with `scripts/sim/press.sh` and compares `xcrun simctl io <udid> screenshot` before
and after (Settings at rest gives the same picture every time; a moved focus
does not), then closes Settings. Output: `<name> takes key presses`. When
neither press changed the screen the claim says `<name> does not take key
presses: rebooting it`, shuts the simulator down, slims it again, boots it
and checks once more; if it is still deaf it says so and hands it out
anyway, with the advice to `release --erase`. It adds about 5 to 10 s to a
claim. When a press cannot be sent, or no screenshot can be taken, it checks
nothing and says only that (`<name>'s screen could not be read: key presses
are not checked`). The iPhone simulator is not checked.

To open a page from the Mac, use the app's URL scheme (the URL is
percent-encoded):

```bash
xcrun simctl openurl "$udid" "appletvbrowser://open?url=http%3A%2F%2F127.0.0.1%3A8000%2Fvideo"
```

A check that needs a device the pool lacks creates its own simulator, named
after the task, and deletes it afterwards.

### Slim simulators

The pool's simulators run slim, and so do the merge gate's `MergeGate-e2e`
simulators (`scripts/gate/e2e-step.sh`, same profile and fallback):
[SimSlim](https://github.com/MobAI-App/simslim)
keeps off the background services inside the simulator that the browser's
tests never use (Siri, Spotlight, iCloud account, App Store, AirDrop, Wallet,
Photos, Health, News and the like). The Mac itself is not changed: SimSlim
writes the simulator's own launchd overrides, in
`/private/var/tmp/com.apple.CoreSimulator.SimDevice.<udid>/disabled.plist`.

- **The profiles.** The Apple TVs use
  [`scripts/sim/slim-tv.json`](../scripts/sim/slim-tv.json): every category
  off but `web` (WebKit's ad attribution and web privacy services), plus
  `com.apple.syncdefaultsd` (the iCloud key-value store the app syncs
  through). The iPhone, which opens the phone remote's panel in Safari, uses
  [`scripts/sim/slim-ios.json`](../scripts/sim/slim-ios.json): every
  category off but `web`. Change a profile, not the simulators, and say why
  in it.
- **A claim applies it.** A shut-down simulator gets its profile before it
  boots; a booted one is checked with `simslim verify` and slimmed again
  (a reboot) only if it drifted, as an erase makes it stock. Without
  `simslim`, or if it fails, the claim goes on with a stock simulator and
  says so.
- **Install:** `brew install mobai-app/tap/simslim` (0.14.0, released
  2026-11-04, was the first; its source tarball's SHA-256 matched the tap's
  formula). `brew pin simslim` holds it until a new release is seven days
  old.
- **A test that fails only on a slim simulator:** run it again stock on
  the simulator you claimed (`simslim off <udid>`, which reboots it), and
  name the service in the bug or the profile. The next claim slims it
  again.
- **Never** `simslim watch` (it slims every simulator on the Mac, other
  agents' and Xcode's included), `disk-clean` or `clone`.

Measured on 2026-11-14 (tvOS 27.2, one Apple TV simulator, the Debug app on
a Wikipedia article, `simslim measure`, which sums each process's
footprint, so shared memory counts more than once; three other agents were
building):

| | Processes | Footprint |
| --- | ---: | ---: |
| Stock | 111 | 3.69 GB |
| Every category off but web, connectivity, store, iCloud and other | 75 | 2.15 GB |
| `slim-tv.json` | 57 | 1.65 GB |

Of the 1.77 GB left, tvOS's own interface (HeadBoard, PineBoard,
TVSystemUIService, backboardd) is about 410 MB and the app with WebKit's
processes about 215 MB; most of the rest are tvOS services SimSlim does not
manage (screen saver assets, HomePod settings). On the slim simulator the
quick e2e passed (56/56, 59/59), and so did the native player, sign-in,
certificate, TV keyboard, menu focus, start page and tab UI tests (9 of 9,
launch times as usual).

## Pressing the remote's keys in the simulator

`scripts/sim/press.sh` sends remote presses as keyboard keycodes without a
window in front; it needs Xcode only.
The simulator maps keys to the Siri Remote: 40 (Return) is select, 41
(Escape) is Menu, 44 (Space) is Play/Pause, and 79 to 82 are right, left,
down and up. `axe` is no use on an Apple TV simulator: 2.3.0 to 2.4.1
refuse its keys ([bug](bugs/2027-01-01-axe-refuses-tvos-keys.md)). Take the screenshot with
`simctl` and read the screen through agent access
([Reading the screen as text](#reading-the-screen-as-text)).

```bash
scripts/sim/press.sh 41 --udid <sim-udid>       # Menu
scripts/sim/press.sh 40 --udid <sim-udid>       # select
xcrun simctl io <sim-udid> screenshot shot.png  # 3840 × 2160; sips -Z 960 shot.png to read it cheaply
mise run wb -- ui                              # the screen as text, after a launch with agent access
```

Traps found while testing this app:

- Hold Menu and the player's keys for 0.1 s (the default) or more; shorter
  presses are dropped.
- Fast bursts of presses can wedge the simulator's input: the window gets
  the events but nothing responds. Reboot the simulator before calling it an
  app bug.
- On a loaded Mac an arrow can arrive as a hold. The app moves the
  highlight again once an arrow is held 0.45 s, so one Right went past
  YouTube's search box to the microphone (load average 30 to 385,
  [`bugs/2026-12-17-youtube-right-skips-search-box.md`](bugs/2026-12-17-youtube-right-skips-search-box.md)).
  `press.sh 79 --duration 0.7` does the same on purpose. Read where the
  highlight is after each press (`mise run wb -- ui --all`, the
  `browser.linkRing` line) before calling a skip a bug.
- To change the app's settings from outside, edit the plist in the app's
  data container (`xcrun simctl get_app_container <udid> "$(scripts/bundle-id.sh)" data`)
  and restart `cfprefsd` in the simulator. `xcrun simctl spawn … defaults write`
  writes outside the container, so the app never sees it.

## The test server

```bash
/usr/bin/python3 scripts/test-server.py
```

See [`test-pages.md`](test-pages.md). Use the system Python: Homebrew's
3.15 did not accept the simulator's connections once, for reasons not
found. `/login?user=<name>` signs in with one request, so a scripted check
needs no typing.

Stop the server you started by its own process id (`kill $!` after starting
it in the background, or the id it printed), never with a name match such as
`pkill -f test-server.py`: the merge gate's e2e runs, `ui:only` and other
agents start their own copies, and on 2026-12-05 one agent's cleanup killed
every one of them while a gate was running.

### The GitHub mock

Until the repository is public, GitHub answers 404 for its releases, so
the update check ([`engine.md`](engine.md#updates)) asks a mock of
`GET /repos/{owner}/{repo}/releases/latest` on the test server. Any owner
and repository answer. Never point a test at `api.github.com`: its 60
requests an hour are shared by everything on the Mac's IP address, the
Apple TV included.

The answer has the fields and types of a real one (a release object with
`tag_name`, `html_url`, `published_at`, `draft`, `prerelease`, the
`author` and `assets`, read from GitHub's REST docs and a public answer on
2026-11-15) and GitHub's headers: a weak `ETag` over the body, so a
matching `If-None-Match` gets 304, `Cache-Control: public, max-age=60`,
`X-GitHub-Api-Version-Selected`, and the core rate limit
(`x-ratelimit-limit`, `-remaining`, `-used`, `-reset`, `-resource`). An
`X-GitHub-Api-Version` other than `2026-03-10` or `2022-11-28` gets 400,
as GitHub answers. By default it names the version in
`Config/Version.xcconfig`, so a Debug build sees no notice.

| Address | What it does |
| --- | --- |
| `/repos/<owner>/<repo>/releases/latest` | the release, 304, or what `/github/release` set |
| `/github/release?tag=v0.3.0` | the tag it names from now on (the ETag changes with it) |
| `/github/release?status=404` | the repository before it is public |
| `/github/release?status=403&wait=1800` | the primary limit: `x-ratelimit-remaining: 0`, `x-ratelimit-reset` that many seconds ahead (3600 unless given), GitHub's message |
| `/github/release?status=429&retry=90` | a secondary limit with `retry-after` (60 unless given) |
| `/github/release?status=200` | answers normally again |
| `/github/release?reset=1` | back to the default: the own version, 200 |
| `/github/state` | what it was asked, oldest first: each request's `If-None-Match`, `Accept`, `X-GitHub-Api-Version` and `User-Agent`; `?clear=1` empties the list |

Both control addresses answer the mock's state as JSON. Debug builds ask
`http://127.0.0.1:8000/repos/example/web-browser/releases/latest`
(`UPDATE_FEED_URL[config=Debug]` in `Config/App.xcconfig`), the server's
default port, so `mise run test-server` and a simulator are enough to see
the notice:

```bash
mise run test-server &
curl -s 'http://127.0.0.1:8000/github/release?tag=v0.3.0'
xcrun simctl launch <sim-udid> "$(scripts/bundle-id.sh)" -WBTestFreshUpdates YES
```

The UI tests (`UpdateCheckTests`) pass their own server with
`-WBUpdateFeedURL`, and `-WBTestFreshUpdates YES` so each test starts
from nothing. A Release build cannot ask the mock: it asks only an https
feed, and the mock is plain http (the server's https port has a
self-signed certificate no device trusts). Try the notice in a simulator,
and on the Apple TV once the real feed is set.
The mock answers GitHub's page addresses for the owner and repository in
its path, which is what the check requires of `html_url`.

### Userscripts and extensions

The server serves a sample userscript (`/userscripts/sample.user.js`, its
`@require` and its `@updateURL`; `/userscripts/bump` publishes a new
version), a `@grant none` one (`/userscripts/page.user.js`), one that grants
`unsafeWindow` with `GM_xmlhttpRequest` (`/userscripts/unsafe.user.js`, for
`/userscripts/unsafe`) and a sample
extension (`/extension/sample.crx`, the same files as `/extension/sample.zip`),
each built so that what it can and cannot reach shows up in the server log
as `/beacon?us=…` and `/beacon?ext=…` lines ([`test-pages.md`](test-pages.md),
rows 20 to 24). Opening an address deep-links straight to the install sheet:

```bash
xcrun simctl openurl <sim-udid> "appletvbrowser://open?url=http%3A%2F%2F127.0.0.1%3A8400%2Fextension%2Fsample.crx"
scripts/sim/press.sh 82 --udid <sim-udid>    # Cancel has focus; Up moves to Install
scripts/sim/press.sh 40 --udid <sim-udid>    # Select
```

For Dark Reader, download its release zip once (outside the repository),
check it against `docs/SOURCES.md`, and start the server with
`WB_DARKREADER_ZIP=<path> /usr/bin/python3 scripts/test-server.py`; it then
serves the zip, unchanged, behind an empty CRX3 header at
`/extension/darkreader.crx`. Typing an address into a Settings field through
`axe type` came out garbled (it sends shifted keys the tvOS keyboard reads as
symbols), so install from a deep link instead.

Userscript and extension errors go to the diagnostics log
(`Userscript <name> stopped with an error`, `Extension <name>: …`; not those
of a script with `@grant none`, which has no way to the app), and
every install, background start and stop is logged, with the first call of
each API an extension lacks (`Extension <name> called <api>, …`).

A store extension installs the same way from its download address: the
Web Store's `https://clients2.google.com/service/update2/crx?response=redirect&prodversion=131.0&acceptformat=crx2,crx3&x=id%3D<id>%26uc`
or AMO's `https://addons.mozilla.org/firefox/downloads/latest/<slug>/latest.xpi`.
When the app is not in front, the simulator first asks "Open in “Web
Browser”?"; Select answers it, and a second Select presses Install. The
extension compatibility round ([`extension-compat.md`](extension-compat.md))
ran this way, one profile (`-WBProfile <id>`) per batch of nine, since the
add-ons' share holds about that many.

## The Apple TV

Pair it once in Xcode (Window > Devices and Simulators; on the TV, Settings >
Remotes and Devices > Remote App and Devices). Then, with its UDID from
`xcrun devicectl list devices`, put a build on it with one script:

```bash
WB_ATV_UDID=<udid> scripts/device/install.sh
```

It prints the app's crash reports from the TV since the previous install
(see [After every device run: crashes](#after-every-device-run-crashes)), then
builds Release from the checkout it sits in, stamps the build with its
commit (`-dirty` when the checkout has uncommitted changes, new files
included), branch and UTC time, stops every running copy, installs,
launches and fails unless exactly one copy runs. Settings shows the stamp
next to the version, and so does the `launch` line in the diagnostics log:
read it there before comparing runs, because a branch name says nothing
once the branch has moved. `--no-build` installs the last build again;
`WB_DERIVED_DATA` moves the build folder. Xcode's script sandbox cannot
read a worktree's git folder, so a build from Xcode itself in a worktree
says `unknown`; the script reads git outside the sandbox and passes the
commit in.

The Apple TV is the owner's own: their tabs, history, favorites and
Continue Watching live on it. Test there in a Private tab unless the check
needs a normal one (cookies that must survive, Continue Watching, the
session); then close the tabs you opened and remove what the test left on
the start page (Play/Pause on a Continue Watching card). Never close or
change the owner's tabs or settings, and put back any setting a test
changed. Hold the `appletv` lock for every TV step, through
`scripts/lock.sh run appletv "<reason>" <ttl> -- <command>`: with devlock it
waits while someone else holds the TV and runs nothing until it is free. A bare `devlock acquire` whose
exit status is not checked once let an agent install its build and a test
script while the owner was testing (2026-11-07). The owner may be
watching. A branch build stays on the TV only while you test it: before
you release the lock, install main again (a checkout of origin/main,
`scripts/device/install.sh`), so the owner never ends up on an agent's
branch. `install.sh` refuses a checkout that lacks a commit of origin/main.
One exception: if the build on the TV when you took the lock was left for
the owner to try (a fix build the coordinator installed, not main), put
that build back instead of main, or ask the coordinator to merge it first.
"Install main" once replaced such a build minutes before the owner tested
it (2026-11-07). The last line of
`~/Library/Caches/appletv-browser/crashes/builds.txt` (written by every
`install.sh`) names the installed commit; so does Settings > About on the TV.

The steps it runs, and the other device commands:

```bash
# install the Release build
xcrun devicectl device install app --device <udid> <path/to/Browser.app>

# launch, or kill and relaunch, with a page
xcrun devicectl device process launch --device <udid> --terminate-existing \
  --payload-url "appletvbrowser://open?url=http%3A%2F%2F<mac-lan-ip>%3A8000%2Fsignin" \
  "$(scripts/bundle-id.sh)"

# screenshot (on a 3440 x 1440 ultrawide it comes out cropped at the right
# and bottom while the monitor shows everything; XCUIScreen crops the same);
# WB_ATV_UDID=<udid> scripts/device/screenshot.sh tv.png also writes a
# 960-pixel-wide tv-small.png, cheap to read; by hand:
xcrun devicectl device capture screenshot --device <udid> --destination tv.png

# the diagnostics log: scripts/device/log.sh prints it, optionally from a
# local time on and waiting for a line (WB_ATV_UDID=<udid> scripts/device/log.sh
# --since 21:40 --wait 'Player'); by hand:
xcrun devicectl device copy from --device <udid> \
  --domain-type appDataContainer --domain-identifier "$(scripts/bundle-id.sh)" \
  --source Library/Caches/Diagnostics --destination ./wb-diagnostics
```

`scripts/bundle-id.sh` prints the bundle id this checkout builds (your own
from `Config/Local.xcconfig`, else the default; [README](../README.md#names)),
so the commands here work with either. Launch arguments go after the bundle id
and a `--`, for example
`... "$(scripts/bundle-id.sh)" -- -WBScriptMediaPause YES` (the media pause's
script fallback) or `-- -WBBlocklistExpiry 1`.

`-WBPageProbe '<expression>'` evaluates a JavaScript expression in the page
world of every page a normal tab finishes loading and writes its value to
the diagnostics log (`Probe on <host>: …`). It reads the process arguments
itself: passed through UserDefaults, a value starting with `(` is parsed as
a property list and lost. To see whether YouTube's player response kept its
ads:

```bash
... "$(scripts/bundle-id.sh)" -- -WBPageProbe '(function(){var r=window.ytInitialPlayerResponse;return JSON.stringify({adPlacements:r?typeof r.adPlacements:"n/a",playerAds:r?typeof r.playerAds:"n/a"})})()'
```

`-WBPageProbeDelay <seconds>` waits that long after the load before it
evaluates the probe, for what a page or a userscript adds later (YouTube's
player, a script at `document-idle` that waits for an element).
A UI test's probe takes no single quotes: on the way from
`XCUIApplication.launchArguments` to the app they are dropped (seen in the
running app's arguments on 2026-12-18), so `querySelector('.a')` arrives as
`querySelector(.a)`, a syntax error the log shows as `no value`. Write
strings with double quotes (`TextViewerTests`).

`-WBTestPrivate YES` is for checks on the owner's TV that must leave nothing
behind: every `appletvbrowser://open` page opens in a new private tab,
userscripts run in private tabs whatever their In Private Tabs switch says,
and `-WBPageProbe` reads private tabs too (it logs the host and the value,
nothing else). A relaunch with `--terminate-existing` drops those tabs. The
userscript corpus ([`userscript-compat.md`](userscript-compat.md)) is run
this way.

`--terminate-existing` kills the app the way the app switcher does, which
is what the cookie and session checks need.

Installing over a running app can leave the old process alive. On
2026-11-07 the TV then ran two Browser processes from different bundle
folders, and the stale one sat in front and ignored every press. Before
installing, stop the running one; after installing, check there is exactly
one:

```bash
xcrun devicectl device info processes --device <udid> | grep Browser.app/Browser
xcrun devicectl device process terminate --device <udid> --pid <pid>
```

Deep links, the server log and
the diagnostics log cover every check that needs no remote press. The rest
need the Siri Remote; [`device-checklist.md`](device-checklist.md) marks
which.

### The memory of a page on the TV

WebKit's own account is empty there, so the memory comes from `xctrace record
--template 'Activity Monitor' --all-processes` (`footprints.py` in
[`research/2027-01-02-open-bugs-on-the-tv/`](research/2027-01-02-open-bugs-on-the-tv/))
or from tvOS's `JetsamEvent` reports. **A recording can leave its service,
`DTServiceHub`, running on the TV with up to 2 GB**, and it stays after the Mac
is done (2027-01-02: 1.9 GB since the day before). That is most of the TV's
memory, taken from the owner's other apps too, so a result taken with it does not
count (one page's process ended at 844 MB with it and at 850 MB without, so there
it made no difference). Read the service's column in `footprints.py`, and end the
service before and after measuring, while nobody else records:

```bash
xcrun devicectl device info processes --device <udid> | grep DTServiceHub   # its pid
xcrun devicectl device process terminate --device <udid> --pid <pid> --kill  # it ignores it without --kill
```

## Sharing the TV with the owner

When the owner says they are using the TV, the coordinator runs
`mise run owner-hold -- start` (with `WB_ATV_IP` and `WB_ATV_CREDS` set, as
for `atv.py`). It takes the `appletv` lock with the token `owner-hold` and
the reason "owner is using the TV", and starts a background watcher that
renews it (ttl 600 s, every 60 s) and records the TV's state every 10 s in
`~/Library/Caches/appletv-browser/owner-hold.json` (log: `owner-hold.log`
next to it). `mise run owner-hold -- stop` stops the watcher and releases
the lock. When the owner holds nothing, nothing watches the TV and agents
take the lock as before. If an agent holds the TV when the owner asks,
`start` waits for that agent to release it (owner, 2026-11-08: "I'll wait
for the agent"), so keep a TV run short. Music playing under the screen
saver counts as away (owner, same day).

An agent that wants the TV while the owner holds it asks:

```bash
DEVLOCK_TOKEN=<your-token> mise run owner-hold -- claim "<who>: <what>" 1800
```

If the owner has done nothing for 3 minutes, it stops the watcher, releases
the owner's lock, takes the lock under your token and exits 0. Run your TV
steps directly then (`devlock run appletv` would wait for your own slot)
and `devlock release appletv` when done. Otherwise it exits 1 with
`owner active N s ago`. It also refuses while the watcher has had no
reading for over 60 s. Without an owner hold, `claim` is a plain
`devlock acquire`. There is no queue: ask again later.

The rule (`scripts/device/owner_rule.py`, tested by `mise run test:scripts`):

- **Awake** means the owner may be there, whatever is on screen.
- **The screen saver** starting means no input for at least 2 minutes (the
  shortest Start After setting tvOS offers), so a claim succeeds once it has
  run for 1 more minute.
- **A paused video** left on screen counts as away (the owner's decision,
  2026-11-08): tvOS starts the screen saver over it as over any still
  screen. A playing video keeps the TV awake, so it stays the owner's.
- **Asleep** straight from awake counts as activity at that moment; asleep
  after the screen saver keeps the screen saver's time.

What the signals did on the owner's TV (tvOS 27.2, 2026-11-08):

- The attention state (Companion's `FetchAttentionState`, through pyatv) is
  `Screensaver` while the aerial runs and `Awake` otherwise; tvOS also
  pushes each change (`TVSystemStatus` 2 and 3). Connecting and asking did
  not wake the TV from the screen saver, and a connection asking every 15 s
  did not hold it off: launching the app woke the TV at 14:50:53 and the
  screen saver started at 14:52:58. Whether a new connection restarts the
  TV's inactivity timer was not settled: the one run that suggested it (3.5
  minutes from a press to the screen saver) may have been the owner, who
  was using the TV at times that afternoon.
- With a video playing, the watcher read `Awake` for the whole 3.5-minute
  check and `claim` answered `owner active 0 s ago`.
- The TV keeps one Companion connection per pairing: a second one from this
  Mac (an `atv.py` run) closed the first. The watcher runs only during an
  owner hold, when no agent uses `atv.py`.
- pyatv's playing state, front app and title need the MRP-over-AirPlay
  pairing, which this setup does not have: with only Companion paired,
  `metadata.app` is not supported and `playing()` says `Idle` with no title.
- `devicectl device capture screenshot` works during the screen saver (it
  captures the aerial) and takes about 1 s. Screenshots of a page with no
  press between them still differed, and the aerial changes between any
  two, so comparing screenshots was dropped. A screenshot also shows
  whatever the owner is watching; the watcher takes none.
- The diagnostics log's `input` category records only unusual input (a lost
  arrow release, focus handed back), not ordinary presses, so it cannot
  tell when the owner last pressed a button.
- Installing a build wakes the TV from the screen saver (the launch does).

## The Apple TV check

`mise run tv-check` checks the browser on a real Apple TV by itself and
prints PASS, FAIL or SKIP per check. Nobody looks at pictures, so it costs
no agent's time. A run takes about seven minutes. It tests the build that is
on the TV and installs nothing.

```bash
export WB_ATV_UDID=<udid> WB_ATV_IP=<tv-ip>   # and WB_ATV_CREDS, as for atv.py
mise run tv-check
mise run tv-check -- --only passkey           # the checks whose name has this text
mise run tv-check -- --sim <sim-udid>         # the same checks in a simulator, no TV needed
```

The exit status is 0 when every check passed, 1 when one failed or the TV
was not put back, 2 when nothing ran, and 3 when none failed but one was
skipped.

With `--only`, the check's first press can be the first one since the TV woke,
and the TV loses such a press now and then: the full-screen check, run alone,
failed 2 of 10 times with pyatv's press and 2 of 10 with ours (2027-01-02).
The app's log then has no press at all. Run it again before you look for a
fault in the app; in a whole run other checks press first.

**When it runs.** Only on a TV nobody uses. It takes the `appletv` lock
without waiting and stops when somebody has it, the owner's hold included.
It also stops unless the TV says it sleeps or shows its screen saver, since it
cannot tell an awake TV from somebody watching: leave the TV until its screen
saver starts, or put it to sleep.

It stops as well while private tabs are open in the browser on the TV: they
are in memory only, and the first launch would end them. The app says so in
its log (`Private tabs: open`), without the page. A build from before
2027-01-02 says nothing, so there the check ends them.

**What it leaves.** Each launch is silent (`-WBMuteMedia YES`) and opens a
profile of the check's own, `Test 7ec4ec00`. At the end, after a failure and
after Ctrl-C too, it deletes that profile for good, opens the one that was in
use, ends the app and puts a TV that slept back to sleep. Then it reads the
app's own file to see that the profiles are as they were. The app is ended
because a launch's flags last as long as its process: a later use would be
muted, and a profile with a PIN would stay open. A run that was killed is
cleaned up by the next one. Opening the owner's profile loads the page of its
current tab, as opening the app does.

It does not start when the TV has five profiles, or when its own would push
one of the owner's out of Recently Deleted for good.

**How it looks.** In this order: the app's state and its screen as text
([Reading the screen as text](#reading-the-screen-as-text)), the diagnostics
log, then a picture read with Vision, on the TV for a page (`wb vision`) and
on the Mac for the app's own screens (`scripts/device/read-text.swift`). The
presses that a check is about go through pyatv, so the focus moves as it does
for a person. The pages come from `scripts/test-server.py`; the passkey check
opens webauthn.io, chooses Authenticate and never Register, and is skipped
when the site does not open. On a 3440 x 1440 TV a picture lacks the bottom
and the right, so the lowest of the five Turkish names is judged by its label
there; the check says so.

The test pages say what reached them: in their title, which the app's state
carries, or to the test server, which the script asks (`/popup-window/state`,
`/profile-data/last`, `/find-watch/state`). The sign-in check types a made-up
name into the test server's own form. The tracker check asks Google Analytics
for its script once with blocking off, since a network that refuses the
address would look like blocking; it is skipped when the script does not load
then either.

**Several checks in a row fail at "the page's title is"** when the Mac is
too busy to serve the pages. On 2027-01-02 another build took its load to 40,
macOS's firewall needed seconds for each connection, and for 85 seconds no
request of the TV reached the test server; three checks failed and the next
passed. The message names the load. Run it again on a quiet Mac.

**What a failed check leaves.** The screen's text and the log since the last
launch, in `~/Library/Caches/appletv-browser/tv-check-failures/`; the failure
names the file. Each launch logs its presses (`-WBLogPresses YES`), so the
file tells a press that never arrived from one that the browser ignored.
"Command _hidC failed" is the connection to the TV breaking during a press.

**A new check** is one more entry in `checks` in
`scripts/device/tv-check.mts`. Write it against a simulator first: claim one,
`mise run build:sim -- <sim-udid>`, install the app with `xcrun simctl
install`, then run `--sim <sim-udid> --only <name>`. `tv-sim.mts` stands in
for the TV there: simctl for launches and files, `scripts/sim/press.sh` for
the remote's buttons. The check that compares the build fails in a simulator
when the build holds changes that are not committed. A pass there says
nothing about the TV. A check of a fixed bug must fail on a build without the
fix: the first version of the fixed bar's passed there, because its page was a
button and the bug needs a click in text (2027-01-02).

**The popular userscripts** are an opt-in run of their own, for a new tvOS
or a change to userscripts: `mise run tv-check -- --userscripts` (also with
`--only` and `--sim`; `scripts/device/tv-userscripts.mts`). It installs each of
the 30 scripts of [`userscript-compat.md`](userscript-compat.md) from Greasy
Fork, opens the script's page once, reads what the script left there
(`-WBPageProbe`) and in the log, and deletes it. Up and Select go through
pyatv, because only the remote answers the install sheet. It takes about 15
minutes and fails where a script does less than the table says for the
simulator. It loads other people's sites, so don't run it in a loop.

A script's error is in the log only when the script has a way to the app. One
with `@grant none` has none, so for those the run reads a mark in the page
instead; "no error" says nothing about them.

**What it leaves out**, and why:

- A link from X through `t.co`: the browser lets only the real `t.co` send
  the tab on, and the check opens no account or post there. Unit tests hold it
  (`AutomaticRedirectsTests`).
- Anything judged by eye or ear: sizes from the couch, glass, sound, Now
  Playing, Siri, AutoFill, VoiceOver, touch on the clickpad.
- Anything that changes the TV: its language, Match Content, a purge, the
  Wi-Fi going away.
- Sites the owner uses, and a sign-in with a real account.

**Compared with ready-made tools.** Appium drives a real Apple TV through
XCUITest, which turns Automation Mode on and the physical remote off.
pyatv alone presses and types but cannot read the app's screen. Agent access
reads it without either problem, for this app only.

**What XCUITest would add**, from one short trial on the TV (2027-01-01,
tvOS 27.3.1; the owner allowed the remote to stop meanwhile):

- Its tree has a web page's content: headings, links, fields and buttons with
  their frames. Agent access has the page's title and address only.
- It reads other apps. The top level of the TV's Settings came with every row
  and the focus, which Down and Up moved.
- Its picture is no larger: `XCUIScreen.main.screenshot()` is the same crop as
  devicectl's.

Only the passkey check would be simpler. Each run needs a test runner built
by Xcode and installed on the TV, and takes the remote away, so tv-check stays
without it. It is worth it for a check that leaves the app, such as the Top
Shelf's tiles or another app's answer to a link; those were not tried.

Such a run must not install its own build over the one on the TV. In a copy of
the `.xctestrun` that `build-for-testing` wrote, take `Browser.app` and
`TopShelf.appex` out of `DependentProductPaths`, remove `UITargetAppPath` and
set `UseUITargetAppProvidedByTests` to true; then `xcodebuild
test-without-building -xctestrun <file>` installs the runner alone. Never run
the other test classes there: some reset the app. Afterwards look for a
leftover runner ([Remote presses](#remote-presses-on-the-apple-tv)). After the
trial none was left, but three of Apple's processes were (`testmanagerd`,
`automationmode-writer`, `AutomationModeUI`); whether the physical remote
worked with them there was not checked.

## Silent by default

The TV stands in someone's home, so every check on it launches with
`-WBMuteMedia YES` (owner, 2026-12-22, after a test tone played there). Read
playback from the position, the log and screenshots. Before the first video,
read the log: a `Mute flag: this WebKit has no page mute` line, or no `Mute
flag: muted` line at all, means the launch is not silent, so stop there.
`wb launch` passes flags after `--`:

```bash
mise run wb -- launch --device <udid> --host <tv-ip> -- -WBTestPrivate YES -WBMuteMedia YES
```

In a simulator, WebKit's own log shows the mute reach its player before it
plays (`setMuted(…) true`, `updateIsAudible(…) false`, then `play`; seen on
2026-12-22, tvOS 27.2). `_isPlayingAudio` stays true on a muted page, so it
is no check:

```bash
xcrun simctl spawn <sim-udid> log show --last 5m --info --style compact --predicate \
  'subsystem == "com.apple.WebKit" AND category == "Media" AND eventMessage CONTAINS "uted"'
```

The flag covers this app only. The Home Screen's navigation clicks and other
apps (YouTube, Infuse) keep their sound. The TV's volume keys are no way
round it: they change the owner's volume.

**The TV's volume is no guard.** On 2027-01-02 a script asked for it over
Companion, got 0, left the mute out and played a tone that the owner heard.
An app's audio session there names an AirPlay output, so that 0 was probably not
the speaker's. So no run may be audible at any volume, and no script asks for the volume or
changes it.

Where muting changes what a check measures (Now Playing, Control Center, the
audio session: a muted page may not count as playing to tvOS), play a track that
is real and not muted but too quiet to hear, a tone at about -80 dB, and
measure it before it goes to the TV:

```bash
ffmpeg -f lavfi -i "sine=frequency=440:duration=120" -af volume=-62dB -sample_fmt s32p -c:a alac quiet.m4a
ffmpeg -hide_banner -i quiet.m4a -af volumedetect -vn -f null - 2>&1 | grep max_volume   # -78.3 dB
```

Anything judged by ear is the owner's.

## After every device run: crashes

Read the TV's crash reports of the app after every run on it, under the
same lock:

```bash
scripts/lock.sh run appletv "<who>: crash reports" 300 -- env WB_ATV_UDID=<udid> scripts/device/crashes.sh
```

It copies the TV's crash log folder (about 30 s), keeps the app's
`Browser-*.ips` in `~/Library/Caches/appletv-browser/crashes` (shared by
every checkout; `WB_CRASH_DIR` moves it) and prints the ones it has not
printed before: when, the build, the exception and termination, and the
crashing thread's frames with image and symbol. `--all` prints every report
the TV still has, `--since-install` those since the last `install.sh`, and
`crashes.sh <file.ips>` reads files you already have. It prints nothing
when there is nothing new. Example, one of the Now Playing crashes:

```text
Browser-2026-11-07-214411.ips  2026-11-07 21:44:11.00 +0300  Apple TVOS 27.2 (24K122)
  build unknown (no install record or DerivedData build with this UUID); app 1.0.0 (1), binary 3d75d749-fba1-34fc-be42-70315320fe3b, Foreground
  EXC_BREAKPOINT (SIGTRAP) 0x0000000000000001, 0x00000002498b1510
  terminated: Trace/BPT trap: 5 by exc handler
  crashed thread 8 (*/accessQueue):
     0 libdispatch.dylib            _dispatch_assert_queue_fail + 120
     ...
     5 Browser                      closure #1 in static PageMediaCenter.artwork(_:) + 72
     7 MediaPlayer                  -[MPMediaItemArtwork jpegDataWithSize:] + 20
```

Release builds keep their symbols in the report. A frame of the app without
one is symbolicated with `atos` against the dSYM in DerivedData whose UUID
matches the crashed binary. The build line comes from the record
`install.sh` now keeps of every build it installs (binary UUID and
`build-info.json`), else from a build in DerivedData with that UUID; the
2026-11-07 crashes predate the record, so they say `unknown`. For an unknown
build the next line names the newest commit on main before the crash
(`main before the crash: <hash> <date> <subject>`): the build holds that
commit or older ones, unless it came from a branch. A crash with a
`WebThread` among its threads adds `engine: WebKitLegacy, …`: its pages ran
in the app process, so it came from the UIWebView engine, removed in
`f575647`, not from WKWebView
([`bugs/2026-11-06-now-playing-webkit-crash.md`](bugs/2026-11-06-now-playing-webkit-crash.md)).

`install.sh` runs `crashes.sh --since-install` before it installs and prints
any crash since the previous install as a warning, so whoever installs next
sees it even if the last tester did not look. A crash found this way gets
a file in `docs/bugs/` ([`BUGS.md`](BUGS.md)), and becomes a test before
its fix.

## Test launches turn suggestions off

Search suggestions are on by default (2026-12-05) and send what is typed
to the chosen engine, Google unless a test changes it. Every test launch
starts with `-settings.searchSuggestions NO`, so no run depends on the
network or on Google's rate limits, and the app's back-off
(`SuggestionThrottle`) never starts partway through one. UI tests write
`app.launchArguments = TestLaunch.arguments + …`
(`BrowserUITests/TestLaunch.swift`); the scripts take `testLaunchArgs`
from `scripts/test-launch.mts`, and `scripts/sim/relaunch.mts` adds it to
every simulator relaunch (e2e, e2e-secure, wb). `mise run
lint:test-launches` fails on a UI test or script launch without it. They
also turn Sync with iCloud off for the launch (`-icloud.sync NO`, which the
app reads and never writes), so a test's settings and profiles stay on that
device ([bug](bugs/2027-01-02-tv-check-syncs-its-profile.md)). No
test is about suggestions; one that is turns them on itself and says it
reaches the engine, since only the built-in engines have a suggestion
endpoint and the test server cannot stand in for one.

## Launch flags in Release builds

These testing flags are compiled into every build, Release included, so
the owner's TV (which runs Release builds) can be tested with agent access:

| Flag | What it does |
| --- | --- |
| `-WBPhoneRemoteSecret <secret>` | turns the remote on for this launch with a test phone whose credential is that secret; the launch reads and writes no stored pairing |
| `-WBPhoneRemoteTransferSeconds <n>` | with that secret: how long a transfer secret for Add to Home Screen lasts (ten minutes otherwise) |
| `-WBPhoneRemoteAutoApprove allow,deny,…` | with that secret: answers each "Allow a new phone?" five seconds after it opens, in order (the checks have no Siri Remote) |
| `-WBPhoneRemoteAutoShare once,day,reject,remove` | with that secret: answers each "Open a link from…?" five seconds after it opens, in order |
| `-WBUpdateFeedURL <address>` | replaces the build's update feed (`UPDATE_FEED_URL`) for that launch; an empty one turns the check off ([The GitHub mock](#the-github-mock)) |
| `-WBTestFreshUpdates YES` | the update check starts the launch from an empty state: nothing asked, shown or skipped (`UpdateCheckTests`) |
| `-WBTestNoRemoteGuide YES` | the first launch's guide to the remote does not show and is not marked shown; part of every test launch's arguments (`TestLaunch.arguments`, `testLaunchArgs`), so no suite meets it. `NO` after them shows it on a fresh install (`FirstLaunchGuideUITests`) |
| `-WBOpenOnTVShortcutURL <https address>` | replaces the build's Open on TV Shortcut link (`OPEN_ON_TV_SHORTCUT_URL`) for that launch |
| `-WBTestTimeScale <factor>` | with that secret, a factor in (0, 1]: the remote's and the profiles' waits at that fraction of their length (the code's rotation and graces, a shared link's question and queue, the typed code's approval, the PIN pad's waits, Lock After, the auto-answers; `TestTimeScale` in BrowserCore) |
| `-WBPhoneRemoteCode <secret>` | with that secret: the first code's secret for this launch (random otherwise); it enrols one phone, listed until the launch ends, and is then replaced like any code |
| `-WBAgentAccess YES` | with that secret: agent access (`ui`, `press`, `key`) for the test phone, which reads every label on screen, private tabs included ([`remote.md`](remote.md#threat-model)) |
| `-WBRemotePortBase <n>` | the phone remote listens on n to n + 2 (TCP and UDP) instead of the TV's own port, or 47801 to 47803 with the test secret; it reads, stores and forgets no base; the pool's simulators get it from their global defaults ([The simulator pool](#the-simulator-pool)) |
| `-WBRemoteLoaderURL <address>` | the phone remote's public loader for this launch, in place of the build's: the Shared choice's code opens it, and the secure transport accepts sessions only from its origin |
| `-WBTestPrivate YES` | outside pages open in private tabs; userscripts and `-WBPageProbe` run in private tabs |
| `-WBTestTabs <n>` | at launch, new tabs (start pages) until the side the launch opened on has n, the last one current; private ones with `-WBTestPrivate` (`AllTabsTests`) |
| `-WBTestTabPages icons`, `pictures` | with `-WBTestTabs`: the added tabs hold a page each (`site<n>.example`, not loaded until chosen), as restored tabs do, the current one still the start page; `icons` shows the site's colour and icon on their cards, `pictures` gives each a 640 × 360 page picture, as a tab shown since launch has (measuring All Tabs, [`engine.md`](engine.md#all-tabs)) |
| `-WBThirdPartyProbe YES` | at the first web view, compiles Third-Party Requests' list both ways (one small list per choice; one list for every site with `if-domain`) at a few sizes, logs each compile time and deletes the probe's store (C26, [`engine.md`](engine.md#third-party-requests)) |
| `-WBTestSlowSwitch <seconds>` | a profile switch waits that long before it saves the old profile's tabs (below 3, that step's limit), so a UI test can send a command or a link while a profile is left (`SwitchCommandTests`, `ProfileCoverTests.swift`) |
| `-WBTestSwitchLink <address>` | with `-WBTestSlowSwitch`: opens the address during that wait, as a Top Shelf tile does. Without it: opens the address each time the app returns to the front |
| `-WBTestDeleteLink <address>` | when a profile's deletion is asked for, opens the address one turn of the main queue later, as a Top Shelf tile does: where what a phone sent right behind its Delete runs too (`SwitchCommandTests`) |
| `-WBTestICloudDelete YES`, `<profile id>` | each return to the front acts as if iCloud said that another Apple TV deleted the open profile, or that one (`SwitchCommandTests`). It deletes that profile for good, so never in a real one |
| `-WBTestSlowDeletion <seconds>` | deleting a profile for good waits that long before WebKit removes its website data, so a UI test can choose the profile meanwhile (`SwitchCommandTests`) |
| `-WBTestEndPage <seconds>` | the process of the launch's first page ends that long after its web view was made, as one that ran out of memory does on the TV; a simulator has no memory limit (`PagePixelsUITests`, [`engine.md`](engine.md#browserwebview)). Simulator only: on an Apple TV the process goes on (tvOS 27.3.1, 2027-01-02), so `tv-check` ends it with `devicectl device process terminate --kill` |
| `-WBTestDownAsSwipe YES` | the Down press over the raised toolbar goes to the focus engine, as a touch-surface swipe down does, so a UI test reaches the strip under the toolbar (`ToolbarDownCatcher`; `testSwipeDownLeavesTheToolbar`) |
| `-WBPageProbe <expression>`, `-WBPageProbeDelay <seconds>` | evaluates the expression in each loaded page and logs the result |
| `-WBLogPresses YES` | logs every remote press the window sees (button, began, ended or cancelled, and how long it was down), the Siri Remote's Play/Pause and Select as GameController reports them, and what the browser did with Play/Pause (tap, hold, menu opened), as `input` lines; buttons and times only ([`bugs/2026-11-08-held-play-pause-missed.md`](bugs/2026-11-08-held-play-pause-missed.md)) |
| `-WBFrameProbe YES` | logs what every frame does with media ([`privacy.md`](privacy.md)) |
| `-WBMuteMedia YES` | a silent launch: WebKit's page mute on every web view before its first load (the page still sees its media unmuted), the native player muted, Read Aloud at volume 0. The `Mute flag:` log lines say what was muted. TV checks pass it by default ([Silent by default](#silent-by-default)) |
| `-WBPlayerPause N` | the native player pauses itself 8 s after its first picture for N seconds, then plays again: the simulator's remote cannot pause a live stream in AVKit's player |
| `-WBMediaAddressLog YES` | the native player's loader (Check Video Streams) logs every address it handles, what the video's own address answered, each playlist's first 600 bytes before and after the rewrite, and every failure, in full: addresses carry the site's tokens, so the log is for the Mac it is copied to |
| `-WBWebKitFullscreen YES` | the probe of WebKit's own video full screen: a video's `webkitEnterFullscreen` goes to WebKit, and the log says what the runtime offers and what WebKit builds ([`2026-12-13-webkit-video-fullscreen.md`](research/2026-12-13-webkit-video-fullscreen.md)) |
| `-WBInspectable YES` | lets Safari's Develop menu inspect the pages (always on in Debug) |
| `-WBLocalOnly YES` | pages and requests reach only loopback hosts (the monkey test) |
| `-WBOpenURL <address>` | opens the address at launch (UI tests) |
| `-WBScriptMediaPause YES` | pauses media with a script instead of WebKit's suspension |
| `-WBScaleZoom YES` | page zoom with CSS `zoom` on the root instead of WebKit's view scale (the fallback; [`engine.md`](engine.md#page-zoom)) |
| `-WBProfile <id>` | opens that profile at launch, without the picker or its PIN; a missing 8-hex-digit id is made as "Test <id>"; `default` and `guest` open those |
| `-WBProfilePIN <4 digits>` | with `-WBProfile <id>` (`default` too): that profile gets this PIN at launch (e2e-secure's per-session lock, and the default profile's PIN for deleting the open profile); 4 to 6 of the letters `U`, `D`, `L` and `R` give it that pattern instead (e2e-secure's pattern lock); `none` removes it (e2e.mts, so an interrupted run starts clean) |
| `-WBPhoneRemoteSessionUnlocked YES` | with `-WBPhoneRemoteSecret`: the test phone's sessions skip the per-session PIN lock ([`remote.md`](remote.md#profiles)); other phones keep it |
| `-WBProfileLockSeconds <n>` | a profile with a PIN locks after the app was away `n` seconds, whatever Lock After says (UI tests) |
| `-WBTestSiriOnReturn start`, `private`, `<address>` | a second after each return to the front, runs that Siri command (Go to Start Page, New Private Tab, Open Website) as an intent does, so a UI test can check that it waits behind the locked picker (`ProfileTests.testSiriWaitsForThePIN`); XCUITest on tvOS cannot speak to Siri. Read from the launch's arguments only |
| `-WBTestSleepSeconds <n>` | every return from the background counts as if the Apple TV slept `n` seconds meanwhile, so a profile with a PIN or pattern locks (`ProfileTests.testReturnAfterASleepAsks`); a simulator never sleeps. It can only lock a profile, never keep one open |
| `-WBStorageProbe YES` | measures UserDefaults and the Keychain for the compact storage: grows two throwaway suites to 400 KB each, then one to 640 KB, and logs where the size warning came; adds Keychain items of 64 KB, 256 KB and 1 MB up to 4 MB each and times them; times a 16 to 400 KB blob's write, read and delete in both stores, 5 runs each; holds off the fallback-tab cut meanwhile, deletes everything it wrote, and logs `storage` lines starting `STORAGE PROBE` ([`storage.md`](storage.md#userdefaults-and-keychain-limits)); it replaced `-WBDefaultsLimitProbe` |
| `-WBStorageKillProbe YES`, `one`, `many` (with `-WBStorageKillProbeSuites <n>`, up to 100) | may end the app: writes two throwaway suites of 600 KB (`one`: one suite of 1.2 MB, the control; `many`: ten suites of 448 KB, 4.5 MB in all, or n of them) and logs a heartbeat with the app's memory footprint every 5 s for 60 s, and when the app leaves the front; every launch first deletes what a killed run left and logs it ([`storage.md`](storage.md#userdefaults-and-keychain-limits)) |
| `-WBStoreBenchmark YES` | 5 s after launch, encodes and decodes history at its cap of 5,000 pages, then writes a realistic and a heavy made-up profile into throwaway suites and logs each suite's size and the load times, and deletes them; the screen does not answer while it runs (a few seconds; [`storage.md`](storage.md#measured)) |
| `-WBHistoryMergeAt <n>` | history merges hot into cold when hot holds n pages instead of 250, and keeps a fifth of n as copies (50 of 250), for that launch; logs `Store: history merged` with the times ([`storage.md`](storage.md#history-hot-and-cold)) |
| `-WBTestPurgeCaches YES` | empties `Library/Caches` and `tmp` at launch, before anything opens a file there, as tvOS may while the app is not running; logs `Test purge: removed <n> items` (`StorageSurvivalTests`). On the TV it also takes the owner's site storage, compiled block lists and any add-on marked Only in Cache |
| `-WBBlocklistExpiry <seconds>` | overrides how old block lists may get before a refresh |
| `-WBAppearance light`, `dark`, `system` | the windows draw Light or Dark for this launch, whatever the system's appearance, which the app follows otherwise (design stage 7 part B), so tests and design checks see one appearance (`system`: the system's, read at launch); the accessibility settings to try with it: [the stage 7 audit](audits/2026-11-14-stage7-light-accessibility.md#how-to-set-these-in-the-tvos-simulator-simctl-ui-is-unsupported-on-tvos) |
| `-WBScrollEdgeEffect YES` | the scroll edge effect under the toolbar and the reading pill, a probe left off by default ([`engine.md`](engine.md#the-scroll-edge-effect-under-the-toolbar)) |
| `-WBPointerIdleSeconds <n>` | Hide Pointer When Idle fades the pointer after `n` seconds, instead of five (`PointerIdle`, `PointerFadeTests`) |
| `-WBTestGamepad <script>` | A made-up game controller stands in for a real one, from the first page load on: the simulator passes none on. The script is steps `<seconds> <input>=<value> …` separated by `;`, each held from its time on (`lx`, `ly`, `rx`, `ry` for the sticks, GameController's up positive; `a`, `b`, `x`, `y`, `lb`, `rb`, `lt`, `rt`, `up`, `down`, `left`, `right` and the rest for buttons; `GamepadScript`). The pad's buttons make no remote presses, as a real pad's do on a TV, so a test presses Select itself (`GameControllerTests`) |
| `-WBIdleTabSeconds <n>` | a tab unseen `n` seconds gives up its web view, instead of five minutes; the check runs every quarter of `n` (at least every second, at most every 30 s) ([`engine.md`](engine.md#idle-tabs), `IdleTabsTests`) |
| `-WBWebGPU YES` | WebKit's WebGPU feature on in every web view of the launch, a probe left off by default; logs `WebGPU probe: …` once ([`engine.md`](engine.md#webgpu-a-probe), test page 45) |
| `-WBTestNoColorFilter YES` | Dark Pages acts as on a WebKit without the colour filter and inverts pages instead, so the fallback can be tested where the filter is (`DarkPagesTests`; [`engine.md`](engine.md#dark-pages)) |
| `-WBTestNoUserStyleSheets YES` | The app acts as on a WebKit without `_WKUserStyleSheet`: no site rules and no block-list CSS rules (nothing of them goes into the page instead), and Dark Pages inverts (`PageIsolationTests`; [`engine.md`](engine.md#checking-the-bridge)) |
| `-WBReducedResourceUsage YES` | the app behaves as while tvOS 27 prefers reduced resource usage: no tab snapshots, idle extension pages stop sooner, a slower Let Clicks Through sweep, block-list conversions held ([`engine.md`](engine.md#doing-less-when-the-system-asks)) |
| `-WBTestAdvancedRules <rule>` | adds a filter rule (uBO or AdGuard syntax, once per rule) to the advanced rules for this launch ([`engine.md`](engine.md#advanced-rules)) |
| `-WBTestAppOpener YES` | a fake stands in for opening another app (Infuse, YouTube): every app counts as installed, nothing opens, and the address goes to a toast and the diagnostics log, scheme only (`AppOpener`; `PlaybackHardening`) |
| `-WBTestSponsorBlock <address>` | Skip Sponsored Segments asks this server's stub API (the test server's `/api/skipSegments/<prefix>`) instead of `sponsor.ajay.app`, and a page on its host and port with `?v=<id>` counts as a YouTube video page, in the main frame or in an embed's frame (`SponsorBlockLookup`; `PlaybackHardening`, test pages 57 and 59) |
| `-WBTestSidebar narrow`, `wide` | the sidebar opens at that width (`wide` is the default), to compare the two on the TV ([`engine.md`](engine.md#the-sidebar)) |
| `-WBTestMove favorites`, `bookmarks`, `sidebar` | Move starts on the start page's first favourite, on the first tile of Bookmarks' own section, or on the current tab's row in the sidebar, as its held menu would: XCUIRemote cannot open a held menu (`RearrangeTests`) |
| `-WBTestHistory YES` | at launch, a visit to `https://visit<i>.example/` now and 1, 3, 6, 30 and 200 days ago, so History has a row in each group (`FocusTransitions.testHistoryRowsSayTheDay`) |
| `-WBTestWebApp <address>`, `-WBTestLaunchWebApp YES` | at launch, a favourite of the address marked Always Open as App, first, where missing (C32); with the second flag On Launch is set to it, so the next launch opens it (`WebAppTests`) |
| `-WBTestBookmarks <n>` | at launch, bookmarks that are not favourites (`https://bookmark<i>.example/`, 1 to n) where missing, so Bookmarks' own section has tiles to move (`RearrangeTests`) |
| `-WBAppNowPlaying YES` | the trial of the app's own Now Playing: while the shown tab, or one playing behind it, has a page element that played sound, the app publishes Now Playing itself (title and site, "Private Tab" only in a private tab) and sends play and pause to the element ([`bugs/2026-11-08-control-center-no-audio.md`](bugs/2026-11-08-control-center-no-audio.md)) |
| `-WBNowPlayingSession YES` | with `-WBAppNowPlaying`: publishes through an `MPNowPlayingSession` around a silent player instead (the same bug's third variant) |
| `-WBExclusiveAudio YES` | the app's audio session for a page's sound without `mixWithOthers`, so other apps' audio stops (the same bug) |
| `-WBNativeSessionActive YES` | the native player activates its non-mixable audio session itself before it starts, instead of leaving it to AVPlayer (the same bug) |

Only a launch argument sets them: the app reads them from its process
arguments (`LaunchArguments` in BrowserCore), never from its defaults, so
a value written into the app's container changes nothing. On a TV a launch
argument comes only from a Mac that can launch the app there: Xcode or
`devicectl` with the TV paired as a device. A normal launch from the Home
screen has none, and the next one ends them. The one exception is
`-WBRemotePortBase`, which the simulator pool also writes into each pool
simulator's global defaults (`RemotePorts.key`); it only moves the phone
remote's ports. Every flag is read in `Browser/App/TestMode.swift` (the
storage probes' in `StorageProbe.swift`), and nowhere else.
`mise run lint:launch-flags` fails on a flag read any other way or in any
other file, and on one missing from this table. It reads `Browser`,
`TopShelf` and every package's `Sources`. The process's environment counts
as launch input too. In a package only `LaunchArguments.swift` may read it,
inside `#if !DISTRIBUTION`.

They stay in the Release build (owner, 2026-11-15): with source distribution
each person builds their own app, and only their own paired Mac can pass a
launch argument. A build handed to anyone else is the distribution build,
which has none of them.

## The distribution build

`mise run build:distribution` (`scripts/distribution/build.sh`) builds
Release for the Apple TV with every testing hook compiled out, for a build
that goes to someone else. It passes `Config/Distribution.xcconfig` to
`xcodebuild` (through `scripts/xcodebuild.sh` with `WB_DISTRIBUTION=YES`),
which reaches the package targets too, and builds into
`$WB_WORK_ROOT/DerivedData/<checkout folder>-distribution`. It signs with
`-allowProvisioningUpdates`, so it needs your team and bundle id in
`Config/Local.xcconfig`; `-- --unsigned` builds without signing (not
installable). `-- --device <udid>` builds for that one paired Apple TV and
adds `-allowProvisioningDeviceRegistration`, so automatic signing registers
the TV with your team. A build for any tvOS device registers no device, and
its profile then lacks a TV the team has never had, such as a new free
account's first one ([`install-with-an-agent.md`](install-with-an-agent.md)).
A build from the Xcode app is never a distribution build.

What the configuration removes:

| What | How |
| --- | --- |
| Every flag in the table above | `TestMode.swift` and `StorageProbe.swift` are left out (`EXCLUDED_SOURCE_FILE_NAMES`) and `TestModeDistribution.swift` stands in: each flag a constant at its normal value, so no launch argument changes anything and the code behind a flag never runs. Every other build leaves the stand-in out (`Config/App.xcconfig`) |
| Reading the launch arguments at all | `LaunchArguments` (BrowserCore) is under `#if !DISTRIBUTION`, so a read added outside `TestMode.swift` stops the build |
| Agent access | `AgentRequest`, `AgentTarget`, `AgentKey`, `RemoteCommand.agent` and `AgentSnapshot.match` (BrowserRemote), `AgentInspector.press` and `key` and `PhoneRemote`'s answers to an agent are under `#if !DISTRIBUTION`: the server reads no agent message, whatever the phone sends |
| The test phone | `-WBPhoneRemoteSecret` and the flags that need it are gone: no unlisted phone, no auto-answers, no time scale |
| `-WBInspectable` | `TestMode.inspectable` is false: Safari's Develop menu cannot inspect the pages |
| The pool simulators' port base | `RemotePorts.key` is gone: the remote always listens on the TV's own port, drawn once and kept in the Keychain |
| The storage probes and the benchmark | `StorageProbe` is a stand-in that does nothing |

No flag is kept: every one in the table is for testing. What a user can
change stays in the build settings (`UPDATE_FEED_URL`,
`PHONE_REMOTE_LOADER_URL`, `OPEN_ON_TV_SHORTCUT_URL` in `Config/App.xcconfig`,
read from Info.plist) and in Settings. The `appletvbrowser://open` scheme
and Siri are not launch flags and work as in every build. The Debug-only
hooks (`#if DEBUG`) are absent from every Release build already.

After the build, `scripts/lint/distribution-build.py` reads every Mach-O
file in the app and fails when it finds any of these, which is the proof
that nothing reached the build:

- a flag's name from the table, with and without its `-`, as bytes in the
  file or, for a name of 15 bytes or fewer, as the first eight bytes of a
  Swift small string built in registers (`movz`/`movk`). A flag whose name
  is also an Info.plist key (`WBUpdateFeedURL`, `WBRemoteLoaderURL`,
  `WBOpenOnTVShortcutURL`) is checked only with its `-`, since the build's
  setting is read by that key;
- the name of a type the configuration removes (`LaunchArguments`,
  `AgentRequest`, `AgentTarget`, `AgentKey`), which Swift's type metadata
  would carry. The check fails too when the sources no longer declare one,
  so the list cannot go stale.

`mise run lint:distribution` is the unsigned build and the check, a few
minutes, so it is not part of `mise run lint`; the milestone check runs it.

Run on the normal Release build (2026-11-16), the check found 49 of the 52
flags the app reads, and all four types: 27 flags as bytes and 22 only as
small strings built in registers, which a plain `strings` search misses.
The three it cannot see there are the ones named like an Info.plist key;
the normal build reads them through `LaunchArguments`, whose absence the
type check proves. (The table also names `-WBDefaultsLimitProbe`, which
nothing reads any more.) On the distribution build it finds nothing in the
app's two binaries, the app and Top Shelf.

A flag added to `TestMode` needs its normal value in
`TestModeDistribution.swift`, or the distribution build stops at that
name. `mise run lint:launch-flags` catches, before any build, a `TestMode`
member the stand-in lacks (Dark Pages' `noColorFilter` reached main that way
on 2026-11-17 and only the milestone check's distribution build noticed), a read
outside the two files and a flag's name in a string the distribution build
compiles, such as a log line: code that never runs still carries its
strings (a log line naming `-WBTestAdvancedRules` was the first thing the
check found).

## Diagnosing a site

For a site whose player or page does not work. Three tools, all for the
simulator or a build of your own; none is on in a normal launch.

**The frame probe.** `-WBFrameProbe YES` adds a script to every frame of a
normal tab (and of a private one with `-WBTestPrivate YES`), in WebKit's
client world, so the page cannot see or change it. It writes to the
diagnostics log, one `Frame main|sub <host>:` line per report, at most 150
per frame and 400 per page:

- `frame`: whether it is the top frame, the referrer's origin, whether
  `MediaSource`, `ManagedMediaSource` and `WebKitMediaSource` exist, and
  what `canPlayType` says about HLS;
- `dom`: videos, audios and frames, the player libraries its markup shows
  (JW Player, video.js, Plyr …), and whether the frame got Answer Cookie
  Banners' script (`consent=yes` or `no`), at DOMContentLoaded, load, and
  3 s and 10 s later;
- `iframe`: a frame added or pointed elsewhere, with the origin it loads;
- `video` / `audio`: each media event (loadstart, play, pause, volumechange,
  error …) with the source's origin and extension, `readyState`,
  `networkState`, the time, whether it is muted, and the error;
- `request`, `script`, `api`: media requests (playlists, segments, files,
  subtitles, keys), script files and fetch or XHR origins, from resource
  timing;
- `error`, `rejection`, `loaderror`: uncaught errors, unhandled rejections
  and elements that failed to load (a blocked script shows here);
- `click`: pointerdown, mousedown and click on a player element or anywhere
  in a subframe, with `isTrusted`, the target and whether the page cancelled
  it.

Addresses are cut to scheme and host ([`privacy.md`](privacy.md)). Read the
log from the simulator's data container
(`xcrun simctl get_app_container <udid> "$(scripts/bundle-id.sh)" data`, then
`Library/Caches/Diagnostics/wb.log`), or off the TV with devicectl.

**Web Inspector.** Debug builds make every page inspectable
(`isInspectable`), and a Release build does with `-WBInspectable YES`.
Safari's Develop menu on the Mac then lists the simulator's pages.
Without Safari, `scripts/inspect/web-inspector.py` talks to the same
inspector from the command line:

```bash
mise run inspect -- <sim-udid> <part-of-the-page-address> frames
mise run inspect -- <sim-udid> film-page eval probe.js --frame embed.example
mise run inspect -- <sim-udid> film-page net 20
```

`eval` evaluates a file's JavaScript (an expression; WebKit's inspector
does not await a promise) in the page or, with `--frame`, in the first frame
whose address contains the text, another origin's included. `net` prints
every request with its Referer, Origin, Cookie and Range, every response
with its type and every failure, for the given seconds. Its output holds
full addresses with their tokens: keep it out of the repository. Whether
Safari lists an Apple TV's pages was not checked.

**A page probe.** `-WBPageProbe` (above) evaluates one expression in the
main frame after each load; the log keeps 400 characters of its value.

What went wrong on a film site, found with these:
[`research/2026-11-07-film-site-players.md`](research/2026-11-07-film-site-players.md).

## Reading the screen as text

Read the screen with `mise run wb -- ui` (`scripts/remote/wb.mts`) rather
than a screenshot, and press controls by identifier with `wb -- press` rather than counting
arrow presses. Take a screenshot only for what text cannot show: layout,
colours, the page's own content (it is not in the list; the page's title
and address are), video. How it works and what it exposes:
[`remote.md`](remote.md#agent-access).

On the Apple TV, `install.sh --agent` launches the build with agent access
and writes the connection file; in a simulator, `wb -- launch` does both:

```bash
WB_ATV_UDID=<udid> WB_ATV_IP=<tv-ip> scripts/device/install.sh --agent
WB_AGENT_REMOTE=<your-file> mise run wb -- launch --sim <sim-udid>   # simulator: needs a file of its own (the default is the TV's)
mise run wb -- launch --device <udid> --host <tv-ip>   # relaunch, no install
mise run wb -- launch --device <udid> --host <tv-ip> -- -WBTestPrivate YES   # with launch arguments

mise run wb -- ui            # what is on screen
mise run wb -- ui --all      # also plain text and images
mise run wb -- key playpause # the toolbar; again, the sidebar beside it
mise run wb -- press sidebar.settings   # by identifier
mise run wb -- press "All Tabs"      # or by label
mise run wb -- press tabs.card --nth 1
mise run wb -- key menu      # closes the panel on top
mise run wb -- key tap       # a clickpad tap, through Tap to Click's rule
mise run wb -- vision --width 960   # the page's text read by Vision, with its time and memory (not in a private tab)
```

`ui` prints, for example:

```text
screen: BrowserViewController
page: "Hop a" http://127.0.0.1:8200/hop?p=a&plan=b,~ mode normal
focus: [toolbar.address] button "127.0.0.1, Not Secure" @660,78 546x54
elements (9):
  [toolbar.sidebar] button "Sidebar" @350,72 66x66
  [toolbar.forward] button "Forward" @506,72 66x66 actions "Tab History"
* [toolbar.address] button "127.0.0.1, Not Secure" @660,78 546x54
```

`press` and `key` answer with `result:` or `error:` and the screen 1.5 s
later; they exit 1 on an error. `key tap` does what a light tap on the
clickpad does with Settings > Siri Remote > Tap to Click on, through the
same timing rule (so not within half a second of a press); its error says
why a tap did nothing ([`engine.md`](engine.md#tap-to-click)). The toolbar's controls are
`toolbar.<name>`, the sidebar's rows `sidebar.*`, the page menu's
`page.<action>`, Share's `share.*`, the start page's first item `start.first` (where focus starts; with no shelf the
search field `start.search`), All Tabs' buttons `tabs.*`,
Settings' rows `settings.*`. `press` first tries the text as an identifier,
then as a label; labels follow the TV's language, identifiers do not. A
press activates the control without moving focus, so a check of where
focus goes still needs pyatv's arrow keys. `key menu` dismisses the screen on top
directly, so that screen's own Menu handling does not run: This Site
closed that way does not reload the page for a change that needs it, as
the remote's Menu does. Alert buttons cannot be pressed by label; move
focus with arrow keys and press select.

The connection file (address, port, secret) is
`~/.config/wb-browser/agent-remote.json`, mode 0600; `WB_AGENT_REMOTE`
moves it. Give each agent its own when several work at once: simulators
share the Mac's ports, so `launch --sim` reads its port from that
simulator's diagnostics log rather than taking the first that answers. A
launch without agent access (any normal launch, an e2e run) ends it; run
`launch` again.

The usual rules still hold on the owner's TV: a press on a Settings row
changes the owner's setting just as the remote would.

Measured on 2026-11-07 (simulator): `ui` took 0.1 s and `press` 1.6 s,
most of it the settle time.

## Remote presses on the Apple TV

The `BrowserUITests` target has one test, `RemotePresses`, that presses
Siri Remote buttons through Apple's `XCUIRemote`. It brings the running app
to the front without relaunching it, so a page opened by deep link stays
put. The presses come from `TEST_RUNNER_WB_KEYS` (xcodebuild hands variables
with that prefix to the test without it):

```bash
# once, and after any app change: build the app and the test runner,
# then install the app (the test run does not replace an installed one)
xcodebuild build-for-testing -project Browser.xcodeproj -scheme Browser \
  -destination 'id=<udid>' -allowProvisioningUpdates
xcrun devicectl device install app --device <udid> <path/to/Release-appletvos/Browser.app>

# each time: press (about 12 s per run)
TEST_RUNNER_WB_KEYS="wait:3,hold:play:1.2,wait:2" xcodebuild test-without-building \
  -project Browser.xcodeproj -scheme Browser -destination 'id=<udid>' \
  -only-testing:BrowserUITests/RemotePresses/testPressSequence
```

Steps are `up`, `down`, `left`, `right`, `select`, `menu`, `play`, `home`,
`hold:<button>:<seconds>`, `double:<button>` (`double:home` opens the app
switcher), `type:<text>` (into the focused text field), `tree` (prints the
accessibility tree between `WB-TREE-BEGIN` and `WB-TREE-END`) and
`wait:<seconds>`, separated by commas. In the app, Play/Pause raises the
toolbar (again, the sidebar beside it), holding it plays the page's video, and Menu goes back (or closes a tab
with no history). The scheme runs tests against the Release build. The
test run does not install the app it built: on 2026-11-07, after
`build-for-testing`, two test runs kept the TV on the older build until
`devicectl device install app` replaced it. Diagnostics lines that never
show up can mean the TV runs an older build.

Device screenshots leave out AVKit's player controls, so read them from
`tree` instead: the PiP button is `AVStartOrSwapPictureInPicture`, and the
`Media Controls` value is the elapsed time.

`testAccessibilityAudit` runs Apple's accessibility audit on whatever the
app shows and prints each issue as a `WB-AUDIT` line, then
`WB-AUDIT-COUNT`.

"Menu" in these steps and in tvOS messages is the Back (<) button on the
current Siri Remote. While a UI test runs, the TV is in Automation Mode: it
shows a notice ("hold TV and Menu" to stop) and ignores the physical remote.
On 2026-11-07 the test runner stayed alive after the last run and the
remote stayed dead. When you finish, check for a leftover runner and stop
it:

```bash
xcrun devicectl device info processes --device <udid> | grep Runner
xcrun devicectl device process terminate --device <udid> --pid <pid>
```

Holding TV and Back on the remote for a few seconds also ends Automation
Mode.

## Focus tests in the simulator

`BrowserUITests/FocusTransitions` walks every screen change in a simulator
and checks where focus is afterwards: on the page's surface
(`browser.surface`) while a page shows, on the start page's search field or
another of its buttons there, and inside whatever screen is on top
otherwise. Checking only that something has focus is not enough: when focus
was lost after Home in the old Play/Pause menu, the covered surface still held it
([`engine.md`](engine.md#focus)).

The transitions: the toolbar's address to the search screen and back; a
new tab; the tab overview and Close All; Play/Pause closing a tab card
(focus stays on a card); Website Settings' Go to (the site's root loads)
and Fit to Width (`/narrow` leaves 100%); Settings from the sidebar, a list
and back twice, back to the sidebar; the native player opening and
closing; the page menu's Reader on and off and Find; a page's `alert`; the
app going to the background and back, on a page and on the start page;
the app switcher over a private page and a private tab's native player
(the black cover, `privacy.cover`, is there, and gone with focus back once
the app is) and over a normal tab's (no cover); a tab switch from the
sidebar's rows; Website Settings' Dark Pages row stepped with Right, the
page menu's Dark following it, and Reset This Site's alert; Down and Up
through the start page's rows; a held Select switching a page between
smart focus and the pointer; the arrows scrolling a panel, then the page. The toolbar
and the page menu: at most ten stops inside the safe area; Back, Down and
Up at the top; the page menu's zoom memory, Block Ads and Dark in a private
tab not reaching a normal one; Tab History from Select held on the
toolbar's Back on `/branch?step=a`; a held Play/Pause over playing
`/audio?autoplay=1` raising the toolbar; and the address field's offer
showing Play Video on `/video` (which then opens the player), Send Enter
with a field active (`/forms?focus=B`), and nothing on `/find`; a page's
own full-screen request (`/fullscreen?anyclick=1`) opening the native
player, and with Site's Player leaving the page full screen, with the
toolbar and the sidebar taking focus over it and after Back left it. The
first page load's "Press Play/Pause for the toolbar" shows once, and the
Remote Controls Guide opens over Settings > Siri Remote, and Back and
Play/Pause close it back onto its row. Pages that report into their titles are read from the current
tab's row in the sidebar (`ToolbarPath.pageTitle`). For the phone
remote: This Network, and `testRemoveOnePairedPhone`, which pairs two
real phones over the WebSocket (`BrowserUITests/PhoneClient.swift`, with
BrowserRemote's own sealing), each with the code it reads off the Phone
Remote screen (a screenshot and a QR detector, `ScreenCode`): the code is
one-time, so the second phone needs the new code the screen shows, and
the old one is refused. Left alone, the code on screen rotates within a
minute (the test waits for it); the code it replaced still opens a
pairing at once and nothing after its 15 s of grace. The test launches with
`-WBTestTimeScale 0.5`, so these are 30 s and 7.5 s: still long enough for
a screenshot to find the new code inside the grace. Then it removes one in Settings > Phone Remote and
checks that the other stays listed and accepted while the removed one's
credential and the old code open nothing. The code comes from Settings >
Phone Remote > Pair a Phone (`testPairAPhoneOpensTheCode`). `testTypedCodeAsksTheTV`
checks the short code under the QR code is the QR code's, types it from a
phone, sees "Allow a new phone?" name the phone with focus on Deny, moves
to Allow and presses Select, and checks the phone paired with the number
the TV showed, and that the used typed code then opens nothing; before
that, a paired phone's Select, Back and Home leave the question open.
`testRenamePairedPhone` pairs a phone, renames it from its row (Rename,
then typing on the keyboard) and checks the row takes the new name.

Start the test server on port 8200, then run the class in your simulator
(about 4 minutes; the scheme tests the Release build):

```bash
/usr/bin/python3 scripts/test-server.py --port 8200
xcodebuild test -project Browser.xcodeproj -scheme Browser \
  -destination 'platform=tvOS Simulator,id=<sim-udid>' \
  -only-testing:BrowserUITests/FocusTransitions
```

Each test launches the app afresh with `-settings.showHints NO`,
`-settings.restoreTabs NO` (Settings > Tabs > On Launch > Home Page) and `-WBOpenURL <address>`, which opens a page at
launch (XCUITest on tvOS cannot open a URL in the app).
`TEST_RUNNER_WB_SERVER` changes the server's address and
`TEST_RUNNER_WB_LAUNCH_ARGS` adds launch arguments. On a wrong focus the
test prints the accessibility tree between `WB-TREE-BEGIN` and
`WB-TREE-END`. A test that opens a page first asks the server for `/`, and
stops with "No test server answers at …" when nothing answers. Without the
server every page loads empty, and five tests (the native player, both
of the old menu's context slot checks, Fit to Width and the page's alert)
used to fail as if focus or the menu were wrong.

Never run them on the Apple TV: a UI test puts it in Automation Mode and
the physical remote stops working.

What the harness cannot do (simulator, 2026-11-07):

- `XCUIRemote`'s long Select does not open a SwiftUI context menu, so a tab
  card's or a sidebar row's own Close Tab is not tested here; Close All is,
  and the phone's e2e presses Close This Tab as a held item's row.
- XCUITest reports no focused element inside AVKit's player, so the player
  test waits for focus to leave the surface, and presses Menu (up to six
  times, each after the last one's result) until the surface has it again.
- A Play/Pause right after a screen change was dropped now and then; the
  tests press once more only when the toolbar does not have focus
  (`ToolbarPath.raise`).
- Over Settings, and the other panels a page sits under, XCUITest still
  reports the page as focused: every element of the web view has
  `hasFocus` (simulator, 2026-11-15). A helper that takes the first focused
  element, such as `ProfileTests.focusedElement` behind `moveFocus` and
  `choose`, can get the page instead of the panel's control and press the
  wrong arrow; in Add Profile it pressed Right 24 times from the page.
  Follow focus among the panel's own controls instead: by an identifier
  prefix, as `ProfileTests.pick` does with `profiles.edit.`, or by the
  focused cell (`ToolbarPath.focusedCell`).

## Native player, sign-in and certificates

`BrowserUITests/PlayerAndSignIn` covers three things a screen cannot show
while the native player or an alert covers the page, so each reads the
test server's `/test-state` (what the pages reported and who signed in):
the `/watchdog` page stays paused under the native player and is at the
player's position after it; agent access reads the screen with the player
up; `/auth/basic` and `/auth/digest` ask for a user name and password (a
wrong one asks again); the server's self-signed HTTPS port shows the
certificate screen. The server serves HTTPS one port above its HTTP one
(`--https-port` moves it), with a certificate it makes once with
`/usr/bin/openssl` into `build/test-pages/`. About 2 minutes:

```bash
/usr/bin/python3 scripts/test-server.py --port 8200     # and HTTPS on 8201
xcodebuild test -project Browser.xcodeproj -scheme Browser \
  -destination 'platform=tvOS Simulator,id=<sim-udid>' \
  -only-testing:BrowserUITests/PlayerAndSignIn
```

The watchdog test opens the player from the toolbar's Play Video: a held
Play/Pause over a playing page raises the toolbar instead
(`testHoldPlayPauseRaisesTheToolbarWhileMediaPlays`).

Under the player the page cannot be asked at a moment of the test's
choosing. The player takes the browser's view out of its window, and
WebKit then suspends the page's process (its log: `ProcessThrottler`,
"Updating process assertion to allow suspension", 0.2 s after "View is
visible" ends). The page runs again only when something wakes it, and its
timers and fetches stall until then: for 9 s, or until the player closed
([`2026-11-22-player-watchdog-page-stops-reporting.md`](bugs/2026-11-22-player-watchdog-page-stops-reporting.md)).
So the page reports at once on the pause and on its watchdog's try 300 ms
later, before it is hidden, with its own clock, and the server keeps every
report (`watchdog-log`). The test judges the reports the page made while
the player was up, whenever they arrived: all paused at one time, none a
restart, and one of them the watchdog's refused try (`blocked`). It prints
them, pass or fail, with the server's time and the page's
(`WB-WATCHDOG-BEGIN`). `TEST_RUNNER_WB_LAUNCH_ARGS='-WBScriptMediaPause YES'`
turns the media suspension off, as on a WebKit without it: the test must
then fail with "the page's video plays under the native player".

## Now Playing

`scripts/sim/now-playing.py` launches the app in your simulator on a page,
optionally holds Play/Pause to open the native player (`--native`), and prints every player `mediaremoted` made for that launch:
WebKit's (`com.apple.WebKit.GPU`, a page's media, counted also before or
without the app as its parent, as for a private tab) or the app's own
(AVKit's native player), with the titles of its items, whether it played
and whether it became the now playing app. Players of earlier launches
are left out by their pids, since `mediaremoted` goes on naming them for a
while. `--forbid` and `--expect` make it a check of titles, `--absent` a
check that no player of the app shows up at all:

```bash
/usr/bin/python3 -I scripts/sim/now-playing.py --sim <sim-udid> \
  --url 'http://127.0.0.1:8200/audio?autoplay=1&session=1' \
  --forbid 'Secret Song' --forbid 'Audio page' --expect 'Web Browser' -- -WBProfile <pin-profile-id>
```

On 2026-11-08 (simulator, tvOS 27.2), with a test profile made with
`-WBProfile bbbbbbb1 -WBProfilePIN 1234`: page media published "Secret
Song" in the default profile and "Web Browser" in the PIN profile; the
native player on `/video` published "Video with subtitles" and "Web
Browser"; `-settings.hideNowPlaying NO` in the PIN profile and `YES` in the
default one turned it around. WebKit's
`_nowPlayingMediaTitleAndArtist:` answered an empty title in every case
on tvOS, so it cannot stand in for this log.

A UI test cannot read that log from inside the simulator, and
MediaRemote answers a process without its entitlement nothing (tried
2026-12-03). So the test server reads it for them: started with
`--now-playing-sim <udid>`, which `mise run ui:only` passes, it streams
`mediaremoted`'s Now Playing log of that simulator and keeps, per player
of the app, whether it may be the now playing app, whether it has an item,
and the item's title and artist, with every change, in `/test-state`'s
`now-playing`. A player whose process ends goes with it: `mediaremoted`
removes the client without clearing its item. `ClosedPagesTests` reads it after a profile switch and a
lock; a test run against a server without it skips those checks and says
why.

## Media commands

Siri cannot be driven in the simulator, but the MediaRemote commands it
and Control Center send can. `scripts/sim/media-command.py` builds
`scripts/sim/media-command.c` for the tvOS simulator (once, into
`build/media-command/`) and runs it there with `simctl spawn`. The
command goes to WebKit's Now Playing player, the one a page's media
publishes; `--now-playing` sends it to whatever `mediaremoted` takes as
the now playing app, as a sender that names no player does. `commands`
lists what WebKit's player last told `mediaremoted` it supports:

```bash
/usr/bin/python3 -I scripts/sim/media-command.py --sim <sim-udid> skip-forward 30
/usr/bin/python3 -I scripts/sim/media-command.py --sim <sim-udid> skip-backward 10
/usr/bin/python3 -I scripts/sim/media-command.py --sim <sim-udid> seek 300
/usr/bin/python3 -I scripts/sim/media-command.py --sim <sim-udid> play
/usr/bin/python3 -I scripts/sim/media-command.py --sim <sim-udid> commands
```

`/audio?autoplay=1&seeks=1` reports each seek to the test server's log
(`/beacon?audio=seeked&t=…`) besides its position every 2 s. Two traps:
`mediaremoted` drops a command from a sender without
`com.apple.mediaremote.send-commands`, which the script embeds as the
simulator's simulated entitlements (a signature that carries it makes
`simctl spawn` refuse the binary); and `simctl launch
--terminate-running-process` leaves tvOS's Home screen over the app, so
the page runs in the background ([`relaunch.mts`](../scripts/sim/relaunch.mts)).
Terminate, wait a few seconds, then launch. What the commands do:
[`engine.md`](engine.md#siris-skip-and-seek-over-page-media).

## Profile tests in the simulator

`BrowserUITests/ProfileTests` opens profiles with `-WBProfile` and through
the picker, and reads what a page found from the test server's
`/profile-data` (a cookie, localStorage and IndexedDB named after the
profile, reported to `/profile-data/last`):

- `testProfilesKeepSiteDataApart`: two test profiles (`aaaaaaa1`,
  `aaaaaaa2`) and the default one keep cookies, localStorage and IndexedDB
  apart across a kill and relaunch.
- `testPickerSwitchesProfiles`: the menu's avatar opens the picker, Menu
  backs out, a card switches and the menu then shows that profile.
- `testAddAndDeleteProfileInSettings`: Settings > Profiles adds one by name
  and deletes it from Edit Profile after the confirmation.
- `testPINLocksAndUnlocks`: a PIN set by typing it twice on the pad locks
  the profile after the app was away (`-WBProfileLockSeconds 2`); a wrong
  PIN says so, the right one brings the page back; the PIN is removed again.
- `testGuestLeavesNothing`: Guest's tabs are private, Favorite is dimmed,
  and nothing of one Guest session reaches the next or the default profile.

Run them like the focus tests, with the server on port 8200 (or
`TEST_RUNNER_WB_SERVER`):

```bash
xcodebuild test -project Browser.xcodeproj -scheme Browser \
  -destination 'platform=tvOS Simulator,id=<sim-udid>' \
  -only-testing:BrowserUITests/ProfileTests
```

Delete the app from the simulator first to cover a fresh install's first
launch, which only that launch runs (`xcrun simctl boot <sim-udid>`, then
`xcrun simctl uninstall <sim-udid> "$(scripts/bundle-id.sh)"`: on a shut-down
simulator `uninstall` fails, and the old profiles stay): the first launch of a fresh install once crashed in
code that a flag then skipped on every later launch (docs/bugs/2026-11-08-first-launch-crash.md). After a run,
the diagnostics log in the app's container must name no profile: grep it
for the test profiles' names (`Test aaaaaaa1`) and expect nothing.

`BrowserUITests/ClosedPagesTests` checks that nothing of a closed page goes
on (docs/bugs/2026-12-01-profile-switch-old-audio.md): `/audio?report=<id>`
reports to `/test-state` while it plays, and the test fails on any report
after the moment it should have stopped, and on a diagnostics log line that
says a closed page's web view is still in memory two seconds later. Three
tests: a switch from the picker (the page asks to play only once the picker
covers it, `start=20`, since a Play/Pause press over playing page media
goes to the media), a switch from a phone (`PhoneClient`) with the page in
a private tab, and the phone's Close on the playing tab:

```bash
mise run ui:only -- --sim <sim-udid> ClosedPagesTests
```

## README screenshots

`mise run screenshots` makes the README's pictures in one run: each screen
in Dark and Light, 1280 × 720, in `docs/images/readme/`, with
`manifest.json` beside them.

```bash
DEVLOCK_TOKEN=<your-task> mise run screenshots
mise run screenshots -- --build              # build the app and the tests even if nothing changed
mise run screenshots -- --sim <tv-udid> --phone <iphone-udid>   # your own simulators, no pool
mise run screenshots -- --no-phone           # leave out the phone remote panel
```

`scripts/screenshots/run.mts` does four things:

1. **The pages.** It starts this checkout's test server with six more
   ports (`--also-port`), one per demo site
   ([`test-pages.md`](test-pages.md), rows 48 to 50). A favourite takes
   its icon from its origin's manifest, so each site needs an origin of its
   own; on one origin all six tiles would share an icon, and a tile for
   `127.0.0.1` without one shows a grey globe.
2. **The TV's screens.** It claims a pool Apple TV and runs
   `BrowserUITests/ReadmeScreenshots` through `scripts/ui/only.sh` (a fresh
   install, the `native-tests` lock). The class's first test fills the
   library the later screens show: the six sites as favourites, three
   articles read and three saved for later. Each add is checked on a
   second pass through the Share menu and repeated if it did not stay: a
   fresh install converts its block lists in its first minute, and four
   of six favourites added then were lost to the next launch. No film is
   watched, since a Continue Watching shelf would come first and push the
   favourites down. Every launch passes `-library.seeded YES`, so the
   starter favourites (public sites) never appear, and `-AppleLanguages
   (en) -AppleLocale en_US`, so numbers read "10,763" whatever the Mac's
   region. Each screen test then launches the app with `-WBAppearance dark`
   and `light`, drives it there with `XCUIRemote`, and writes
   `XCUIScreen`'s PNG to `$WB_WORK_ROOT/screenshots/<checkout folder>/png`.
   The app and the tests are built again only when `HEAD`, or the
   uncommitted changes outside `docs/`, differ from the last build the
   script made (`screenshots-source.txt` in the DerivedData folder), or
   with `--build`.
3. **The phone remote panel.** It claims `WB-Pool-ios1`, launches the app
   with a one-time code (`wb -- launch … -WBPhoneRemoteCode`), opens the
   pairing link in the iPhone's Safari, in the same appearance, and puts
   the two screens side by side.
4. **Compression.** Each capture is scaled to 1280 × 720 (ffmpeg,
   Lanczos), then encoded as WebP (`cwebp -m 6 -sharp_yuv`) and AVIF
   (`avifenc -s 4`) at quality 95, 90, 85 and so on until the SSIMULACRA2
   score against the scaled PNG falls under 85, then one step at a time
   below the last quality that passed. The smallest file that scored 85 or
   more is kept, in whichever format; 85 is "very high quality" on
   SSIMULACRA2's scale. The run fails when an image reaches 85 at no
   quality. `manifest.json` lists each file's format, quality, score and
   bytes, and the tools' versions. `scripts/screenshots/compress.test.mts`
   checks the search (`mise run test:scripts`).

The images:

| Name | Screen |
| --- | --- |
| `start-page` | the start page: favourites, then the shelves |
| `toolbar-sidebar` | a page with the toolbar raised and the sidebar beside it |
| `smart-focus` | smart focus's highlight on a card |
| `pointer` | the pointer on a page |
| `reader` | Reader, reading aloud |
| `player` | the native player with subtitles |
| `all-tabs` | All Tabs |
| `profiles`, `pin` | the profile picker, and a profile's PIN pad with two digits typed |
| `ad-blocking` | Settings > General > Ad Blocking |
| `save-for-later` | the Save for Later list, from the sidebar (not the start page's shelf: Down does not reach it under a one-tile Frequently Visited shelf) |
| `link-menu` | the link menu, Select held on a highlighted link |
| `phone-remote` | the TV beside the iPhone's Safari showing the panel |

Each name has a `-dark` and a `-light` file; the extension is the one the
manifest gives. The same name in both appearances lets the README pick
one with `<picture>`:

```html
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/start-page-dark.avif">
  <img src="docs/images/readme/start-page-light.avif" alt="The start page">
</picture>
```

Measured on 2026-11-16 (tvOS 27.2 and iOS 27.2 simulators, a Debug build
made first): the whole run took 1,466 s, about 20 minutes of it the build
and the UI test class (the library alone, 438 s: each launch takes about
15 s, and every favourite and saved page is checked on a second pass),
under a minute the phone, and 4 minutes the compression (about 10 s an
image). AVIF won every one of the 26 images, at quality 39 to 74 with
scores from 85.0 to 86.0 (on one start page capture tried first, WebP
reached 85 at 22.6 KB where AVIF did at 16.0 KB). They came to 472 KB in all, 5 to 33 KB each.

The encoders and the scorer come from Homebrew (`webp`, `libavif`,
`jpeg-xl`, which ships `ssimulacra2`), not mise; the script stops and
names any that is missing. The sample profiles are "Kids" (PIN 1234) and
"Family", added in Settings by the class.

## Menu buttons flashing white

A glitch that lasts a frame or two never shows in a screenshot or the
accessibility tree, so `scripts/ui/menu-flash.py` films it. It launches the
installed app in your simulator on the start page, whose dark backdrop
shows any white, raises the toolbar, starts `simctl io recordVideo`, sweeps
focus along the toolbar both ways after pauses and reads every frame of the
toolbar's band with ffmpeg. It fails on a frame with more than two light
buttons (only the button losing focus and the one gaining it may be light)
and on a white button with no label on it. The glitch was found on the old
Play/Pause menu, which design stage 6d removed; the script watches the
toolbar since. About a minute:

```bash
mise run menu-flash -- <sim-udid>
```

`--page` opens a page under the toolbar (it needs the test server then),
`--out` moves the video
(`$WB_WORK_ROOT/menu-flash` by default) and `--keep` keeps it when nothing
is found; after a failure it is always kept, and the findings name its
frames. Run it after any change to the toolbar's buttons, their style, or
what wraps them. On 2026-11-08, before the fix in
[`2026-11-08-menu-flash.md`](bugs/2026-11-08-menu-flash.md), it found 43 frames with a row lit up and 115 blank
white buttons; after it, none.

The film needs a simulator, so `mise run lint` also has a static guard,
`lint:glass` (`scripts/lint/glass-focus.py`): it fails on a
`GlassEffectContainer` in the app or a `.glassProminent` button with a
`.clear` tint, the two causes. On the code before the fix it reported both
(three places); on the fix, nothing.

## Rows with several buttons

A `Form` or `List` row that holds several buttons with the system's style
is one focusable cell on tvOS, and Select on it runs every button in it,
in order. Add Profile's pictures and colours did that
([`2026-11-15-add-profile-picture-not-taken.md`](bugs/2026-11-15-add-profile-picture-not-taken.md)),
and so did an extension's Options and Popup
([`2026-11-15-extension-pages-one-row.md`](bugs/2026-11-15-extension-pages-one-row.md)).
Give each control a row of its own, or a button style of its own (each
button then takes focus by itself).

`lint:form-rows` (`scripts/lint/form-rows.py`) fails on the shape: in a
file with a `Form` or `List`, a stack or grid holding two or more controls,
or a `ForEach` that makes them, with no `.buttonStyle` other than
`.automatic`. It cannot see a row built from a view in another file, or
controls behind a wrapper of ours, so it guards the shape and does not prove
its absence; `// form-rows: <why>` on the line before waives a stack that
is not a row. On the code before the two fixes it reported both rows and
nothing else. On screen, `ProfileTests/testPictureAndColourAreSaved` and
`ExtensionPagesTests` press each control and check that only it acted.

## The app icon

`mise run icon` (`scripts/icon/build.py`) redraws every file of the brand
assets (`Browser/Resources/Assets.xcassets/App Icon & Top Shelf
Image.brandassets`) and `docs/icon.png` from round 4's
`docs/design/2026-12-02-name-and-icon-round4/draw.py`
([DESIGN.md, The app icon](../DESIGN.md#the-app-icon)). Never edit these
PNGs by hand. It needs Google Chrome, which draws the SVG layers as it drew
round 4's pictures, and oxipng; it takes a few minutes. Before it writes,
it fails when a layer above the back shows a pixel in a corner the home
screen rounds off or puts a solid shape within `draw.py`'s margin.

`lint:icon` (`scripts/lint/image-stacks.py`) checks the files however they
were made: two to five layers per image stack, each listed layer present
and no other, an image at every scale the role needs (the home screen's
400 × 240 at 1x and 2x, the App Store's 1280 × 768 at 1x, the Top Shelf's
at 1x and 2x), each the right size in pixels, and the back layer and the
Top Shelf images opaque. The build does not catch all of these: on
2026-12-03 `actool` compiled a 2x layer drawn at 400 × 240 without an
error, a warning or a notice. A layer folder left out of `Contents.json`
it counts as one more layer, last, so the build fails only when that makes
more than five layers or puts a transparent one at the back.

## Sanitizers

`scripts/sanitizers.sh` builds the app and the UI tests in Debug with one
sanitizer, installs the app in your simulator, runs the monkey test (below)
and `FocusTransitions` against it, then the BrowserCore package tests with
the same sanitizer on the Mac:

```bash
scripts/sanitizers.sh <sim-udid> thread 300     # Thread Sanitizer, a 5-minute monkey
scripts/sanitizers.sh <sim-udid> address 300    # Address Sanitizer
scripts/sanitizers.sh <sim-udid> undefined 300  # Undefined Behavior Sanitizer (no package run)
```

The build lands in `build/DerivedData/sanitizers/<sanitizer>`
(`WB_DERIVED_DATA` moves it), the reports in
`build/sanitizers/<sanitizer>-<time>/`. Debug, because Swift's own debug
checks (overflow, misaligned loads, exclusivity) are compiled out of
Release; the first run found one of those at launch (docs/bugs/2026-11-07-debug-unaligned-read.md, the block
lists' rule files). Thread, Address and Undefined Behavior Sanitizer all
build for the tvOS simulator (Xcode 27.2); Thread and Address Sanitizer
runs are recorded in ROADMAP step 3c. A sanitizer build cannot go on the
Apple TV.

Before `FocusTransitions`, the script installs the app afresh: the monkey
leaves per-site choices behind (Dark Pages on for the test server's host),
and the focus tests expect the defaults. Under Address Sanitizer the
package run skips `deepRecursion`, which builds a 30,000-level trie on
`LargeStack`'s 64 MB thread: Address Sanitizer's larger frames overflow
it, which no normal build does.

Every run also turns on, through the app's launch environment:

| Variable | Value | What it does |
| --- | --- | --- |
| `DYLD_INSERT_LIBRARIES` | `/usr/lib/libMainThreadChecker.dylib` | Main Thread Checker, from the simulator's runtime; `MTC_RESET_INSERT_LIBRARIES=1` keeps it out of child processes, `MTC_CRASH_ON_REPORT=1` turns a report into a crash |
| `SWIFT_IS_CURRENT_EXECUTOR_LEGACY_MODE_OVERRIDE` | `isIsolatingCurrentContext` | Swift 6.2's executor check: code that runs on the wrong actor traps, as the Now Playing artwork crash did on the TV (`legacy` turns it into a warning) |
| `SWIFT_UNEXPECTED_EXECUTOR_LOG_LEVEL` | `2` | a failed dynamic isolation check crashes (`1` warns, `0` is silent) |
| `SWIFT_DEBUG_VALIDATE_UNCHECKED_CONTINUATIONS` | `1` | an unchecked continuation resumed twice is an error instead of undefined behaviour |
| `TSAN_OPTIONS` | `halt_on_error=0` | every race is reported, not only the first |
| `ASAN_OPTIONS` | `halt_on_error=1:detect_stack_use_after_return=1` | the first memory error crashes, with its report |

The Swift variables are documented in the Swift runtime's
`stdlib/public/runtime/EnvironmentVariables.def` and
`stdlib/public/Concurrency/Actor.cpp`. The monkey's `--swift-warn` switches
them to warnings, to list every isolation slip in one run instead of
stopping at the first.

The monkey launches the app itself, with `simctl launch --stderr`, so the
sanitizers' and the checkers' reports land in `app.err`, and
`summary.json` counts each report once, by its first frame in the app's
code. `FocusTransitions` launches the app through XCUITest, which keeps no
stderr: it passes `TEST_RUNNER_WB_APP_ENV` (space-separated `NAME=value`)
to the app, and Thread Sanitizer writes to
`build/sanitizers/<run>/focus-tsan.<pid>` (`log_path`).

The package alone, on the Mac:

```bash
swift test --package-path Packages/BrowserCore --sanitize=thread
swift test --package-path Packages/BrowserCore --sanitize=address
```

What the app's stderr carries that is not ours: WebKit prints a seven-line
backtrace ending in `-[WKWebView _setupPageConfiguration:withPool:]` once
per web view; it is WebKit's own debug report, not a crash.

## Monkey test

`BrowserUITests/Monkey` sends random, weighted Siri Remote input for a set
time: arrows, Select, Menu, Play/Pause (single, double and held), held
Select, typing a test page's address into the search screen, and pauses.
`scripts/monkey/run.mts` (`mise run monkey`) runs it and, at the same time, acts as a phone on
the remote's channel: pointer moves, scrolls, clicks and double clicks,
opening test pages (in this tab or a new one), typing into the TV's prompt,
new, switched and closed tabs, favourites, media play, pause, skip and
seek, the phone's own Back, Menu, Home and Select buttons, page zoom, This
Site's choices and buttons, a control from the phone's screen list, and,
through agent access, pressing any control on screen by its identifier and
the menu and back keys. Every choice comes from a seeded
generator.

```bash
# once: build the app and the UI tests (add -enableThreadSanitizer YES for a TSan run)
xcodebuild build-for-testing -project Browser.xcodeproj -scheme Browser -configuration Debug \
  -destination 'platform=tvOS Simulator,id=<sim-udid>' -derivedDataPath <dd>
xcrun simctl install <sim-udid> <dd>/Build/Products/Debug-appletvsimulator/Browser.app

# a 10-minute run with a random seed (printed)
mise run monkey -- --sim <sim-udid> --derived-data <dd>

# replay: the same seed, stopping the presses where the failing run stopped
mise run monkey -- --sim <sim-udid> --derived-data <dd> --seed 4242 --seconds 900 --steps 1312
```

Options: `--seconds` (default 600), `--seed`, `--steps`, `--port` (the test
server's; started on it when nothing answers; default 8200), `--hang`
(default 20 s), `--storm` (default 5 per minute), `--no-phone`,
`--mtc-crash`, `--swift-warn`, `--out` (default `build/monkey/<time>`).

It fails on:

- a crash: a new `Browser-*.ips` for this simulator in
  `~/Library/Logs/DiagnosticReports` (the summary prints its crashed
  thread), or the app not running after a press;
- a hang: no answer to the phone side's `ui` request for `--hang` seconds
  while the app runs (asked every 2 s; the app answers on its main
  thread), or an accessibility query after a press that takes that long
  (XCUITest needs the main thread to answer it). A slow press alone is
  logged as `slow`, not failed: XCUITest waits up to 60 s for the app to
  go idle after every event, and with the phone loading pages alongside it
  sometimes never does;
- a storm: `--storm` "Web content process ended" lines in the diagnostics
  log within 60 s.

Crash reports from other processes (WebKit's, and the simulator's screen
saver, `IdleScreen`, which crashed by itself during runs) are listed, not
failed.

XCUITest ends a test method when an element it acts on is gone, which
happens when a phone command closes the screen between the check and the
press. That is the harness, not the app: `run.mts` starts the test again at
the next step (`WB_MONKEY_FIRST`, which skips the seed's draws for the steps
already sent) and counts it as `harnessRestarts`. Any other failure ends
the run.

What it writes to `--out`: `xcodebuild.log` (every press as a
`WB-MONKEY <step> +<seconds>s <input>` line; on a failure the last 50 again
as `WB-MONKEY-LAST`), `phone.log` and `phone-last.log` (the phone's
commands), `app.err` (the sanitizer and checker reports), `result.xcresult`
and `summary.json`: the seed, presses, phone commands, how often the app
went to the background, web content process ends, the reports by site and
the findings.

Replaying: the presses replay exactly, in order, because no draw depends on
the screen; `--steps` stops them at the failing step. The phone's commands
replay in the same order, but they interleave with the presses by time, so
a failure that needs both may take a few replays.

Guard rails:

- Menu at the app's root sends it to the home screen. The test counts each
  time the app went to the background and brings it back with `activate()`;
  the count is in the summary.
- Local pages only. The app runs with `-WBLocalOnly YES`, which refuses
  every page and frame load and every userscript request that is not to a
  loopback address, and with `-settings.searchSuggestions NO` in the
  argument domain, so suggestions, on by default, stay off for the run
  and a press in Settings cannot turn them on. Typed text is a test page's address. `/trackers` and `/embeds`
  are not in the page list. App-level fetches that do not go through a page
  (block list refreshes, userscript update checks for scripts installed
  before) are not covered by the switch.
- Private tabs: the monkey opens them like any other; nothing it does
  touches the Apple TV, and the simulator's data is the test's own.
- Simulator only. A UI test puts an Apple TV in Automation Mode, and the
  monkey would change the owner's settings and tabs.
- On a Mac shared with other agents, hold `native-tests` for the whole run
  (`scripts/lock.sh run native-tests "<what>" <ttl> -- timeout <ttl> mise run monkey -- ...`).
  For an hour, run four quarters with seeds `S`, `S+1`, `S+2` and `S+3`, and
  let others' tests through in between.

The XCUITest harness has no touch surface; the phone's moves stand in for
it (they move the same pointer). Its presses go through `XCUIRemote`, so
the simulator's input wedge after fast bursts (Pressing the
remote's keys in the simulator) can look like a hang: a hang finding is checked by hand before it
counts as an app bug.

## Touch-surface swipes and clicks: pyatv

`XCUIRemote` has no touch surface, so the pointer cannot move with it.
`scripts/touch/atv.py` sends swipes and clicks through
[pyatv](https://github.com/postlund/pyatv) over the Companion protocol, the
way the Remote app on an iPhone does.

```bash
export WB_ATV_IP=<apple-tv-lan-ip>
mise run atv -- pair     # once; type the PIN the TV shows
mise run atv -- steps "swipe:450:500:540:500:300,wait:0.5,click"
```

`mise run atv` is `uv run --locked --script scripts/touch/atv.py`: the
script declares its dependencies in its own header (PEP 723), and uv
installs exactly what `scripts/touch/atv.py.lock` holds, with hashes and
wheels only, into a cached environment of its own. Nothing to set up by
hand.

`key:<button>` presses a remote button the same way (`up`, `down`, `left`,
`right`, `select`, `menu`, `home`, `play_pause`; add `:hold` to hold for a
second). pyatv's public API has no hold for Play/Pause, so
`key:play_pause:hold` calls the Companion remote's own press; it plays the
page's video in the browser like a held button on the Siri Remote.
`:hold:<seconds>` holds for that long, from 0.1 to 10 s: `key:select:hold:3`
is device checklist item 89's 3-second hold. pyatv has no timed hold, so
`atv_keys.py` sends the button down and, after the wait, up itself, the
same Companion commands pyatv's own hold sends; `mise run atv:deps-check`
fails if a pyatv upgrade renames them. A hold out of range, or anything
after `:hold` but a number, is refused before the button goes down.
A plain press sends down and up together too. pyatv sends up only after the
TV has answered down: of 270 presses on 2027-01-02 that made 4 last 0.35 s or
more, long enough to open a row's held menu, and 12 in one row never arrived.
Together, all of 210 arrived and none took longer than 0.04 s.
Unlike `XCUIRemote`, it does not put the TV in Automation Mode,
so focus behaves as it does for a person. `text:<value>` sets the text of the
field the system keyboard is showing, so the browser's text prompt can be
filled: `key:select` on the prompt's field opens the keyboard, then
`text:abc`, then `key:down` three times and `key:select` reach the keyboard's
done.

`key:home` is the remote's TV button (Companion has no separate Home
command), so it does what Settings > Remotes and Devices > TV Button says:
set to the Apple TV app, it opens that app, and pressing it again there
leaves it in place (seen on 2026-12-17). A double press opens the app
switcher; whether two `key:home` steps, 0.2 s apart plus the network's
time, count as one has not been tried. To reach the Home Screen,
hold Back instead: `key:menu:hold` (Apple's remote guide). Tried from the
browser on 2026-12-17, it showed the same full-screen Apple TV logo as
`key:home`, not the Home Screen; `sleep` works from there.

`tap` touches the surface and lifts without a click, the way a thumb taps
it: Settings > Siri Remote > Tap to Click checks it (`TapToClick` in
BrowserCore). `tap` alone touches the centre for 80 ms; `tap:<x>:<y>:<ms>`
chooses the place and how long the touch lasts, so `tap:500:500:400` is a
resting thumb. Each step waits 0.2 s after it, which is inside the 0.3 s
after a touch when no tap counts, so put `wait:1` between taps that should
each click:

```bash
mise run atv -- steps "tap,wait:1,tap:500:500:400,wait:1,swipe:450:500:540:500:300,tap"
```

With Tap to Click on, only the first `tap` clicks. Launch with
`-WBLogPresses YES` to read each touch's verdict in the diagnostics log
(`Touch lifted: tap`, `tooLong`, `moved`, `pressed`, `tooSoon`).

`sleep` puts the Apple TV to sleep and `wake` wakes it, through pyatv's
power interface (over Companion, the remote's Sleep and Wake commands).
pyatv does not wait for the TV to get there, so each step then reads the
attention state the TV reports, as `owner-hold` does, for up to 10 s. It
prints `the TV is Asleep` (or `Awake`) and exits 1 on anything else. The
screen saver is not sleep, so a `sleep` that only reaches `Screensaver`
fails. Device checklist item 66's "(slept)" path is a sleep, a few minutes,
a wake and a launch:

```bash
mise run atv -- steps "sleep"
# a few minutes later
mise run atv -- steps "wake"
```

`state` prints the same state and changes nothing.

Run them as two commands: whether the TV keeps the Companion connection
while it sleeps has not been checked. Neither step had been run against the
TV when it was added (2026-11-15); its logic is tested without one
(`scripts/touch/test_atv_power.py`, in `mise run test:scripts`). Like every
TV step, both run under the `appletv` lock, and never while the owner
holds the TV.

With Arrow Buttons on Move Pointer, `key:left` and the others move the
pointer 18 points per tap; `:hold` holds for 1 s, which moved it 640 to 780
points on the TV (the curve gives 680; the rest is network timing). A tap
step, the screenshot and the server log are enough to place the pointer on
a target. The drag, click and frame pages (`/drag`, `/dblclick`, `/frames`)
report every event to the server log, which is the surest check.

Things that misled checks on 2026-11-07:

- pyatv swipes reach the browsing surface (the pointer moves) but moved
  no focus in a SwiftUI panel: in the Tabs grid neither a left nor an up
  swipe did anything. Use `key:` steps to move focus there, and do not
  read a swipe's silence in a panel as an app bug.
- On a site's front page This Site's Go to is dimmed, so focus starts on
  Fit to Width, not Go to; one `key:down` too many lands on a per-site
  switch and `select` flips it. Screenshot before each `select` there.
- `open?url=` with `--terminate-existing` twice left the TV on its home
  screen, with the app not in front. Take a screenshot before sending
  `select`: on the home screen it opens whatever app has focus.
- Every `appletvbrowser://open` adds a tab unless the current tab is the
  start page.
- The owner's Default Page Zoom was 200%. The browser zooms with CSS `zoom`,
  so a page's own drag code that adds `clientX` deltas to `style.left`
  moves twice as far as the pointer, as it would with a mouse.

Coordinates run from 0 to 1000 across the touch surface. A swipe moves the
pointer by the distance, with acceleration (on the TV here, 250 units moved
it about a third of the screen). In the native player a swipe moves the scrub
needle and a click commits it.

What to know before using it (audit of 2026-11-07, pyatv 0.18.0):

- The source on PyPI matches the GitHub tag. It sends nothing anywhere but
  the TV, and nothing on the Companion path listens on a port.
- The lock pins 31 packages with hashes, wheels only (`no-build`). Since
  2026-12-05 it holds protobuf 7.36.2 and srptools 1.0.1, capped below 2
  ([audit](audits/2026-12-05-tv-script-deps.md)); OSV lists no
  advisory for any locked version. Several are compiled wheels
  (cryptography, protobuf, miniaudio and others). The script needs 3.14
  (`requires-python`): miniaudio 1.71 had no 3.15 wheel; 1.73 has one, but
  the rest of the lock was not checked on 3.15.
- The pairing file holds the long-term private key in plain text. It
  defaults to `~/.config/wb-browser/pyatv.conf` (`WB_ATV_CREDS` moves it);
  keep it out of every repo. Unpair under the TV's Settings > Remotes and
  Devices if it leaks.
- Pairing does not check the TV's proof (later connects do), so pair only on
  a network you trust.
- Never turn on pyatv's DEBUG logging: it writes the keys and the PIN.

Other routes, checked on 2026-11-07:

- Xcode's device-interaction tools (its MCP server) only drive simulators;
  they do not offer a physical Apple TV.
- Appium's tvOS driver wraps `XCUIRemote` and says gestures do not work on
  tvOS, so it adds nothing here.

## Typing from the iPhone keyboard

The iPhone's Apple TV keyboard (the notification that appears when a TV
field is edited) types through a remote text session: each key arrives as
an insertion, and the TV sends the field's text back to the phone whenever
the field changes. A field the app writes while you type sends an older
text back, and the phone deletes what you just typed (docs/bugs/2026-11-07-iphone-typing-loses-characters.md). Two checks
cover it.

On the Apple TV, `atv.py`'s `keys:` step types the way the iPhone does, one
insertion per character into one session, `WB_TYPE_MS` apart (default 90).
It prints how many text updates the TV sent back and fails when one went
back to an older text; `expect:` then reads the field. With the search
screen open (Play/Pause for the menu, then select on the address bar):

```bash
WB_TYPE_MS=30 mise run atv -- steps \
  "text:,keys:hızlı yazınca ışık ĞÜŞİÖÇ https://example.com/a?q=1,expect:hızlı yazınca ışık ĞÜŞİÖÇ https://example.com/a?q=1"
```

Steps are split at commas, so the text cannot hold one. The TV returns
only the text near the cursor once it is long; `expect:` then checks that
the field ends with it. A text field gives the keyboard no input while the
screen saver is up (`No text field is being edited`): press `key:menu`
once to wake it.

`keys:` sends what pyatv can send, which is not everything the iPhone's
keyboard sends. To check the real phone, run `listen:` and type on the
iPhone: it joins the TV's text session without typing or stopping it and
prints, with the time, every update the TV sends to keyboards, marking one
that goes back to an older text. A healthy field sends no text back while
you type (Apple's Search app sends none); one text update per key, or two,
is the bug.

```bash
mise run atv -- steps "listen:300"
```

Before you compare runs, check which commit is on the TV: a branch name is
not enough, because the branch may have moved since the install.

In the simulator, `scripts/typing/field-writes.sh` types into the search
screen under lldb and fails when anything sets the field's text meanwhile,
with each write's old and new value and the function that made it. It
needs the build and the UI test runner from `build-for-testing`, installed:

```bash
scripts/typing/field-writes.sh <sim-udid> <derived-data>
```

XCUITest's own `typeText` cannot show the loss: a local keyboard edits in
step with the app, so the field ends right even while the app writes it.

Measured on 2026-11-07 (tvOS 27.2): before the fix, 207 keys at 30 ms made
the TV send 279 updates, 7 of them back to an older text, and the
simulator check logged 20 writes for 85 characters. After it, the TV sent
none and the simulator logged none.

To check by hand with a real iPhone: open the search screen, type a long
line at your normal speed on the phone's keyboard (for example
`hızlı yazınca harf kaybolmasın 0123456789`), and watch both screens. The
text on the phone must never shrink, and the TV must show exactly what
you typed. Do the same in a page's text field (the prompt that opens when
you click one).

## Phone remote

`scripts/remote/e2e.mts` (`mise run e2e`) acts as a phone against the running app over
the WebSocket (the Home choice's transport). It
launches the installed app with `-WBPhoneRemoteSecret <random secret>`,
which turns the remote on with that secret for one launch (not stored), and
`-WBPhoneRemoteCode <random secret>`, whose enrolment it checks too,
then serves a test page from the Mac, opens it on the TV and checks the
effects through the state the TV publishes: the page's title changes when
the TV clicks a quadrant (with the click's `detail`), scrolls, or submits
the field the phone filled. It also checks Now Playing on a 30-second clip
that ffmpeg renders, and sends the requests an attacker would (wrong Host,
a GET that acts, a POST, another origin, cross-site, a missing token, a
v1 loader's socket, a wrong token, which must get a socket closed with
4401, a replay, a wrong key), and enrolment: the code's secret opens a
socket told to enrol that gets no panel or state until it does, and the
credential it gets then connects as that phone; the code it used is then
refused with 4410. After the relaunch it checks Add to Home Screen's
transfer secret over the scripts' WebSocket: it pairs a phone of its own
at once, then gets 4410, and an unused one gets 4401 after this launch's
4 s (`-WBPhoneRemoteTransferSeconds 4`). Round 2's checks drive the Page tab (zoom,
two of This Site's choices for the Mac's address, then Reset This Site to
put them back), the buttons (Back twice on a tab's first page and on a new
tab's start page must leave the tabs and the app alone; Menu, Select,
Home) and the screen list (sections, focus, a tap that opens the search
screen, a stale list refused, no field values). It checks that this launch
refuses agent requests, then relaunches with agent access, checks `ui`,
`key` and `press` (Reading the screen as text), and uses them to open a
private tab on a page with a random title that no state message may
contain, over the page, the menu or the tab grid; then it closes that tab.
In a simulator only (it adds and deletes a profile), it relaunches into a
test profile (`-WBProfile e2e0e2e0`, `-WBProfileLockSeconds 2`) and checks
profiles from the phone: the state names the profiles by name and picture
only; Set PIN in Settings > Profiles (reached with agent presses, and
Down presses where a row is not on screen yet) puts the pad on the
phone, whose digits fill the dots, Delete takes one off, and the PIN typed
twice is set; a switch to a profile without a PIN keeps the phone
connected; one with a PIN puts the TV's pad on the phone with no notice,
a wrong PIN and Cancel switch nothing, the right one switches; Guest
opens; an unknown id is `profile-gone`; after the app was away the locked
profile sends no tabs or page, Back and Home answer `locked`, a wrong PIN
on the phone's lock screen unlocks nothing, and the right one there unlocks
the TV too, once over its locked picker and once with the TV's own pad up
(read from the app's diagnostics log, since a locked session sees no screen):
one PIN, not two (2026-11-15). Last it deletes the test profile
(Edit Profile through the picker's long press, as `press.sh` presses it; the
alert's Delete from the phone's list, `ctl`, as any listed control; the TV
chooses the action, `SystemAlertPress`). The per-session PIN lock adds seven
checks: a new PIN locks the phone's own session, a wrong and the right PIN
on its pad, another session staying locked, and the locked session after
Lock After. 91 checks; on 2026-11-08 they passed in the simulator on
`fix/phone-pin-per-session` (84 on `feat/profiles` merged with main's Open on TV, 82
with the phone's profiles alone, 65 before them, with the
React panel's build), and before it with the transfer
secret (61 with the one-time code, 60 with per-phone credentials, 55
before them, also after the loader replaced the panel's page; on
2026-11-07, with 53 checks, also on the Apple TV).

```bash
# simulator: install the build first
xcrun simctl install <sim-udid> <path/to/Browser.app>
mise run e2e -- --sim <sim-udid>

# Apple TV (the Mac and the TV on the same network)
mise run e2e -- --device <tv-udid> --host <tv-ip>
```

Things that misled checks on 2026-11-07:

- `xcrun simctl launch --terminate-running-process` left the new instance
  in the background, so its server stopped at once. `simctl terminate` and
  then `simctl launch` has the same race, lost now and then: tvOS opens its
  Home screen "for reason: App died" after the old copy ends, and when the
  launch reached tvOS first, the Home screen covered the new copy a second
  or two later (2026-11-14, [`bugs/2026-11-08-e2e-failed-under-load.md`](bugs/2026-11-08-e2e-failed-under-load.md)).
  The scripts relaunch through `scripts/sim/relaunch.mts`, which waits for
  that Home screen request in the simulator's log before it launches. It
  counts only log entries written after the terminate: `log stream`'s
  filter line quotes the request, and until 2026-12-04 that line ended
  the wait at once, so the race came back
  ([`2026-11-16-e2e-quick-agent-access-no-answer.md`](bugs/2026-11-16-e2e-quick-agent-access-no-answer.md)). On the Apple TV,
  `devicectl process launch --terminate-existing` over the app in front did
  the same (tvOS 27.2); the script terminates the running copy by pid first.
  When an agent-access request after the relaunch gets no answer, `e2e.mts`
  prints, once, `NOTE` lines that tell the causes apart: whether the socket
  is still open, what it heard last, the relaunch and the app's log since,
  whether the app has a process, and tvOS's (PineBoard's) lines about the
  app and the Home screen
  ([`2026-11-16-e2e-quick-agent-access-no-answer.md`](bugs/2026-11-16-e2e-quick-agent-access-no-answer.md)).
- The owner's Default Page Zoom of 200% makes `vw` and `vh` twice as
  large, so the test page divides the zoom back out.
- Page Margins moves the page on screen, so a target the pointer reaches
  by fixed moves must be large: the test field fills its quadrant.
- Simulators share the Mac's loopback. Until 2026-11-10 every simulator's
  app listened on 47801 to 47803, so a test app left running in another
  simulator held one: `feat/my-filters`' `e2e-secure` failed its
  secure-transport checks because the add-ons agent's app held the ports.
  Since then each simulator has its own range ([The simulator
  pool](#the-simulator-pool)), and the script still picks the port whose
  WebSocket says hello to its own token and closes its simulator app
  however it ends. `lsof -nP -iTCP:47801-48999 -sTCP:LISTEN` shows who
  holds which. A relaunch can land on another port of the range than the
  first launch; the phones connect to the latest one. Measured on
  2026-11-10: WB-Pool-tv1's app on 47811 (TCP and UDP) and WB-Pool-tv2's
  on 47821 at the same time, and `e2e-secure` in one passed its
  secure-transport checks while the other's app kept its ports.
- That search is a failed pairing on every other app it asks: two e2e runs
  at once locked each other out (2026-11-08, "Refused: locked out after
  failed pairings" in the diagnostics log, then sockets closed with 1006
  or 4401). The `e2e`, `e2e-secure` and `e2e:quick` tasks therefore run
  one at a time under the `remote-e2e` lock. `wb -- launch` and the
  monkey's phone search the same way and take no lock.
- A TV whose display sleeps puts the app in the background, which stops
  the server; wake it (`mise run atv -- steps key:menu`) and relaunch.
- The built-in browser pane of the Claude app cannot open LAN addresses;
  `open "http://<tv-ip>:<port>/#v=2&a=<tv-ip>&w=<port>&s=<code's secret>"`,
  with the port the Phone Remote screen shows, pairs the Mac's default browser (it enrols, and is listed in Settings >
  Phone Remote until removed).

### The loader and the secure transport

`scripts/remote/e2e-secure.mts` (`mise run e2e-secure`) drives the loader
in a WKWebView on the Mac (`scripts/remote/wk-page.swift`, built into
`$WB_WORK_ROOT/remote-e2e`; the WebKit and Network framework Safari uses)
against the app in a simulator:

```bash
# simulator: install the build first
mise run e2e-secure -- --sim <sim-udid>
```

It serves the public copy (`Packages/BrowserCore/Loader/site`) from
`http://localhost:<port>`, which WebKit treats as a secure context as it
would an HTTPS host, and launches the app with a test secret, a code's
secret (`-WBPhoneRemoteCode`), agent access and `-WBRemoteLoaderURL`
naming that page.
The simulator's network is the Mac's, so the page reaches the app's UDP
port on `127.0.0.1`. Its checks: the WebSocket's hello names the secure
transport and two certificate hashes; the public copy opens WebTransport
pinned to the hash, enrols with the code (the TV logs the pairing over the
secure transport) and keeps its own credential instead of the code's
secret, runs the panel, clears the fragment and keeps the pairing; a Menu
press in the panel opens the TV's menu; the profile picture in the
status pill opens Profiles, whose Guest switches the TV (the watcher sees
it) and the default profile back, and a `pin` handed to the page opens
the PIN sheet with four dots and sends one digit per key (the TV's own
states keep that `pin` meanwhile, or the first one after the switch
closed the sheet:
[`2026-12-04-e2e-secure-pin-sheet-closed-by-real-state.md`](bugs/2026-12-04-e2e-secure-pin-sheet-closed-by-real-state.md);
a closing sheet counts as closed: its exit animation may never run in a
window nobody sees), and on Guest an export is refused (`guest-bookmarks`);
Tabs > Library > Favorites adds the page on the TV as a favourite, a
bookmark file handed to Bookmarks' file input goes in three parts without
its 40 KB icon, the TV's preview counts two new, one already there and one
bookmarklet without changing anything, and Add merges it after the other
favourites; Edit, Move Up, Export (the saved file has the new title, the
new order and the bar folder) and Delete after its question each reach
the TV, and nothing the check added is left; `checkEditAddress`
(`e2e-address.mts`, both tiers) finds Type's empty address field naming
the site on the TV, a focus putting the whole address in it selected, an
edited address sent with Open loading in the same tab on the TV, and,
handed a private tab's state (no `page`), the field filling nothing; `checkManage`
(`e2e-profiles.mts`, both tiers) adds a profile with a name, symbol and
colour, renames it, copies the default profile's bookmarks into it with
Merge (read back from a preview the TV makes from it) and deletes it, and
in the PIN profile `checkManagePIN` finds an edit asking for the PIN on the
phone's pad, a wrong PIN changing nothing, the right one saving and a
second edit within the grant asking nothing; the same profile relaunched
with a 5-step pattern (`-WBProfilePIN ULDRU`) has a locked session whose
pad says `pattern` and 5 dots, ignores digits, says a wrong pattern, and
is unlocked by the lock screen's arrows; a sheet opened again in a
window nobody sees can keep its `data-exiting` mark, so these checks press
inside it anyway (`$open`) and wait for the edit sheet's `data-editing`
before typing; `checkSiteCSSRefusal` (`e2e-addons.mts`, both tiers)
saves a site's CSS from the phone, has CSS with `url(` and with `@import`
refused with `site-css-loads` by the TV's answer, reads the saved CSS back
unchanged and removes it; outside the quick tier,
`checkLibrary` (`e2e-library.mts`) makes each of the Library's edits from
the phone and reads it back from the TV (typed addresses, Edit, Move to
Top, Sort A–Z, Select's Remove from Favorites, Make Favorite and Delete,
history search, Delete, Delete All from This Site, Clear the Last Hour,
Website Settings' resets, Delete All, Guest's refusal; 20 checks, and it
puts the bookmarks back); its closed dialogs stay in the page while their
exit animation waits, so it skips elements inside `[data-exiting]`; opened again, it connects with its
credential and is not paired twice; a wrong hash gets no session and the
TV sees no request; a copy on another origin and a wrong secret are
refused, which the app's diagnostics log must say (the loader forgets a
pairing the TV answered with 4401, and says a code it never paired with
is no longer valid); a second page with the used code is told it was
already used (4410); Open on TV on the paired public copy (a key from
`tvRemote.shortcut.add()`, then `location.hash` set as Safari sets it
when the Shortcut runs): the link opens in a new tab and the fragment is
gone, and, in the full tier, a link without the key, with another key,
with an old time or not an address sends nothing, The Tab on Screen loads
it in the tab on screen, Forget Shortcut Keys refuses the old key, and a
link shared while the phone is locked to a profile's PIN waits on the
lock screen and opens once after the PIN is typed, and the locked
session's export answers `locked` with no file;
near the end, in both tiers, a page at the loader's origin runs its
own WebTransport client with the test phone's secret: the right proof gets
a hello, the token alone (what a Home-mode WebSocket shows) gets 4401, and
a right proof over a pinned hash that is not the TV's gets 4409, each in
the TV's log
([`design/2026-11-16-loader-transport-security.md`](design/2026-11-16-loader-transport-security.md));
the Phone Remote screen shows a new code, which the
script reads off a simulator screenshot (agent access opens the screen,
`scripts/remote/qr-read.swift` decodes the QR code); the TV's own copy
enrols over the WebSocket with that code, runs the same panel and says it
is not protected; and the
public copy opens again from its service worker with its server gone.
On the TV's own page it also checks Add to Home Screen (the page gets a
transfer address ready and its own address never changes; the transfer
address holds no credential; opened in a tab it only says "Share → Add to
Home Screen" and pairs nothing; a new WKWebView that reports itself
standalone, `wk-page --standalone`, pairs with it as a phone of its own
with empty storage; the same address later pairs nobody), and the typed
code: a "Not paired" TV page takes the short code (made from the QR code
read off the screen) and shows the number; the TV's question shows the
same one; a paired phone (the watcher) does not list its buttons, its
agent press on Allow is refused and its Select gets `busy`, and the
question stays; the launch's `-WBPhoneRemoteAutoApprove allow,deny`
answers Allow (the page pairs), the same code typed again is used, and
Deny on the next one refuses with "The TV did not allow this phone." A
second connection, the scripts' WebSocket client as the test phone,
watches the TV's state to see each press land. With a page open on the
TV, a drag on the trackpad's scroll strip must send scrolls and no pointer
move, and the same drag on the pad a move (the page's `tvRemote.send` is
wrapped to count them). On the TV's own page, "Not protected" closed with
its ✕ must stay closed after a reload and show again once the TV's This
Network went to Shared and back to Home (agent access presses the two
rows on the Phone Remote screen); the main screen has no Add to Home
Screen chip, and the entry in This phone opens the sheet with the
transfer address. The phone's profiles add five checks (switching, and a
PIN typed from the phone). Check 7 relaunches the app in a test profile
with a PIN (`-WBProfilePIN 1234`): the session starts locked, the panel
opens on its lock screen, the PIN typed there unlocks it and its new tab
opens on the TV. Check 7b gives the default profile a PIN, opens a test
profile and deletes it from the panel: the phone locks and the TV shows
the locked picker on the default profile's card
([`2026-11-10-delete-active-opens-default-without-pin.md`](bugs/2026-11-10-delete-active-opens-default-without-pin.md)).
The UI tests' profiles and these checks' can fill the TV's five, and a
launch naming a new test profile then opens another one: `makeRoom`
(`e2e-profiles.mts`) deletes test profiles without a PIN first.
49 checks; on 2026-11-08 they passed in the simulator on
`fix/phone-pin-per-session`, run under `devlock run remote-e2e`: another
simulator's run probing the same loopback ports had locked the address out
once (43 before check 7, on `feat/profiles` merged with main; one run under a
concurrent Release build failed the wrong-hash check once, "no token in
time", and passed when run again). On 2026-11-10, on `feat/phone-library`
with the Library's 20 checks, all 89 passed in the tvOS 27.2 simulator.

Two things the tester does that a phone does not need: it tells the page
it is visible (a window nobody sees is hidden, and the loader does not
connect from a hidden page), and each page gets a new storage, so every
step starts unpaired.

**What e2e-secure leaves behind.** Checks 7 and 7b give profiles PINs, and the
run makes test profiles (`Test e2e5ec00`, `Test e2eb4c00`, `Test e2ede1e0`, and
`E2E <n>` from `checkManage`). However the run ends (checks passed or
failed, an exception, Ctrl-C or a terminate), its exit handler runs
`scripts/remote/e2e-secure-cleanup.mts --sim <sim-udid>` in a process of its
own: it launches the app in the default profile with `-WBProfilePIN none`
and deletes those test profiles from the phone's side, and prints one
`CLEANUP` line. After a kill that never reached the handler, run it by hand,
or just run e2e-secure again: its first check, "the default profile has no PIN
to start with", clears a leftover PIN the same way and prints a `NOTE` line
saying so. A deleted profile stays under Recently Deleted (the phone has no
Delete Now; the app drops old entries when it needs room, and releasing a pool
simulator resets it all).
Cause and history: `docs/bugs/2026-11-15-e2e-secure-leaves-profile-pin.md`.

**The tabs a run leaves open.** Runs left tabs open, and the next run in that
simulator started with more: in one simulator over a day the full runs went
from 8 to 14 to 17 tabs, and All Tabs' held-menu check failed past 12
(`docs/bugs/2026-11-14-held-menu-rows-missing.md`). What they left:

- e2e.mts's own test page, in every run. The run closed it at the end of its
  first part, then relaunched the app for agent access before the store wrote
  the session (two seconds after a change), so the tab came back. e2e.mts now
  waits 3 s after the close, as e2e-secure's backup check does before a
  relaunch.
- The held-menu check's new tab, whenever that check failed: its close is the
  press it checks.
- e2e-secure's tab for The Tab on Screen (`?base`), which no full run closed.

Each script now also notes the default profile's tabs when it starts, and its
exit handler closes every tab that was not there then, through the same
cleanup (`--keep-tabs <ids>`, `scripts/remote/e2e-tabs.mts`), with a line such
as `CLEANUP  closed 1 tab the run left open: <its address>`, and waits for the
session to be written. e2e-secure runs the cleanup at every exit; e2e.mts only
when the TV still lists a tab it did not start with, since the cleanup
relaunches the app. Both are simulator only; on the Apple TV e2e.mts prints a
`NOTE` with the count instead. The held-menu check opens tabs up to 20 itself,
so its result no longer depends on what earlier runs left, and closes them
again.

A Cloudflare quick tunnel (`cloudflared tunnel --url http://127.0.0.1:<port>`)
gives the same page an HTTPS address an iPhone can open; launch the app
with `-WBRemoteLoaderURL https://<name>.trycloudflare.com/` for that. Not
checked on the Apple TV or an iPhone yet.

`mise run vectors` (`scripts/remote/vectors.mts`) prints the interop vectors
the Swift tests hold, from the vendored `nacl.js`; its output is
`Packages/BrowserCore/Tests/BrowserRemoteTests/Resources/interop-vectors.json`
byte for byte.

### Refusal checks

A check that waits for something to happen fails late on a busy Mac,
which is safe. A check that waits a fixed time for something not to happen
passes when the thing happens after it looked
([`2026-11-21-e2e-refusal-checks-pass-under-load.md`](bugs/2026-11-21-e2e-refusal-checks-pass-under-load.md)).
So a refusal is proven, in this order of preference:

1. **The TV's answer**: a notice (`dimmed`, `locked`, `busy`,
   `screen-changed`), a close code, an HTTP status.
2. **Its log**, in a simulator: `RemoteServer` writes `Refused: <reason>`
   where it turns a message away (`refusedInLog` in `e2e.mts`, `logged` in
   `e2e-secure.mts`).
3. **A barrier**: a later message on the same connection whose effect the
   check waits for, then a look. The TV keeps one connection's order: the
   server reads a socket's frames in order on its serial queue, the main
   thread gets the commands in that order, and every message to a phone
   goes out through the same queue in the order the main thread made it.
   The test page counts its clicks (`A 1 #3`), so a replay that was
   accepted shows in the count after the next click. Other connections
   have no order with this one.
4. **A fixed wait**, only where none of these exists (a second connection,
   a handshake WebKit leaves pending), through `fixedWait`
   (`scripts/remote/channel.mts`), so the line says `a fixed wait of N s:
   <why>`.

`mise run lint` (`lint:refusals`, `scripts/lint/refusal-checks.py`) fails
on a bare `sleep` right before a `check(` in `scripts/remote/e2e*.mts`, and
on `(await x) === null` inside one. The bug file lists every refusal check
and how it is proven.

### Two tiers, and how long the checks take

Each check prints its time since the one before (`PASS  +1.4s  …`), and a
run ends with a table per phase and its slowest checks
(`scripts/remote/timing.mts`), so a slow run says where the time went.

- **Quick:** `mise run e2e:quick -- --sim <sim-udid>` runs
  `e2e.mts --quick` and `e2e-secure.mts --quick`: the refusals, enrolment,
  the pointer, typing, tabs, Now Playing, the Page tab, agent access and the
  private tab, and in the WKWebView the secure transport, the refusals of a
  wrong hash, origin, secret and used code, and the TV's own copy. Each
  script prints `QUICK` and what it skipped. For everyday use after a
  change to the remote.
- **Full:** `mise run e2e` and `mise run e2e-secure`, before a merge of
  anything that touches the remote, the panel, the loader or profiles.

Measured on 2026-11-08 in one simulator (Apple TV 4K (2nd generation),
tvOS 27.2, Release), on a Mac shared with other agents (load average 7 to
25 during the runs):

| Run | Before | After |
| --- | ---: | ---: |
| `e2e` | 126 s, 84 checks | 93 s, 91 checks (profiles 44 s) |
| `e2e-secure` | 91 s, 43 checks | 59 s, 49 checks |
| `e2e:quick` | none | 59 s for both (53 and 32 checks) |
| `FocusTransitions/testRemoveOnePairedPhone` | about 150 s (77 s of it the rotation and grace) | 116 s at `-WBTestTimeScale 0.5` |

The checks added between the two columns (the phone's per-session PIN
lock) came with main; the "before" runs had the same build otherwise. The
UI test's "before" is its own waits added up, not a measured run.

What made them faster, so the next check does not bring it back:

- Wait for what the check expects, not for a guess: `phone.until` on the
  state, `page.until` in the WKWebView, the diagnostics log, or `ui`. A
  check that something does not happen proves it too
  ([Refusal checks](#refusal-checks)).
- Agent presses send `settle: 0` and read the screen with `ui` until the
  expected screen is there (`act` in the scripts); the default answer
  waits 1.5 s.
- Long timers run at a test launch's `-WBTestTimeScale`. A check that
  reads a code off the screen and uses it needs the code to outlive that
  (at 0.25 it still rotates only every 15 s). `e2e-secure` launches at 0.5,
  so its auto-answers come after 2.5 s; `e2e` needs none (Lock After has
  its own `-WBProfileLockSeconds`).
- One launch per set of arguments; a relaunch only where a check needs
  other arguments (agent access, the test profile, the PIN profile).
- The test clip is rendered once into `$WB_WORK_ROOT/remote-e2e`.

What is still slow, and why: `e2e`'s buttons and screen list (about 16 s)
wait on the app's own screen list, which refreshes 0.6 s after a button and
reaches the phone with the next state; the profile checks press the
picker's long press and the delete alert through `press.sh` with short pauses,
because the simulator drops presses that come too fast. In `e2e-secure`,
the wrong certificate hash keeps a fixed 8 s: WebKit leaves that
handshake pending, with no failure to wait for. The reopened page of check
1 leaves one session the TV ends 10 s later ("no token in time"), so that
check runs after check 5, where the line cannot fall inside its 8 s.

### One group alone

To repeat one of `e2e-secure`'s checks, for a flaky one or a change it
covers, run only its group:

```bash
mise run e2e-secure -- --sim <sim-udid> --only "profiles on the phone"
```

`--only` takes words of a group's name, in any case: the groups run over
the secure transport after the pairing (`profiles on the phone`,
`managing profiles`, `bookmarks`, `the address from the phone`,
`site CSS that loads an address`, `the Library`, `Settings on the phone`,
`Add-ons on the phone`, `My Filters on the phone`,
`subtitles from the phone`, `Send to Phone and Diagnostics`, `Open on TV`).
The launch and the pairing's checks still run, since every group needs
them; every group whose name lacks the words, and everything after the
groups (the refusals, the TV's own copy, the typed code, backup and
restore, the PIN lock, offline), is skipped. A run whose words match no
group fails. With `--quick` it picks among the quick tier's groups only.
A run of the profiles group alone took 21 s on 2026-12-05, 6 s of it the
group itself.
