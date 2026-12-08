# Dependencies, checked on 2026-12-08

Date: 2026-12-08, 05:52 to 06:40 UTC, on main at `790bb979`. Question from
the owner: are all dependencies up to date?

Answer: most are. Three updates pass the seven-day rule today and are worth
taking: Dependabot's PR #8 (jdx/mise-action 5.4.0), uv, and autoconsent.
A fourth, swift-psl, can come along when someone next moves the Swift pins.
uv 0.13.6 carries one low advisory (GHSA-vjvj-3m3f-fgmm, fixed in 0.13.10).
The other open advisory, in zod under the DESIGN.md linter, never sees input
we did not write, and its fix is out of reach. Nothing shipped in the app
has a published advisory.

Nothing was built, installed or run from any package. Versions and dates
came from each registry; code was read from shallow clones and npm tarballs
in a downloads folder outside the repository, each tarball checked against
the registry's integrity hash. The browser repositories in
[`SOURCES.md`](../SOURCES.md#watching-for-new-commits) are another check's
job today.

## Summary

| What | Verdict |
| --- | --- |
| PR #8, jdx/mise-action 5.3.0 to 5.4.0 | **Merge** (through `mise run gate`). Released 2026-11-28, read below |
| uv 0.13.6 | **Take 0.13.12 after 2026-12-08 22:26 UTC**, as the roadmap planned. 0.13.10, the first with the advisory fix, passed on 2026-12-01 if you want it sooner |
| autoconsent 18.13.0 | **Taken: 18.15.0 in `13a0eb25`** (read below). A release comes out daily; 18.16.0 passes at 2026-12-09 00:17 UTC but nobody has read it |
| swift-psl 1.1.209 | **Taken: 1.1.212 in `7e5704cc`**: three list updates, data only |
| React Aria (four packages in the phone panel) | Take after 2026-12-09 17:20 UTC |
| cryptography 51.0.1, idna 3.21 (TV scripts' lock) | Take after 2026-12-11 04:08 UTC |
| ClearURLs rules | Take `c10b137` after 2026-12-14 19:51 UTC: one LinkedIn exception |
| mise in CI, 2026.11.14 | **Take 2026.11.16**: code read after the check (below) |
| Everything else | Current, or held on purpose (below) |

Two corrections to the 2026-12-04 note
([`2026-12-04-tracked-sources.md`](2026-12-04-tracked-sources.md)):

- **Scriptlets:** main ships 2.6.0 since that day
  ([audit](../audits/2026-12-04-scriptlets-2.6.0.md)). 2.6.0 is still the
  newest.
- **PunycodeSwift:** main still names `gumob/PunycodeSwift`, on purpose.
  `9cc25ddc` put it back, because swift-psl names that address and SwiftPM
  keeps one address per package, so every Xcode build rewrote it.
  `lint:package-urls` holds the three resolved files to the manifests.
  `gumob` is still an organization with no public repositories, and the old
  address still redirects to `futamura` (`810da54`, 5.0.0). The pin stays at
  3.0.0 (`30a462b`) until swift-psl moves; swift-psl 1.1.217 and
  SafariConverterLib's master both still ask for exactly 3.0.0.

## Every dependency

"Passes" means the newest release is at least seven days old at 06:00 UTC
on 2026-12-08. A newer release that does not pass is named with the time it
does.

### Toolchain and CI

| Dependency | Pinned in | Pinned | Newest (released) | Passes | Recommendation |
| --- | --- | --- | --- | --- | --- |
| Xcode, tvOS SDK | `.xcode-version` | 27.2 | 27.2 (2026-10-29); 27.3 RC (2026-12-07) | yes | Current. Wait for 27.3's release, then seven days |
| Python | `.python-version` | 3.14.10 | 3.14.10 (2026-10-25) | yes | Current |
| Bun | `mise.toml` | 1.4.5 | 1.4.5 (2026-11-19) | yes | Current. Its four advisories of Oct and Nov are fixed in 1.4.4 and 1.4.5 |
| uv | `mise.toml` | 0.13.6 | 0.13.13 (2026-12-04) | 0.13.10 yes, 0.13.12 at 22:26 UTC today | Take 0.13.12 tonight; 0.13.13 passes 2026-12-11 |
| mise (CI) | `ci.yml` | 2026.11.14 | 2026.12.5 (2026-12-07) | 2026.11.16 yes | Take 2026.11.16 (code read, below). 2026.12.5 passes 2026-12-14 |
| actions/checkout | `ci.yml` | 7.0.1 | 7.0.1 (2026-07-20) | yes | Current |
| actions/cache | `ci.yml` | 6.1.0 | 6.1.0 (2026-06-26) | yes | Current |
| jdx/mise-action | `ci.yml` | 5.3.0 | 5.6.0 (2026-12-07) | 5.4.0 yes, 5.5.0 at 18:24 UTC today | Merge PR #8 (5.4.0). 5.5.0 adds a `min_version` input, 5.6.0 a `cache_tasks` input; we use neither |
| googleapis/release-please-action | `release-please.yml` | 5.0.0 | 5.0.0 (2026-04-22) | yes | Current |

### Swift packages

| Dependency | Pinned | Newest (released) | Passes | Recommendation |
| --- | --- | --- | --- | --- |
| swift-psl | 1.1.209 | 1.1.217 (2026-12-08) | 1.1.212 yes | Taken: 1.1.212 in `7e5704cc` (below) |
| PunycodeSwift (`gumob` address, published as `futamura`) | 3.0.0 | 5.0.0 (2026-11-23) | yes | Hold: swift-psl pins exactly 3.0.0 ([audit](../audits/2026-12-04-punycodeswift-5.0.0.md)) |

### Vendored and fetched code

| Dependency | Pinned | Newest (released) | Passes | Recommendation |
| --- | --- | --- | --- | --- |
| SafariConverterLib | 4.3.2 | 4.3.2 (2026-11-19) | yes | Current |
| @adguard/scriptlets | 2.6.0 | 2.6.0 (2026-11-13) | yes | Current |
| @adguard/extended-css | 2.3.0 | 2.3.0 (2026-10-15) | yes | Current |
| @duckduckgo/autoconsent | 18.13.0 | 18.20.0 (2026-12-08) | 18.15.0 yes | Taken: 18.15.0 in `13a0eb25` (below) |
| @mozilla/readability | 0.6.0 | 0.6.0 (2025-03-03) | yes | Current |
| PopupBlocker userscript | 2.5.117 | 2.5.117 (2026-07-06) | yes | Current |
| AdGuard Extra (fetched on install) | 1.1.41 reviewed | 1.1.41 (Last-Modified 2026-11-19) | yes | Current |
| tweetnacl-js | 1.0.3 | 1.0.3 (2020-02-10) | yes | Current |
| ClearURLs rules | `7c30a16` | `c10b137` (2026-12-07) | 2026-12-14 | Take after it passes, with the next list refresh. The one change exempts LinkedIn's job-search request from its cleaning |
| pdfjs-dist | 6.5.438 | 6.5.438 (2026-11-01) | yes | Current. Dependabot watches it |

### npm packages of the scripts and the phone panel

| Dependency | Folder | Pinned | Newest (released) | Passes | Recommendation |
| --- | --- | --- | --- | --- | --- |
| react, react-dom | panel | 19.3.1 | 19.3.1 (2026-10-14) | yes | Current. React's three advisories since July are in `react-server-dom-*`, which we do not use |
| react-aria-components | panel | 1.22.1 | 1.23.0 (2026-12-02) | 2026-12-09 17:17 UTC | Take after, with `react-aria` 3.54.0, `react-stately` 3.52.0, `@react-types/shared` 3.37.1 and `@internationalized/number` 3.6.10 from the same release |
| lucide-react | panel | 1.82.0 | 1.88.0 (2026-12-05) | 1.84.0 yes | Skip: 1.84.0 adds icons and redraws four we do not use (below) |
| @types/react | panel | 19.3.3 | 19.3.3 | yes | Current |
| @types/react-dom | panel | 19.3.0 | 19.3.0 | yes | Current |
| @google/design.md | scripts | 0.4.0 | 0.4.0 (2026-07-27) | yes | Current |
| @types/bun, bun-types | scripts | 1.4.5 | 1.4.5 | yes | Current, matching Bun |
| @types/node | scripts | 26.6.11 | 26.6.11 (2026-11-26) | yes | Current |
| undici-types | scripts | 8.9.0 | 8.14.1 (2026-12-04) | 8.14.0 yes | Skip: `@types/node` 26.6.11 asks for `~8.9.0`, so it moves with `@types/node` |

Behind in the lock files only, all for tooling:

- `scripts/bun.lock`: `zod` 3.25.76 (advisory below), and `@types/estree`,
  `citty`, `format`, `mdast-util-mdx-jsx`, `mdast-util-to-markdown`,
  `stringify-entities`, all under `@google/design.md`. Skip: they move when
  the linter does, and none has an advisory.
- `Packages/BrowserCore/PhonePanel/bun.lock`: `@swc/helpers` 0.5.24 and
  `csstype` 3.2.4. Take them with the React Aria update.
- `Vendor/pdfjs/bun.lock`: `@napi-rs/canvas` 1.1.0, 1.2.1 out. Skip:
  `bunfig.toml` turns optional packages off, so it never installs.

### The TV scripts' Python packages

`scripts/touch/atv.py.lock` (with its two links) locks 31 packages. pyatv
0.18.0 is still the newest. Two are behind, and neither passes yet:
`cryptography` 50.0.2 (51.0.1, 2026-12-04) and `idna` 3.20 (3.21,
2026-12-04). Both pass on 2026-12-11. srptools stays below 2: pyatv has
not released the fix for #2934
([audit](../audits/2026-12-05-tv-script-deps.md)). OSV lists no advisory for
any of the 31 locked versions.

## Advisories

Checked in OSV for every npm, PyPI, Swift and Actions pin, and in each
GitHub repository's own advisories for everything released there (OSV had
none of uv's, mise's or Bun's).

- **uv 0.13.6: GHSA-vjvj-3m3f-fgmm**, low (2026-11-24). A ZIP whose data
  descriptor and central directory give different sizes installs different
  files under uv than under pip. It needs an attacker's package; ours come
  from PyPI as wheels only (`no-build = true`), pinned by hash in the lock.
  Fixed in 0.13.10.
- **zod 3.25.76: GHSA-mrhx-c7xc-m3w5**, high (2026-10-01). Memory
  exhaustion while validating a large array against a schema with no
  length limit. zod comes in only under `@google/design.md`, which
  validates our own `DESIGN.md` in `lint:design`. Not reachable. It cannot
  move either: the fix is zod 4.6.6, and every release of `@google/design.md`
  asks for `zod ^3.24.0`.
- **mise:** thirteen advisories since June; the latest fix is in 2026.10.14.
  CI's 2026.11.14 and the Mac's 2026.10.24 are past all of them.
- **PDF.js** GHSA-hq66-cqwq-w95j and **Bun's** four advisories cover
  versions older than ours.

## Updates I recommend

### PR #8: jdx/mise-action 5.3.0 to 5.4.0: merge

The PR changes one line in `ci.yml`: the action's SHA, `924e7c5` to
`3277a0f`, with its tag comment. `3277a0f` is the `v5.4.0` tag, a commit GitHub
verifies as signed, released 2026-11-28, ten days ago. Upstream's own checks on the tag,
`Check dist/` (the committed bundle rebuilt and compared) among them,
passed.

What I read, between shallow clones of both tags:

- **Source, every line** (`action.yml`, `package.json`, `src/index.ts`, and
  the new `src/data-dir.ts` and `src/mise-path.ts`). Two changes:
  - The action now runs mise by the absolute path of the binary it
    downloaded and verified, never by a `PATH` lookup, and adds that
    binary's folder to `PATH` after the shims folder, so `mise` in later
    steps is the verified one. Before, a `mise` in the shims folder, which
    the cache can restore, could run in its place. This is a security fix
    for us, though our cache holds only mise's own data.
  - On GitHub's Windows runners the data folder moves to the workspace
    drive. Our job runs on macOS, where `workspaceDataDir` returns nothing.
- **The bundle (`dist/index.js`)**, through the source maps' sources:
  no new address, no new `process.env` read, no new input, no new
  `require`. Changed third-party modules:
  - `@sigstore/core`: an Ed25519 point check (small-order, non-canonical
    and off-curve keys and signatures refused) and an explicit `sha256`
    default in `verify`; `@sigstore/verify` hands Ed25519 the whole
    message. Read in full.
  - `tuf-js`: the temporary download file now uses `Symbol.asyncDispose`
    for clean-up; same length check, same handler. Read in full.
  - `brace-expansion`: a default export added. Read.
  - `@tufjs/models` now carries its own newer `minimatch`, rewritten on
    `@isaacs/nonrecursive-glob-match` against backtracking patterns
    (about 3,000 lines with the matcher). Searched, not read line by line: it requires only
    its own files and `brace-expansion`, reads one variable
    (`__MINIMATCH_TESTING_PLATFORM__`, read before too), and has no file,
    network, child process or `eval`.
- The rest of the diff is upstream's CI, Renovate, lock files and changelog.

Not done: rebuilding the bundle from the tag, as the 5.3.0 audit did in a
container ([`2026-12-04-mise-action-5.3.0.md`](../audits/2026-12-04-mise-action-5.3.0.md));
the brief for this check ruled out running third-party code, and upstream's
`Check dist/` job does the same comparison. `zizmor` was not run on the
branch: the change keeps a full SHA with its tag comment, the shape
`zizmor`'s pinning rule wants.

Risk: low. The action now fails with "mise has not been set up yet" if a
code path skips `setupMise`; every `return` in `setupMise` sits inside a
callback, so its last line always records the path.

### uv 0.13.6 to 0.13.12

0.13.12 passes at 22:26 UTC today. Read: the release notes of 0.13.7 to
0.13.12 and the fix for the advisory
([astral-sh/uv#23332](https://github.com/astral-sh/uv/pull/23332),
`crates/uv-extract/src/stream.rs`). The fix keeps the data descriptor's
compressed size and compares it with the central directory's for every
entry, where 0.13.9 skipped the comparison for entries with a descriptor.
The rest of 0.13.6 to 0.13.12 is 227 commits of Rust, read through the
release notes only. Changes that touch our use (`uv run --locked --script`
for the TV scripts, `exclude-newer = "7 days"`, `no-build`):

- 0.13.8 honours per-index `exclude-newer-package` cutoffs and makes
  plaintext credential files owner-only.
- 0.13.10 checks that the lock's dependency requirements match the locked
  versions, and explains why `--locked` refused a lock. A lock that 0.13.6
  accepted could now fail `--locked`; run `mise run atv:deps-check` and
  `uv lock --script scripts/touch/atv.py --check` after the move.
- 0.13.10 updates the bundled root certificates; 0.13.10 and 0.13.12
  update the managed CPython builds, which `UV_PYTHON_DOWNLOADS=never`
  keeps us from using.

### autoconsent 18.13.0 to 18.15.0

Both tarballs matched the registry's `dist.integrity`, and 18.13.0's two
files match the SHA-256s in
[`Autoconsent/README.md`](../../Browser/Resources/Autoconsent/README.md).
In 18.15.0, `autoconsent.playwright.js` is
`e23ec066213c499f340a764885636e7d247039b9ca60e9a65f69b298f844442f` and
`compact-rules.json` is
`9eb6cf62e4a1422021b5c380a90552280e197148e26d621c63445f0245a625fe`; the
licence did not change. Neither version has install scripts or
dependencies.

The bundle diff is 40 lines, all read:

- One page-world snippet removed (a news site's check) and one added (a
  travel site's check, which parses its consent cookie and catches its own
  errors).
- Heuristic text patterns for Chinese, and a wider Danish pattern
  (`(?:\S+ ){0,2}?\S*cookies`, bounded, so no runaway backtracking).
- One consent platform's `detectPopup` asks for the page API once more
  when the box is visible before the API is ready.

Nothing touches the `prehide` style elements, the one local change
(`Autoconsent/README.md`), so it applies as before. The rule file keeps
format `v: 1`, eleven fields per rule and the same five index keys; it
grows from 1,606 to 1,748 rules. I did not read the rules one by one: they
name steps and snippet names that the bundle runs, and carry no code. The
port of `filterCompactRules` (`CookieBannerRules`) needs nothing new.

Steps: those in `Autoconsent/README.md`, then the `CookieBannerRules` tests.

### swift-psl 1.1.209 to 1.1.212

Three commits from `efc24b5` to `59ceb4b` (2026-11-27 to 2026-11-29), each
"update Public Suffix List": they change `common.bin` and `version.txt`
only. The Public Suffix List gained about ten private suffixes of hosting
platforms in that time, which changes `MediaRequest.site(of:)` only for
pages on those hosts. Not checked:
`common.bin` rebuilt from the list, as the swift-psl audit did.
Low value; take it when someone next moves the Swift pins, and follow the
swift-psl row in `SOURCES.md` for the steps. One sentence there is out of
date: it says to put `futamura` back by hand, but since `9cc25ddc` the
resolved files keep `gumob`.

### mise in CI, 2026.11.14 to 2026.11.16: take

Read after the check, the same day. The check held this pin because it had
read only the release notes. The repository is public and CI runs this
binary on every push.

**The release.** Tag `v2026.11.16` is an annotated tag GitHub verifies as
signed, on commit `446c1308`, published 2026-11-30 11:32 UTC (2026.11.15:
2026-11-29). The release ships `packslip.sigstore.json`; its certificate
names `jdx/mise/.github/workflows/release.yml@refs/tags/v2026.11.16` and
source commit `446c1308`, and it lists
`mise-v2026.11.16-macos-arm64.tar.zst`, the asset the action downloads.
mise-action 5.4.0 (`src/packslip.ts`) checks that bundle against that exact
workflow identity and tag, and refuses a release from 2026.9.3 on that
ships none. `ci.yml` sets no `sha256` input, which would skip the check.

**What I read.** The diff from `v2026.11.14` to `v2026.11.16` is 164
commits and 894 files, +133,148/−11,588 lines, from shallow clones in the
downloads folder. Nothing from it was built or run. Three reviewers read
the parts our CI runs, each against its own question list, and I checked
their key claims in the source:

- **Installing our three tools** (`core:bun`, `aqua:astral-sh/uv`,
  `core:python` from `.python-version`): `bun.rs`, `python.rs`, `uv.rs`,
  the `aqua.rs` diff, `mise-sigstore`, the GitHub, token, netrc, HTTP and
  archive code in `mise-util`, both `versions_host.rs`, the toolset install
  code. About 10,000 changed lines read in full. Skimmed: the rest of the
  attestation cache (`sigstore.rs`), `backend/mod.rs`, `static_helpers.rs`,
  `packslip.rs`. Not read: `src/backend/github.rs` and `asset_matcher.rs`
  (aqua and the core plugins do not import them), lock generation.
- **Config, trust and env**: `cli/trust.rs`, `typed_consent.rs`,
  `settings.toml`, `settings.rs`, `src/env.rs`, the trust parts of
  `config_file/mod.rs` and `config/mod.rs`, env directives, age decryption.
  About 7,500 lines in full. Skimmed: `mise_toml.rs`, `miserc.rs`, the
  task-include half of `config/mod.rs`. Not read: `mise-util/src/tera.rs`
  and the env glob helpers, which only run for templates and env files we
  do not have.
- **Tasks and exec**: `task_executor.rs`, `task/mod.rs`,
  `task_script_parser.rs`, `cli/run.rs`, `cli/exec.rs`, `shims.rs`, both
  `path_env.rs`, the shells, `sandbox/mod.rs`, daemons. About 9,700 lines,
  all non-test code in full.
- **Skimmed by file, one line each:** `crates/mise-system` (25,800 lines),
  `mise-system-packages` and `src/cli/bootstrap*` are `mise bootstrap`
  (remote hosts, pull mode, macOS users, firewall, power), which only
  `mise bootstrap` and `mise system` reach. `crates/vfox`, the go, conda,
  npm, cargo, spm, java, ruby, node and s3 backends, `mise-oci`,
  `mise-lsp` and `mise-brew-relocation` serve tools we do not install.
  `src/lockfile*` only runs for a project with a `mise.lock` or the
  `lockfile` setting. The rest is tests, docs, e2e scripts and upstream CI.
- **Dependencies:** `Cargo.lock` moves about 100 crates, almost all patch
  releases. New: `jiff` 1, `faster-hex` 2, `maybe-dangling`, `winreg`,
  `age-core`, `jdx-tar` (bootstrap). Removed: `ubi`, `binstall-tar`, the
  vendored OpenSSL. I read the version list, not the crates.

**What changed for us.**

- One request stops: mise no longer reports each install to
  `mise-versions.jdx.dev/t` (#16119). The version lists and Python build
  index still come from mise-versions, as before. A diff of every host in
  the code found no new one; the new GitHub API calls are fallbacks for a
  failed Bun download and for an attestation set mise-versions returns
  that fails the check.
- Tokens: `GITHUB_TOKEN` still goes only to GitHub's API and raw-content
  hosts. Credentials now stay with the scheme, host and port they belong
  to, and `credential_command` runs from `$HOME`.
- Verification got stricter, none of it weaker. uv's attestations must name
  tag `0.13.6`, and its download URL must name the asset; the
  `astral-sh/uv` registry entry is byte-identical. Python's attestations
  must name the build's tag, and its URL must be python-build-standalone's.
  Bun's check is unchanged: the zip against `SHASUMS256.txt` from the same
  release, unsigned. Archive extraction refuses link chains over 40 and
  paths that leave the install folder through `..`.
- Trust: CI still trusts the checkout. `config_file/mod.rs` keeps "in
  tests/CI we trust everything", and the action's absolute
  `MISE_TRUSTED_CONFIG_PATHS` matches too; 2026.11.15 drops only relative
  entries. The new gates on task scripts pass through the same check.
- Tasks: a `run` string with no forwarded arguments reaches `sh -c` byte
  for byte, as before. `depends` order and parallelism are unchanged. The
  command-wrapper folder now leads `PATH` (#16070), but mise adds it only
  for a `[wrappers]` table or `core:rust`, and we have neither.
- No `mise.lock` appears. `mise install`, `ls` and `env` create one only
  with the `lockfile` setting, as in 2026.11.14, so lock format 5 does not
  reach us. We name no `ubi:` tool.
- New defaults: `tool_request_limit = 1000` (we request three versions) and
  `task.ls_global = true` (listing only).

Verdict: clean. The change is the one line in `ci.yml`. CI shows whether
it installs; the gate does not run CI.

**The Mac's mise** (2026.10.24, Homebrew) needs nothing for this change.
If it moves to 2026.11.15 or later, know one changed default (#16096): a
mise command you type in a terminal, `mise ls` or `mise env` included,
trusts that folder's config without asking, when you own every file on the
way. Before, only `run`, `exec`, `install` and `watch` did that. So
`mise ls` in a fresh clone of someone else's branch now runs that config's
templates. Worktrees of this checkout were trusted already. Setting
`paranoid` keeps the prompt.

## Held, with reasons

- **lucide-react.** 1.84.0 changes `Icon.mjs` only in its licence comment,
  adds icons and redraws `hockey-stick`, `list-clock`, `party-popper` and
  `rugby-ball`; the panel imports none of the four, so nothing the panel
  draws changes.
- **undici-types, zod, PunycodeSwift**: above.

## Not pinned, or not checked

- The filter lists: `scripts/blocklists/build.sh` fetches them at build
  time, unpinned by design.
- Tools from Homebrew that some scripts need: `webp`, `libavif`, `jpeg-xl`,
  `ffmpeg` (`mise run screenshots`), `axe` (`menu-flash`), `oxipng` and
  Google Chrome (`mise run icon`), and mise itself on the Mac (2026.10.24).
  The repository pins none of them.
- The `xcode-27` runner image: not checked for Xcode 27.2; CI's first step
  fails loudly if it lacks it.
- Dark Reader: the test server's extension, not shipped; `v4.9.136` is out.
- `docs/SOURCES.md` was not edited: the other check edits it today. Its
  library rows can take these heads: swift-psl `v1.1.217` (2026-12-08),
  autoconsent 18.20.0 (2026-12-08), ClearURLs `c10b137` (2026-12-07); the
  other library rows are unchanged.

## How the list was found

Run [`2026-12-08-dependencies/deps.py`](2026-12-08-dependencies/deps.py),
which makes the next check a single command:

```bash
mise exec -- python -I docs/research/2026-12-08-dependencies/deps.py list
mise exec -- python -I docs/research/2026-12-08-dependencies/deps.py check
```

`list` reads the pins from the files that hold them, through
`git ls-files`: `mise.toml`, `.xcode-version`, `.python-version`, the
workflows' `uses:` lines and the mise version they pass, every
`Package.swift` and `Package.resolved`, every `package.json` and `bun.lock`,
the PEP 723 headers of Python scripts and their `*.py.lock` files, and the
vendored files its `VENDORED` table names. A README under `Vendor/` or
`Browser/Resources/` that the table leaves out comes back as `unlisted`, and
`list` then exits 1. `check` adds the newest release and its date from npm,
PyPI, GitHub releases, GitLab, xcodereleases.com and endoflife.date, applies
the seven-day rule, and asks OSV and the GitHub repositories for
advisories. It installs nothing and changes no file. Its output for this
note is [`check-output.md`](2026-12-08-dependencies/check-output.md).

Tests:
`mise exec -- python -I -m unittest discover -s docs/research/2026-12-08-dependencies`
(20 tests: each kind of pin, the unlisted README, the seven-day arithmetic,
advisory ranges, and that this repository has no unlisted README). They are
not in `test:scripts`.

The script does not read pins written only in prose outside the `VENDORED`
table, and it does not know the Homebrew tools above. The diffs in
[Updates I recommend](#updates-i-recommend) were read by hand.
