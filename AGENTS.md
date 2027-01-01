# Agent rules

Rules for any AI assistant (and any person) changing this repository. Codex
and similar tools read this file; `CLAUDE.md` imports it, so there is one
source. Human-facing setup is in [`CONTRIBUTING.md`](CONTRIBUTING.md).

## Read first

1. [`README.md`](README.md): what the app is and how to build it.
2. [`docs/ROADMAP.md`](docs/ROADMAP.md): Next, and "Before the repository
   goes public". The roadmap is the plan: change it before changing the code
   it describes.
3. The open bugs: `mise run bugs -- --open` (one file per bug in
   `docs/bugs/`; [`docs/BUGS.md`](docs/BUGS.md) says how they are kept).
   Open bugs come before new features.
4. The topic doc for the task: [`engine.md`](docs/engine.md) (WebKit,
   blocking, video, userscripts), [`privacy.md`](docs/privacy.md),
   [`storage.md`](docs/storage.md), [`remote.md`](docs/remote.md) (phone
   remote), [`remote-controls.md`](docs/remote-controls.md) (every Siri
   Remote input), [`testing.md`](docs/testing.md) (commands, device,
   simulator, diagnosing a site), [`crash-audit.md`](docs/crash-audit.md),
   [`localization.md`](docs/localization.md) (translations, languages).

## Toolchain

Xcode is pinned in `.xcode-version`; everything else in `mise.toml` (Bun, uv)
and `.python-version`. Once per checkout: `mise trust && mise install`,
and in a new worktree `mise run setup` (the block lists and PDF.js, which
git ignores).
Once per clone: the String Catalog merge driver
([`testing.md`](docs/testing.md#string-catalog-merges)).
`mise tasks` lists the commands; the common ones:

- `mise run lint`: swift-format, the concurrency lint, `bun check` and the
  docs lint (`lint:docs`).
- `mise run bugs [-- --open]`, `mise run roadmap [-- done|candidates]`: the
  bugs, and the finished roadmap items and candidates, one file each.
- `mise run test`: every package test, under the `native-tests` lock;
  `mise run test:only -- <Suite>` runs only the matching ones.
- `mise run build:sim -- <udid>`: the Debug build for one simulator.
- `mise run ui:only -- --sim <udid> <Class>[/<test>]`: only those UI tests,
  without building again unless asked (`--build`).
- `mise run sim -- claim tv|ios "<reason>"`, `release <udid>`, `status`: the
  simulator pool.
- `mise run full-check`: the milestone check, everything but the TV
  ([Iterating](#iterating)).
- `mise run fresh-clone-check`: a new clone, with devlock hidden, installs,
  lints, tests and builds ([`testing.md`](docs/testing.md#the-fresh-clone-check)).
- `mise run gate -- <branch> [--install] [--e2e] [--ui-smoke]`: the only
  way a branch reaches main; merges, then lints, builds and tests before it
  pushes (`--e2e`: also the phone remote's quick tier, for remote and
  profile work; `--ui-smoke`: a few UI tests, for page-world scripts,
  windows and the video shim).
- `mise run prune-builds [-- --yes]`: lists (deletes) build output of
  worktrees that are gone; run it after removing a worktree.
- `mise run wb -- …`: agent access (read the screen, press, move, click).
- `mise run e2e:quick -- --sim <udid>` (about a minute) for everyday checks
  of the phone remote; `mise run e2e` and `mise run e2e-secure` in full
  before merging remote work.
- `mise run tv-check`: the checks on a real Apple TV that nobody uses, by
  script ([`testing.md`](docs/testing.md#the-apple-tv-check)).
- `mise run test-server`, `mise run monkey`, `mise run atv`.
- `scripts/xcodebuild.sh <xcodebuild arguments>` in place of `xcodebuild`:
  the same build with the compile cache all worktrees share
  ([`testing.md`](docs/testing.md#compile-cache)).

Run scripts through `mise run` or `mise exec`, not a bare `bun`: another Bun
earlier on `PATH` would win. The scripts are TypeScript (`.mts`) with no
runtime dependencies; the packages are type declarations for `bun check`
and Google's DESIGN.md linter. Details: [`docs/testing.md`](docs/testing.md#toolchain).

## Iterating

Run only what your change touches while you work. Everything runs at the
merge gate and in the milestone check. Commands and timings:
[`testing.md`](docs/testing.md#iterating-on-a-change).

- **Build Debug for your one simulator:** `mise run build:sim -- <udid>`
  (one architecture, through the shared compile cache). Never Release or
  `generic/platform=…` unless the build goes onto the TV.
- **Test only the change:** `mise run test:only -- <Suite>` for the package;
  `mise run ui:only -- --sim <udid> <Class>/<test>` for UI tests;
  `mise run e2e:quick -- --sim <udid>` only when the phone remote, its panel,
  the loader or profiles changed.
- **A new setting, stored key or Settings row** also runs
  `mise run test:only -- SettingsCatalog`: it belongs to no feature, and two
  branches reached the merge gate without it on 2026-12-05.
- **Hand-back bar:** `mise run lint`, the change's own tests and a Debug
  simulator build pass. The hand-back names the tests that ran.
- **Not per branch:** `mise run test`, every UI test class, and the full
  `e2e` and `e2e-secure`. The merge gate runs every package test (and
  `--e2e` the quick tier); `mise run full-check` runs the rest at the end of
  a batch of work and before the repository goes public. A branch that
  touches the remote, the panel, the loader or profiles still runs `e2e` and
  `e2e-secure` in full before it is merged.

## How to work

- **Compare the alternatives before choosing** (owner, 2026-11-16). Before
  you adopt a library, an engine, a protocol or an approach, list the other
  ways: other projects, what other browsers do, the platform's own answer.
  Compare them on the same criteria (quality, speed and memory on the TV,
  security, licence, size, maintenance), measure the ones that can run, and
  write it in `docs/research/` or the design note with a recommendation and
  a runner-up. When two are close, the owner decides. A brief that names a
  tool is no exception: Dark Pages had been aimed at Dark Reader only
  because the extension host was tested with it.
- **Fix the class, not only the bug.** With each fix, add what would have
  caught it: a test, a lint rule, a check in a script.
- **A bug gets a test that reproduces it before its fix**, and its own file,
  `docs/bugs/YYYY-MM-DD-<slug>.md`, with a `Status:` line, the cause and the
  fixing commit ([`docs/BUGS.md`](docs/BUGS.md)). Never add a bug to
  `docs/BUGS.md` itself; `lint:docs` fails on it.
- **Tests say why.** A test that cannot fail when the behaviour it protects
  changes is wrong.
- **Logic lives in `Packages/BrowserCore`** with Swift Testing; the app target
  stays a thin layer over it.
- **The app is unreleased:** breaking changes are fine; no compatibility
  shims. A change to a stored format (a suite's keys, a list's rows, a
  backup file, an iCloud value, the PIN record) decides on purpose to
  migrate or drop the old data and adds a step for it, with its tests
  ([`storage.md`](docs/storage.md#migrations)). A new optional field needs
  none.
- **Swift 6, main-actor default isolation.** A closure a system framework
  calls on its own queue must be made in a `nonisolated` function, or the
  runtime traps (`docs/crash-audit.md`). Every `requestFocusUpdate(to:)` goes
  through `BrowserViewController.requestFocus(into:)`. Both are enforced by
  `scripts/lint/concurrency-callbacks.py`.
- **Report honestly.** "Done" means built, tested and, where it matters,
  seen working. Say what was skipped or not verified.

## Privacy rules

- **Private tabs leave nothing behind:** no UserDefaults, store or log entry
  naming the site. Per-site choices made in a private tab live in
  `PrivateSession` (memory only) and end with the last private tab.
- **The diagnostics log never records a private tab's address**
  (`DiagnosticsLog.page`).
- **No obscure third-party site names** in code, docs, tests, fixtures or
  commit messages. Use reserved `.example` hosts and plain descriptions ("the
  film site", "source A"). Well-known sites (YouTube, Netflix, BBC,
  Wikipedia…) are fine.
- **No personal data:** no person's name, home or volume paths, device names,
  device IDs or LAN addresses. Use placeholders such as `<apple-tv-udid>`.

## Devices and shared machines

- **The Apple TV belongs to someone.** Test in a private tab unless the check
  needs a normal one. Never close or change their tabs or settings; put back
  any setting a test changed; remove what a test left on the start page.
- **Locks go through `scripts/lock.sh run <name> "<reason>" <ttl> -- <cmd>`**,
  never a bare `devlock run` (`lint:devlock`). On a machine with devlock,
  such as the owner's Mac, it is `devlock run` and waits for the lock;
  without devlock it runs the command with no lock
  ([`testing.md`](docs/testing.md#locks)).
- **One user of the TV at a time.** On a machine with devlock, every TV
  step runs inside `scripts/lock.sh run appletv "<reason>" <ttl> -- <cmd>`
  (it waits for the device); a bare `devlock acquire` whose result is not
  checked once let a test run while the owner was using the TV.
- **When the owner holds the TV** (lock reason "owner is using the TV"),
  never release or force their lock yourself: run
  `DEVLOCK_TOKEN=<yours> mise run owner-hold -- claim "<reason>"`. It hands
  you the lock only once the owner has done nothing for 3 minutes, and
  otherwise says how long ago they were active. See
  [`testing.md`](docs/testing.md#sharing-the-tv-with-the-owner).
- **Don't restart the app while someone is using it.** A branch build stays
  on the TV only while you test it. If the build you found was left there to
  be tried, put it back (or merge it first) instead of installing main.
  `scripts/device/install.sh` refuses a checkout behind `origin/main`.
- **Simulators come from the pool**
  ([`testing.md`](docs/testing.md#the-simulator-pool)):
  `DEVLOCK_TOKEN=<your-task> mise run sim -- claim tv "<reason>"` prints the
  UDID; `mise run sim -- release <udid>` when done. Use only the simulator
  you claimed; never touch another one, claimed or not. Create one of your
  own only when the pool has no such device, and delete it when done. The
  pool needs devlock; without it, pass your own simulator's UDID to
  `build:sim` and `ui:only`.
- **Native tests:** only under the `native-tests` lock (`mise run test`,
  `test:only` and `ui:only` take it). With devlock it holds runs to the
  machine's limit (`devlock limit`, set by the owner).
  After a run that timed out, kill the test host (`pkill -x xctest`); a hang
  is a finding, not a reason to rerun.

## Dependencies and third-party code

- **New releases wait seven days** before a version is pinned or resolved.
- **Read third-party code before it comes in.** Vendored code stays byte for
  byte, with any local change listed in its `Vendor/*/README.md`.
- **Record provenance:** code taken or adapted from another project names its
  source in the file header and in [`docs/SOURCES.md`](docs/SOURCES.md), and
  its licence must allow it.

## Commits and history

- **Conventional Commits with a scope** naming the area: `feat(video): …`,
  `fix(focus): …`, `docs(roadmap): …`. Imperative, lowercase, no trailing
  period, header at most 72 characters. The body says why.
- **AI attribution:** an AI-authored commit carries a `Co-Authored-By:`
  trailer naming the actual model.
- **Merges are real merge commits** (`git merge --no-ff`). Never squash or
  rebase-merge.
- **Never force-push** without the owner's explicit approval. A history
  rewrite uses `git filter-repo --refs <base>..main`, limited to the commits
  that need it, so the upstream Webby commits keep their IDs and signatures.

## Docs

- Plain English, specific, short sentences. No marketing tone.
- Done work gets its own file, `docs/roadmap/done/YYYY-MM-DD-<slug>.md`,
  with its commits; nothing is added to the roadmap's Done section. A
  comparison candidate is `docs/roadmap/candidates/cNN-<slug>.md`.
- A doc names commands exactly as they run. `lint:doc-refs` checks the
  tasks, paths and linked headings in the README, this file,
  `CONTRIBUTING.md` and `docs/install-with-an-agent.md`.
