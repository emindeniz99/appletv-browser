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
| uv 0.13.6 | **Taken: 0.13.13 in `f72e4591`** on 2026-12-13 ([below](#2026-12-13-updates-taken)) |
| autoconsent 18.13.0 | **Taken: 18.15.0 in `13a0eb25`** (read below), then **18.19.0 in `fb737bec`** on 2026-12-13 |
| swift-psl 1.1.209 | **Taken: 1.1.212 in `7e5704cc`**: three list updates, data only; then **1.1.215 in `10097c26`** on 2026-12-13 |
| React Aria (four packages in the phone panel) | **Taken in `d915387f`** on 2026-12-13 |
| cryptography 51.0.1, idna 3.21 (TV scripts' lock) | **Taken in `80f8cb2b`** on 2026-12-13 |
| ClearURLs rules | Take `c10b137` after 2026-12-14 18:51 UTC: one LinkedIn exception. **Taken in `e1fe6047`** on 2026-12-16 |
| mise in CI, 2026.11.14 | **Take 2026.11.16**: code read after the check (below). Then **2026.12.4 in `531d8c6d`** on 2026-12-13 |
| PR #9, jdx/mise-action 5.4.0 to 5.5.0 | **Merged into the 2026-12-13 branch** (`d8c8a644`, Dependabot's `7df069ab`) |
| lucide-react 1.82.0 | **Taken: 1.88.0 in `76e6b45b`** on 2026-12-13 |
| Four packages under the DESIGN.md linter | **Taken in `ce03f030`** on 2026-12-13 |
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
| uv | `mise.toml` | 0.13.6 | 0.13.13 (2026-12-04) | 0.13.10 yes, 0.13.12 at 22:26 UTC today | Taken: 0.13.13 in `f72e4591` (2026-12-13) |
| mise (CI) | `ci.yml` | 2026.11.14 | 2026.12.5 (2026-12-07) | 2026.11.16 yes | Take 2026.11.16 (code read, below). Taken: 2026.12.4 in `531d8c6d` (2026-12-13) |
| actions/checkout | `ci.yml` | 7.0.1 | 7.0.1 (2026-07-20) | yes | Current |
| actions/cache | `ci.yml` | 6.1.0 | 6.1.0 (2026-06-26) | yes | Current |
| jdx/mise-action | `ci.yml` | 5.3.0 | 5.6.0 (2026-12-07) | 5.4.0 yes, 5.5.0 at 18:24 UTC today | Merge PR #8 (5.4.0). 5.5.0 adds a `min_version` input, 5.6.0 a `cache_tasks` input; we use neither. 5.5.0 merged (PR #9, `d8c8a644`, 2026-12-13) |
| googleapis/release-please-action | `release-please.yml` | 5.0.0 | 5.0.0 (2026-04-22) | yes | Current |

### Swift packages

| Dependency | Pinned | Newest (released) | Passes | Recommendation |
| --- | --- | --- | --- | --- |
| swift-psl | 1.1.209 | 1.1.217 (2026-12-08) | 1.1.212 yes | Taken: 1.1.212 in `7e5704cc` (below); 1.1.215 in `10097c26` (2026-12-13) |
| PunycodeSwift (`gumob` address, published as `futamura`) | 3.0.0 | 5.0.0 (2026-11-23) | yes | Hold: swift-psl pins exactly 3.0.0 ([audit](../audits/2026-12-04-punycodeswift-5.0.0.md)) |

### Vendored and fetched code

| Dependency | Pinned | Newest (released) | Passes | Recommendation |
| --- | --- | --- | --- | --- |
| SafariConverterLib | 4.3.2 | 4.3.2 (2026-11-19) | yes | Current |
| @adguard/scriptlets | 2.6.0 | 2.6.0 (2026-11-13) | yes | Current |
| @adguard/extended-css | 2.3.0 | 2.3.0 (2026-10-15) | yes | Current |
| @duckduckgo/autoconsent | 18.13.0 | 18.20.0 (2026-12-08) | 18.15.0 yes | Taken: 18.15.0 in `13a0eb25` (below); 18.19.0 in `fb737bec` (2026-12-13) |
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
| react-aria-components | panel | 1.22.1 | 1.23.0 (2026-12-02) | 2026-12-09 17:17 UTC | Taken with `react-aria` 3.54.0, `react-stately` 3.52.0, `@react-types/shared` 3.37.1 and `@internationalized/number` 3.6.10 in `d915387f` (2026-12-13) |
| lucide-react | panel | 1.82.0 | 1.88.0 (2026-12-05) | 1.84.0 yes | Skipped on 2026-12-08 (below); 1.88.0 taken in `76e6b45b` (2026-12-13) |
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
  `csstype` 3.2.4. Taken with the React Aria update (`d915387f`).
- `Vendor/pdfjs/bun.lock`: `@napi-rs/canvas` 1.1.0, 1.2.1 out. Skip:
  `bunfig.toml` turns optional packages off, so it never installs.

### The TV scripts' Python packages

`scripts/touch/atv.py.lock` (with its two links) locks 31 packages. pyatv
0.18.0 is still the newest. Two are behind, and neither passes yet:
`cryptography` 50.0.2 (51.0.1, 2026-12-04) and `idna` 3.20 (3.21,
2026-12-04). Both pass on 2026-12-11; taken in `80f8cb2b` on 2026-12-13. srptools stays below 2: pyatv has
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
  draws changes. On 2026-12-13 the owner asked for everything to be
  brought up to date, and 1.88.0 went in (below).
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

## 2026-12-13: updates taken

Branch `deps/updates-2026-12-13`, cut from main at `7f114b0b`. The owner
asked that morning for the held updates, then for every dependency that
passes the seven-day rule. `deps.py check` ran at 16:40 UTC; its output is
[`check-output-2026-12-13.md`](2026-12-08-dependencies/check-output-2026-12-13.md).
Nothing in it was built or run from a package before its read. Downloads
and clones sit in a downloads folder outside the repository; every npm
tarball matched the registry's `dist.integrity`.

| Dependency | From | To (released) | Commit | Read |
| --- | --- | --- | --- | --- |
| uv | 0.13.6 | 0.13.13 (2026-12-04) | `f72e4591` | Release notes 0.13.7 to 0.13.13; the advisory fix; in 0.13.13 the non-test diffs of #23510, #23512, #23515 (lock checks) and #23517 (status codes). The rest of 266 commits through the notes only |
| cryptography | 50.0.2 | 51.0.1 (2026-12-04) | `80f8cb2b` | Changelogs; in full the Rust of what pyatv calls (`aead.rs`, `ciphers.rs`, `ed25519.rs`, `x25519.rs`, `kdf.rs`, `utils.rs`). 631 commits; X.509, Fernet and DSA skimmed by file. PyPI provenance: `pyca/cryptography`, `pypi-publish.yml` |
| idna | 3.20 | 3.21 (2026-12-04) | `80f8cb2b` | The whole library diff; the wheel's `idna/` equals the tag's |
| React Aria Components, react-aria, react-stately, @react-types/shared, @internationalized/number | 1.22.1 and the rest | 1.23.0 and the rest (2026-12-02) | `d915387f` | In full: the components the panel imports and the hooks they reach; react-stately, the two small packages and @swc/helpers whole. The rest skimmed by file |
| @swc/helpers, csstype (panel lock) | 0.5.23, 3.2.3 | 0.5.24 (2026-11-04), 3.2.4 (2026-11-17) | `d915387f` | Whole diffs |
| lucide-react | 1.82.0 | 1.88.0 (2026-12-05) | `76e6b45b` | Every non-icon file; the drawings of the 59 icons the panel imports |
| @types/estree, mdast-util-mdx-jsx, mdast-util-to-markdown, stringify-entities (scripts lock) | 1.0.10, 3.2.1, 2.2.3, 4.0.4 | 1.0.11, 3.2.2, 2.2.6, 4.0.5 (2026-11-20 to 12-04) | `ce03f030` | Every changed line of code |
| autoconsent | 18.15.0 | 18.19.0 (2026-12-05) | `fb737bec` | The whole bundle diff; rules compared by script ([audit](../audits/2026-12-13-autoconsent-18.19.0.md)) |
| swift-psl | 1.1.212 | 1.1.215 (2026-12-05) | `10097c26` | Three commits, data files only |
| jdx/mise-action (PR #9) | 5.4.0 | 5.5.0 (2026-12-01) | `d8c8a644` | Below |
| mise in CI | 2026.11.16 | 2026.12.4 (2026-12-06) | `531d8c6d` | Below |

### What the reads found

- **uv.** From 0.13.10 `--locked` checks a lock more strictly; all three
  script locks pass `uv lock --script --check` under 0.13.13. In 0.13.13 a
  relative `exclude-newer` cutoff, as every script lock has, compares by
  span alone, so the clock moving still does not make a lock stale.
- **cryptography.** ChaCha20-Poly1305 keeps one pre-keyed context and sets
  the direction on each copy; a failed decrypt zeroes its output; every
  `*_into` refuses overlapping buffers. The wheels carry OpenSSL 4.1.1. No
  advisory names 50.0.2 or 51.0.1. idna adds a fast path for plain
  lowercase labels and checks the length before the codec encodes.
- **React Aria.** No network, eval, storage, `postMessage` or new import;
  no new package in the lock. What the panel feels: Enter on a hardware
  keyboard no longer presses a button twice, type-ahead in a Select or
  Menu cycles through items with the same first letter, PageUp and
  PageDown do nothing in a tab list, and drag by the whole item stays the
  default. The four Adobe packages carry no npm provenance, as before.
- **lucide-react.** `Icon.mjs` now hides an icon with children from
  assistive technology unless it has an aria prop; the panel gives no icon
  children. `MousePointer2` and `Send` are redrawn with rounder corners;
  `Captions` and `Star` only change how their paths are written.
- **autoconsent.** Four new snippets, three for the Transcend consent
  manager. One of those leaves a `MutationObserver` on `body` for a single
  site's rule, the first snippet to leave an observer running. It calls
  only that manager's hide method. The bundle was not rebuilt from source:
  this Mac has no esbuild, and installing one from the package breaks the
  rule.
- **mise-action 5.5.0 (PR #9): merge.** The tag is `7e2b3c3`, a commit
  GitHub verifies (web-flow), with 31 of 31 upstream checks green,
  `Check dist/` among them. Every changed line of `action.yml`,
  `package.json` and `src/` was read: one new input, `min_version`, and
  every new branch sits behind it; we leave it unset. The bundle diff (163
  lines) matches the source change, plus three dependency bumps: a ReDoS
  fix in `xml-naming`, an IPv6 classification fix in `ip-address` (SOCKS
  proxies only) and iteration safety in `lru-cache`. `src/packslip.ts`
  and the sigstore modules are byte for byte the same. No new address,
  `process.env` read, `require` or `eval`.
- **mise 2026.12.4.** 169 commits, 985 files, +45,082/−6,492, read by
  three reviewers on the questions of the 2026-12-08 read. Installing our
  tools: about 4,800 changed lines in full; `bun.rs`, `python.rs` and the
  uv registry entry are unchanged; sigstore 0.16 to 0.17 refuses
  small-order Ed25519 keys; tar entries unpack one at a time with the same
  path checks. On macOS every HTTPS client now uses rustls with the system
  keychain in place of Secure Transport, for TLS 1.3. Config, trust and
  env: about 1,900 lines; CI trusts the checkout as before. #16377 lets a
  project `.miserc.toml` choose which global env files load; the
  repository has none, but a future `.miserc.toml` would deserve a look.
  Tasks and exec: about 2,700 lines; run strings reach `sh -c` byte for
  byte, and `depends` and `PATH` order are unchanged. No new host on our
  path; `GITHUB_TOKEN` goes nowhere new. `Cargo.lock` moves 128 crates,
  read as a version list except the sigstore crates. The release's
  `packslip.sigstore.json` names `release.yml` at the tag and lists the
  macOS arm64 asset with the digest GitHub shows. CI shows whether it
  installs; the gate does not run CI.
- **The Mac's mise** is 2026.12.6 from Homebrew, not 2026.10.24 as this
  note said: the trust changes above already apply there.

### What ran

`mise run lint`; `mise run atv:deps-check` and the unittest suites of
`scripts/touch` and `scripts/device` (after uv, and after the relock);
`test:only` for `BrowserRemoteTests` (296 tests), `CookieBanner` (22) and
the swift-psl set (126); `lint:ts`, `lint:loader` and `lint:design` (the
same 91 warnings before and after); `test:scripts` (155 bun tests, 261
unittests); the deps note's own 20 tests. In pool simulator
`WB-Pool-tv2`: the Debug build, the cookie UI tests (`CookieBannerTests`,
two, and the four cookie tests of `PageIsolationTests`), the phone
remote's full `e2e` (105 of 105) and `e2e-secure` (219 of 219). No Apple
TV step.

The first `e2e-secure` run failed 11 checks (Delete All from This Site,
the subtitle checks, Send to Phone, the Shortcut's links) while other
sessions' builds held the one-minute load at 33 to 38. Run again as the
gate runs it, through `wait-for-quiet.mts` and `watch-load.mts`, it
passed all 219 with the load between 9.3 and 10.8, under the limit of 20
throughout ([bug of 2026-11-21](../bugs/2026-11-21-e2e-load-rises-during-run.md)).

### Not taken, and when each can come in

| Dependency | Pinned | Next release past seven days | Why not today |
| --- | --- | --- | --- |
| ClearURLs rules | `7c30a16` | `c10b137`, 2026-12-14 19:51 UTC; `dd46755c` 2026-12-19 | Too new |
| @adguard/scriptlets | 2.6.0 | 3.0.0, 2026-12-17 15:09 UTC; 3.0.1 2026-12-18 | Too new. A major version, which wBlock took (2026-12-13 tracked-sources note): read the API our blocker calls before taking it |
| jdx/mise-action | 5.5.0 | 5.6.0, 2026-12-14 23:29 UTC | Too new; adds a `cache_tasks` input we do not use |
| mise in CI | 2026.12.4 | 2026.12.5, 2026-12-14 11:23 UTC | Too new |
| uv | 0.13.13 | 0.13.14, 2026-12-17 15:16 UTC | Too new |
| Python | 3.14.10 | 3.14.11, 2026-12-15 | Too new |
| googleapis/release-please-action | 5.0.0 | 5.0.1, 2026-12-15 17:51 UTC | New since 12-08; too new |
| swift-psl | 1.1.215 | 1.1.216, 2026-12-13 21:35 UTC | A few hours short; data only, take with the next Swift move |
| SafariConverterLib | 4.3.2 | 4.3.3, 2026-12-15 10:12 UTC | New since 12-08; too new |
| @duckduckgo/autoconsent | 18.19.0 | 18.20.0, 2026-12-15 00:17 UTC | Too new |
| lucide-react | 1.88.0 | 1.89.0, 2026-12-15 06:14 UTC | Too new |
| @google/design.md | 0.4.0 | 0.5.0, 2026-12-17 16:19 UTC | New since 12-08; too new. Its zod range decides whether the zod advisory can go |
| @types/node, undici-types | 26.6.11, 8.9.0 | 26.6.12, 2026-12-17 11:38 UTC | Too new; undici-types moves with it |
| acorn (scripts lock) | 8.19.0 | 8.19.2, 2026-12-18 09:56 UTC | Too new |
| idna | 3.21 | 3.22, 2026-12-17 23:00 UTC | Too new |
| protobuf, zeroconf, tinytag (TV scripts) | 7.36.2, 0.154.0, 2.3.2 | 2026-12-16 16:24, 2026-12-15 23:26, 2026-12-19 23:23 UTC | New since 12-08; too new |
| PunycodeSwift | 3.0.0 | 5.0.0 | Held: swift-psl 1.1.215 still asks for exactly 3.0.0 |
| srptools | 1.0.1 | 2.0.0 | Held: breaks pyatv 0.18.0's pairing ([audit](../audits/2026-12-05-tv-script-deps.md)) |
| zod, citty, format, @types/unist 2 (scripts lock) | | | Held by `@google/design.md` 0.4.0's ranges |
| @napi-rs/canvas (PDF.js lock) | 1.1.0 | 1.2.1 | Held: optional, never installed (`bunfig.toml`), and its packages are prebuilt native binaries nobody can read |

## 2026-12-16: updates taken

Branch `deps/updates-2026-12-16`, cut from main at `0fe82ec9`. `deps.py
check` ran at 20:59 UTC; its output is
[`check-output-2026-12-16.md`](2026-12-08-dependencies/check-output-2026-12-16.md).
A release counts when it was published before 2026-12-09 21:00 UTC. The
check found newer passing releases than the brief named for three
dependencies (autoconsent 18.22.0, mise 2026.12.6, swift-psl 1.1.218);
those went in. Nothing was built or run from a package before its read.
Downloads and clones sit in a downloads folder outside the repository;
every npm tarball matched the registry's `dist.integrity`, every wheel
the lock's hash.

| Dependency | From | To (released) | Commit | Read |
| --- | --- | --- | --- | --- |
| jdx/mise-action | 5.5.0 | 5.6.0 (2026-12-07 23:29 UTC) | `a6fec1c8` | Every changed line of `action.yml`, `package.json` and `src/`; the whole `dist/index.js` diff and the source map's module diff |
| googleapis/release-please-action | 5.0.0 | 5.0.1 (2026-12-08 17:51 UTC) | `e1a1ce30` | `action.yml`, `src/` (unchanged), `package.json`, the lock, the `dist/index.js` diff; release-please 17.6.0 to 17.6.1's source diff |
| mise in CI | 2026.12.4 | 2026.12.6 (2026-12-09 11:49 UTC) | `e32323ac` | Below |
| @duckduckgo/autoconsent | 18.19.0 | 18.22.0 (2026-12-09 11:32 UTC) | `6f74b25e` | The whole bundle diff; rules compared by script ([audit](../audits/2026-12-16-autoconsent-18.22.0.md)) |
| zeroconf, protobuf (TV scripts' lock) | 0.154.0, 7.36.2 | 0.154.1 (2026-12-08), 7.37.0 (2026-12-09 16:24 UTC) | `ac1ffb76` | The Python files of both wheels' diffs in full; the compiled parts not |
| lucide-react | 1.88.0 | 1.89.0 (2026-12-08 06:14 UTC) | `c3438d36` | Every non-icon file; the two changed icons |
| ClearURLs rules | `7c30a16` | `c10b137` (2026-12-07 18:51 UTC) | `e1fe6047` | The whole data diff, by provider |
| swift-psl | 1.1.215 | 1.1.218 (2026-12-09 00:29 UTC) | `5e23e02d` | Three commits, data files only; the manifest |
| SafariConverterLib | 4.3.2 | 4.3.3 (2026-12-08 10:12 UTC) | `48eac4fe` | The whole diff, 7 files ([audit](../audits/2026-11-07-safariconverterlib.md#v433-2026-12-16)) |

Dependabot's PR #12 moves the same two actions to the same SHAs as
`a6fec1c8` and `e1a1ce30`; with this branch merged it changes nothing.

### What the reads found

- **mise 2026.12.6.** 46 commits, 181 files, +13,706/−1,709. One
  reviewer read the parts CI runs, on the questions of the 2026-12-08
  read, about 3,600 changed lines in full. `bun.rs`, `python.rs`, the
  core plugins, `mise-sigstore`, `http.rs` and `versions_host.rs` have no
  diff, and the `astral-sh/uv` registry entry is byte for byte the same.
  The rewritten aqua registry wrapper only builds a downloaded registry,
  which the defaults (`aqua.baked_registry`, no floating registry) never
  ask for. Trust, `config_file/mod.rs` and `settings.toml` are unchanged;
  run strings reach `sh -c` as before; the task-freshness changes apply
  only to tasks with `sources`, which we have none of. No new host, and
  no added line touches a token. New, off our path: an MSI and CAB
  unpacker (three new crates), a `trusted_root` option for `packslip:`
  tools, `remote_include` applied to tracked configs (a no-op without
  `include`). `serde_json` moves to 1.0.157 (RUSTSEC-2026-0649 and 0650).
  The tag is signed, and the release's `packslip.sigstore.json` names
  `release.yml` at the tag and the macOS arm64 asset's digest.
- **mise-action 5.6.0.** The tag is `138657d`, verified, with 38 of 38
  upstream checks green, `Check dist/` among them. Three new inputs
  (`cache_tasks` and two that go with it), all off by default; every new
  branch, `process.env` read and child process sits behind them. packslip
  1.11.5's bundled code is byte for byte 1.11.4's; the sigstore modules
  change two version strings; `minimatch`, `brace-expansion` and `glob`
  take small fixes. No new address, `require` or `eval`.
- **release-please-action 5.0.1.** The tag is `21a2b05`, verified. The
  only code change is release-please 17.6.1's: a GraphQL call that gets a
  502 retries with half the batch. Nothing changes what it writes or where
  the token goes. Upstream's `build-dist` job only builds and does not
  compare with the committed `dist/`, so the bundle diff was matched to the
  library's source diff by hand (30 lines). Two things for the next move:
  5.0.2 raised `package.json` to release-please 17.12.0 but did not rebuild
  `dist/`, so it runs 17.6.1; 5.0.3 is the first to ship 17.12.0, whose
  notes count a capitalised `Feat:` as a feature when choosing the next
  version.
- **autoconsent 18.22.0.** Three page-world snippets added and one removed:
  two call the Clarip consent manager's own save method with its
  necessary-only value, one removes `inert` from the children of `body`
  after its rule closes a dialog. No network, `eval` or style element; the
  local change applied in its four places. 229 notice rules (77 generic).
- **zeroconf 0.154.1.** Names compare case-insensitively where RFC 6762
  says so, NSEC bitmap windows must come in order, a goodbye beats a live
  copy of the same record in one response, and listeners hear about records
  the cache's size cap evicts. The wheel carries PyPI provenance from
  `python-zeroconf/python-zeroconf`, `ci.yml`. The Cython-compiled
  modules match their `.py` sources only by assumption.
- **protobuf 7.37.0.** Descriptor pools take a lock, `Timestamp` and
  `Duration` accept floats, MessageSet parsing keeps the first type id, and
  JSON parsing warns on a bool for an enum or float field. One surprise: a
  test-only `allocation_count` module, which reaches hooks in the compiled
  `upb` extension (`_AllocationCount_FailOn` makes allocations fail), now
  ships in the release wheel. Nothing calls it unless imported. The upb
  extension itself is compiled and was not read; protobuf's wheels carry
  no PyPI provenance, as before.
- **lucide-react 1.89.0.** `Icon.mjs` changes only its licence comment;
  the export list is reordered with no icon added or removed; the two
  camcorder icons have their paths written with spaces. The panel uses
  neither: `app.js` changes only in its licence line.
- **ClearURLs `c10b137`.** One change: an exception on LinkedIn's provider
  for its job-search request. The 2026-12-08 note gave its time as 19:51
  UTC; it is 19:51 in UTC+1, 18:51 UTC.
- **SafariConverterLib 4.3.3.** `Sources` is unchanged; the release only
  moves the `Extension` package to the scriptlets and Extended CSS
  versions the app already ships. The version file now reports 2.6.0 and
  2.3.0 instead of 2.3.1 and 2.1.1. The library version is in
  `SafariListConverter.outputFormat`, so lists added by address convert
  once more on the TV, to the same rules. The update script's own tests
  named the old pin literally and failed after the move; `46eeb27d` makes
  them read the pin from the vendored README.

### Held: Python 3.14.11

CPython 3.14.11 was released on 2026-12-08 15:41 UTC and passes the rule
by its own date. But mise installs it from python-build-standalone, and
picks the newest build that carries the version: on 2026-12-16 that was
`cpython-3.14.11+20261215`, published 2026-12-15 21:46 UTC, one day old.
mise has no setting that names a build. So `.python-version` stays at
3.14.10 until 2026-12-22 21:46 UTC, or seven days after any newer build
of 3.14.11. Found by installing it (`mise install -v`; removed again,
nothing ran from it). The same applies to every Python move: check the
standalone build's date, not only CPython's.

### What ran

`deps.py check` (2026-12-16 20:59 UTC, output beside the note);
`mise run lint` (`lint:design` the same 91 warnings as before,
`lint:strings` 177 warnings, no errors); `test:only` for `CookieBanner`
(22 tests), `TrackingParameters` (8), the swift-psl set (47 and 47, in
both packages) and the converter set (59 and 47); the autoconsent
checks (`rules.py`: compact rules equal `rules.json`; 920 prehide
selectors, none refused); `atv:deps-check` (6 tests), `uv lock --script
--check` for the three locked scripts, and the unittests of
`scripts/touch` (4) and `scripts/device` (16); `lint:loader` after the
panel rebuild; `lint:package-urls`; the update script's 19 tests, against
both the old pin and the new; 53 bun tests of `scripts/remote` and
`scripts/blocklists`. In pool simulator `WB-Pool-tv1`: the Debug build
and the phone remote's quick tier, `e2e` 63 of 63 and `e2e-secure` 84 of
84. No Apple TV step; the full gate is left to the merge.

The first `e2e-secure` run failed 15 of 70 checks while other sessions
held the one-minute load near 300: a Guest switch that took over 15 s,
then the checks that depend on it, and the bookmarks group stopped. Run
again as the gate runs it, through `wait-for-quiet.mts` (615 s of wait)
and `watch-load.mts`, it passed every check, with the load at 16.3 at
the start and 25.4 at its highest
([bug of 2026-11-21](../bugs/2026-11-21-e2e-load-rises-during-run.md)).

### Not taken, and when each can come in

| Dependency | Pinned | Next release past seven days | Why not today |
| --- | --- | --- | --- |
| SafariConverterLib | 4.3.3 | 4.3.4, 2026-12-17 07:44 UTC | Too new. It changes `RuleConverter.swift`, which holds a local change: a merge by hand |
| @types/node, undici-types | 26.6.11, 8.9.0 | 26.6.12, 2026-12-17 11:38 UTC | Too new; undici-types moves with it |
| uv | 0.13.13 | 0.13.14, 2026-12-17 15:16 UTC by its GitHub release, which mise installs (on PyPI 14:47); 0.13.15 on 2026-12-19 10:36, 0.13.16 on 2026-12-23 | Too new |
| @google/design.md | 0.4.0 | 0.5.0, 2026-12-17 16:19 UTC | Too new. Its zod range decides whether the zod advisory can go |
| @adguard/scriptlets | 2.6.0 | 3.0.0, 2026-12-17 15:09 UTC; 3.0.1 2026-12-18 11:39 UTC | Too new. Read ahead ([audit](../audits/2026-12-16-scriptlets-3.0.0.md)): the file's format and the call are the same; the new `cxense` fetches from its own hosts and goes into `ScriptletLibrary.excluded` with the move |
| idna | 3.21 | 3.22, 2026-12-17 23:00 UTC | Too new |
| acorn (scripts lock) | 8.19.0 | 8.19.2, 2026-12-18 09:56 UTC | Too new |
| @duckduckgo/autoconsent | 18.22.0 | 18.23.0, 2026-12-18 13:41 UTC; 19.0.0 2026-12-21 | Too new; 19 is a major version |
| ClearURLs rules | `c10b137` | `dd46755`, 2026-12-19 15:46 UTC | Too new; adds a YouTube parameter |
| tinytag (TV scripts) | 2.3.2 | 2.3.3, 2026-12-19 23:23 UTC | Too new |
| lucide-react | 1.89.0 | 1.90.0, 2026-12-18 06:13 UTC (1.93.0 on 2026-12-23) | Too new |
| swift-psl | 1.1.218 | 1.1.219, 2026-12-17 04:50 UTC (1.1.222 on 2026-12-22) | Too new; data only |
| mise in CI | 2026.12.6 | 2026.12.7, 2026-12-19 11:45 UTC (2026.12.10 on 2026-12-23) | Too new |
| release-please-action | 5.0.1 | 5.0.2, 2026-12-16 23:27 UTC; 5.0.3 2026-12-21 17:40 UTC | 5.0.2 runs the same code as 5.0.1 (above); take 5.0.3 and read its 17.12.0 bundle |
| Xcode | 27.2 | 27.3, 2026-12-21 | Too new |
| @types/react | 19.3.3 | 19.3.4, 2026-12-21 16:42 UTC | Too new |
| multidict, urllib3 (TV scripts) | 7.2.1, 2.8.0 | 7.3.0 2026-12-22 17:13 UTC; 2.8.1 2026-12-22 06:58 UTC | Too new |
| Python | 3.14.10 | 3.14.11, 2026-12-22 21:46 UTC | Held above: its standalone build is one day old |
| jdx/mise-action | 5.6.0 | 5.6.1 2026-12-21 01:29 UTC; 5.6.2 2026-12-23 04:37 UTC | Too new. 5.6.1 is for GitHub Enterprise only; 5.6.2 hardens the cached-bin and download paths |
| PunycodeSwift | 3.0.0 | 5.0.0 | Held: swift-psl 1.1.218 still asks for exactly 3.0.0 |
| srptools | 1.0.1 | 2.0.0 | Held: breaks pyatv 0.18.0's pairing ([audit](../audits/2026-12-05-tv-script-deps.md)) |
| zod, citty, format, @types/unist 2 (scripts lock) | | | Held by `@google/design.md` 0.4.0's ranges |
| @napi-rs/canvas (PDF.js lock) | 1.1.0 | 1.2.1 | Held: optional, never installed |

## 2026-12-17: updates taken

Branch `chore/deps-2026-12-17`, cut from main at `bdf04055`. `deps.py
check` ran at 16:29 UTC; its output is
[`check-output-2026-12-17.md`](2026-12-08-dependencies/check-output-2026-12-17.md).
A release counts when it was published before 2026-12-10 16:29 UTC;
`@google/design.md` 0.5.0 (16:19:59) passed ten minutes before the
check. Each release time was read again from the npm registry or the
GitHub release. Nothing was built or run from a package before its read.
Downloads and clones sit in a downloads folder outside the repository;
every npm tarball matched the registry's `dist.integrity`.

| Dependency | From | To (released) | Commit | Read |
| --- | --- | --- | --- | --- |
| swift-psl | 1.1.218 | 1.1.219 (2026-12-10 04:50 UTC) | `2256704d` | One commit, `common.bin` and `version.txt` only; the manifest |
| SafariConverterLib | 4.3.3 | 4.3.4 (2026-12-10 07:44 UTC) | `236f03ae` | The whole diff, 7 files ([audit](../audits/2026-11-07-safariconverterlib.md#v434-2026-12-17)); merged by hand |
| uv | 0.13.13 | 0.13.14 (2026-12-10 15:16 UTC) | `87def630` | Release notes; the non-test diffs of #23585, #23673 and #23591 |
| @types/node | 26.6.11 | 26.6.12 (2026-12-10 11:38 UTC) | `9f0b9095` | The whole diff (one declaration) |
| @adguard/scriptlets | 2.6.0 | 3.0.0 (2026-12-10 15:09 UTC) | `e5443486` | The read-ahead, and the source diff it left open ([audit](../audits/2026-12-16-scriptlets-3.0.0.md#taken-2026-12-17)) |
| @google/design.md, zod (scripts lock) | 0.4.0, 3.25.76 | 0.5.0 (2026-12-10 16:19 UTC), 4.6.7 (2026-10-12) | `7f96cbb4` | The source diff of `packages/cli/src` without tests; the bundle searched |

### What the reads found

- **swift-psl 1.1.219.** The Public Suffix List of 2026-12-08 in place of
  2026-12-07. The manifest still asks for PunycodeSwift exactly 3.0.0.
- **SafariConverterLib 4.3.4.** Upstream fixed scriptlet arguments that
  hold quotes or backslashes by escaping both in `wrapInDoubleQuotes`,
  for its own parser, which turns `\\` back into `\`. Ours keeps
  backslashes (audit finding 16), so taken as it is, an Adblock Plus
  snippet's `/\d+/` would have reached the page as `/\\d+/`. A third
  local change quotes those arguments as our uBO path already does; a new
  `ScriptletArgumentTests` case failed on upstream's code and passes with
  it. The uBO path is our own code and needed nothing. No bundled list
  has an Adblock Plus snippet rule. `WebExtension.swift` now logs a
  scriptlet rule its parser refuses, in Debug builds only.
- **uv 0.13.14.** Ruff and ty downloads go through Astral's mirror (uv's
  own does not, and we fetch neither); tar entries that are hard links
  shaped like files or directories are refused; a missing script lock
  under `--locked` exits 1 instead of 2, which nothing here reads;
  unknown config keys warn instead of failing.
- **@types/node 26.6.12.** A source map's `sources` and `sourcesContent`
  may hold `null`. It still asks for undici-types `~8.9.0`.
- **Scriptlets 3.0.0.** The read-ahead held: same format and call; only
  `cxense` makes requests of its own, and it is now in
  `ScriptletLibrary.excluded` beside `google-ima3-dai`. The source diff
  added one thing the shipped file's read did not name: `optimizely`'s
  `persistHtml` inserts the page's own markup once. New:
  `ScriptletNetworkTests` reads every kept scriptlet for `fetch`,
  `XMLHttpRequest`, `sendBeacon`, `WebSocket` and `EventSource` and fails
  on one that is not on its reviewed list of twelve, at the same count.
  With the 3.0.0 file and no exclusion it failed on `cxense` (`fetch`,
  5 times). No bundled list calls `cxense` or another new scriptlet yet.
- **@google/design.md 0.5.0.** External `@path#fragment` references in a
  DESIGN.md are now resolved next to the file, refused outside its folder
  and read for component markers; nothing in ours matches the form. The
  bundle (812 KB to 1.4 MB) has no `fetch`, `http` or `child_process`;
  zod 4's JIT compiles zod's own schemas with `new Function`. Its range
  moves zod to 4.6.7, past the fix of GHSA-mrhx-c7xc-m3w5 (4.6.6), in the
  lock and in the bundle, so that advisory leaves the scripts lock. Not
  rebuilt from source. `lint:design` gives 0 errors, 91 warnings and 1
  info under both versions.

### What ran

`deps.py check` (2026-12-17 16:29 UTC, output beside the note);
`mise run lint` (`lint:design` 91 warnings as before, `lint:strings` 179
warnings, no errors); `test:only` for the swift-psl set (MediaRequest,
SitePreferences, SearchSuggestions, the CookieBanner suites and
BrowserBlockingTests: 81 and 47), the converter set (the Blocklist suites,
SafariListConverter and BrowserBlockingTests: 63 and 48) and the
scriptlet set (ScriptletNetworkTests, AdvancedRules, the other scriptlet
suites and the same converter set: 66 and 49), each after its change;
the update script's 19 tests; `uv lock --script --check` for the three
locked scripts, `atv:deps-check` (7 tests) and the unittests of
`scripts/device` (16) and `scripts/touch` (13) under uv 0.13.14;
`lint:ts` and `mise run test:scripts` (157 bun tests, 302 unittests)
after each npm move; the block list build with the new converter and
scriptlet file (six groups, 433,800 rules); a Debug build for a tvOS
simulator. No UI test, no e2e and no Apple TV step: the merge gate runs
every package test and the phone e2e.

### Not taken, and when each can come in

| Dependency | Pinned | Next release past seven days | Why not today |
| --- | --- | --- | --- |
| idna | 3.21 | 3.22, 2026-12-17 23:00 UTC | Too new by hours; the next batch |
| @adguard/scriptlets | 3.0.0 | 3.0.1, 2026-12-18 11:39 UTC | Too new. The same 114 functions as 3.0.0; only `version` differs ([audit](../audits/2026-12-16-scriptlets-3.0.0.md)) |
| lucide-react | 1.89.0 | 1.90.0, 2026-12-18 06:13 UTC (1.94.0 on 2026-12-24) | Too new |
| acorn (scripts lock) | 8.19.0 | 8.19.2, 2026-12-18 09:56 UTC | Too new |
| @duckduckgo/autoconsent | 18.22.0 | 18.23.0, 2026-12-18 13:41 UTC; 19.2.0 2026-12-23 18:20 UTC | Too new; 19 is a major version |
| swift-psl | 1.1.219 | 1.1.220, 2026-12-19 06:52 UTC (1.1.222 on 2026-12-22 11:06) | Too new; data only |
| uv | 0.13.14 | 0.13.15, 2026-12-19 10:36 UTC (0.13.17 on 2026-12-23 21:39) | Too new |
| mise in CI | 2026.12.6 | 2026.12.7, 2026-12-19 11:45 UTC (2026.12.10 on 2026-12-23 12:24) | Too new |
| ClearURLs rules | `c10b137` | `dd46755`, 2026-12-19 15:46 UTC | Too new; adds a YouTube parameter |
| tinytag (TV scripts) | 2.3.2 | 2.3.3, 2026-12-19 23:23 UTC | Too new |
| release-please-action | 5.0.1 | 5.0.3, 2026-12-21 17:40 UTC | 5.0.2 passes but runs 5.0.1's code; take 5.0.3 and read its 17.12.0 bundle |
| Xcode | 27.2 | 27.3, 2026-12-21 | Too new |
| @types/react | 19.3.3 | 19.3.4, 2026-12-21 16:42 UTC | Too new |
| jdx/mise-action | 5.6.0 | 5.6.1 2026-12-21 01:29 UTC; 5.6.2 2026-12-23 04:37 UTC | Too new. 5.6.1 is for GitHub Enterprise only; 5.6.2 hardens the cached-bin and download paths |
| multidict, urllib3 (TV scripts) | 7.2.1, 2.8.0 | 7.3.0 2026-12-22 17:13 UTC; 2.8.1 2026-12-22 06:58 UTC | Too new |
| Python | 3.14.10 | 3.14.11, 2026-12-22 21:46 UTC | Held: its standalone build was one day old on 2026-12-16 |
| undici-types | 8.9.0 | 8.14.1 | Held: @types/node 26.6.12 still asks for `~8.9.0` |
| PunycodeSwift | 3.0.0 | 5.0.0 | Held: swift-psl 1.1.219 still asks for exactly 3.0.0 |
| srptools | 1.0.1 | 2.0.0 | Held: breaks pyatv 0.18.0's pairing ([audit](../audits/2026-12-05-tv-script-deps.md)) |
| citty, format, @types/unist 2 (scripts lock) | | | Held by `@google/design.md` 0.5.0's ranges and its remark packages |
| @napi-rs/canvas (PDF.js lock) | 1.1.0 | 1.2.1 | Held: optional, never installed |

## 2026-12-17 (late): updates taken

Branch `chore/deps-2026-12-17-late`, cut from main at `27190225`. For this
round only, the owner chose a six-day wait in place of seven. `deps.py`
learned a `--days` option for it (`fe86f63e`), and `deps.py check --days 6`
ran at 20:01 UTC; its output is
[`check-output-2026-12-17-late.md`](2026-12-08-dependencies/check-output-2026-12-17-late.md).
A release counts when it was published before 2026-12-11 20:01 UTC. Each
release time was read again from the npm registry or PyPI. Nothing was
built or run from a package before its read. Downloads sit in a downloads
folder outside the repository; every npm tarball matched the registry's
`dist.integrity`.

| Dependency | From | To (released) | Commit | Read |
| --- | --- | --- | --- | --- |
| @adguard/scriptlets | 3.0.0 | 3.0.1 (2026-12-11 11:39 UTC) | `5f51a711` | Every file of the package against 3.0.0 ([audit](../audits/2026-12-16-scriptlets-3.0.0.md#301-taken-2026-12-17)) |
| @duckduckgo/autoconsent | 18.22.0 | 18.23.0 (2026-12-11 13:41 UTC) | `67cb66df` | The whole bundle diff and its source lines; rules compared by script ([audit](../audits/2026-12-17-autoconsent-18.23.0.md)) |
| acorn (scripts lock) | 8.19.0 | 8.19.2 (2026-12-11 09:56 UTC) | `32d44c1a` | The whole diff of `dist/acorn.mjs`, and the CJS build compared with it |
| lucide-react | 1.89.0 | 1.90.0 (2026-12-11 06:13 UTC) | `d243f4c6` | Every non-icon file; the two changed icons; the rebuilt `app.js` |

### What the reads found

- **Scriptlets 3.0.1.** The 3.0.0 audit's claim holds: four files differ
  from 3.0.0 by one line each, all version strings, and `package.json`
  also moves `@adguard/agtree` to 5.0.1, which the shipped file does not
  use. Parsed, both `scriptlets.corelibs.json` files hold the same 114
  entries, byte for byte. `cxense` stays in `ScriptletLibrary.excluded`,
  and `ScriptletNetworkTests` passes.
- **autoconsent 18.23.0.** Two lines of code: "cookies and similar tools"
  now counts as notice text, a plain phrase with word boundaries. One new
  frame rule, for a sports site's video-privacy consent frame, clicks the
  secondary button to opt out. It hides nothing and calls no snippet. The
  notice list keeps its 229 names; WebKit parses all 920 generic prehide
  selectors. The 19.x line is a major version and stays out.
- **acorn 8.19.2.** Parser fixes only: escaped `in` and `instanceof` are
  identifiers, `++` or `--` after `"use strict"` starts a new statement,
  `const` without an initializer fails outside a `for` head, `?.class` no
  longer crashes, and a regexp check runs in linear time. It sits under
  the DESIGN.md linter, and `lint:design` gives the same result.
- **lucide-react 1.90.0.** `Icon.mjs` changes only its licence comment.
  Two icons are redrawn, `mountain` and `mountain-snow`; the panel uses
  neither. The export list is reordered with no icon added or removed, so
  the rebuilt `app.js` swaps the order of the two chevron icons and changes
  its licence line, nothing more.

### Not taken although they pass six days

- **idna 3.22** (2026-12-10 23:00:31 UTC). The three TV script locks set
  `exclude-newer = "7 days"`, so `uv lock --script` cannot pick 3.22 until
  2026-12-17 23:00:31 UTC. A lock edited by hand, or made with a shorter
  `--exclude-newer`, would fail `uv run --locked` in `mise run atv`,
  `owner-hold` and `atv:deps-check` until then. The wheel was read: whole
  names now follow RFC 5893's Bidi Rule across labels once one label is
  right-to-left, a Punycode overflow raises `IDNAError` in place of
  `OverflowError`, and an A-label with a leading hyphen fails as
  non-canonical. It can come in with no further read after that time.
  **Taken** at 23:06 UTC with `uv lock --script --upgrade-package idna`, on
  branch `chore/deps-idna-3.22`; the locked wheel's SHA-256 is the one read.
- **release-please-action 5.0.2.** It runs 5.0.1's code: its `dist/` was
  not rebuilt (2026-12-16 section). The next move is 5.0.3, with a read of
  its release-please 17.12.0 bundle.

### What ran

`deps.py`'s own tests (21) and `check --days 6`; `test:only` for the
scriptlet, AdvancedRules, SafariListConverter, Blocklist and
BrowserBlockingTests suites (116 tests) after Scriptlets, and for
`CookieBanner` (22) after autoconsent; autoconsent's `rules.py`,
`prehide-selectors.swift` and `autoconsent_notices.py`; `lint:design`
(0 errors, 91 warnings, 1 info, as before), `lint:ts`, `lint:loader` and
`test:scripts` (174 bun tests, 306 unittests) after the npm moves;
`mise run lint`. In pool simulator `WB-Pool-tv3`: the Debug build and the
phone remote's quick tier, `e2e` 65 of 65 and `e2e-secure` 85 of 85. No
Apple TV step; the full gate is left to the merge.

### Not taken, and when each can come in

Times are for the usual seven-day rule.

| Dependency | Pinned | Next release past seven days | Why not today |
| --- | --- | --- | --- |
| lucide-react | 1.90.0 | 1.91.0, 2026-12-19 06:14 UTC (1.94.0 on 2026-12-24 06:11) | Too new |
| swift-psl | 1.1.219 | 1.1.220, 2026-12-19 06:52 UTC (1.1.223 on 2026-12-24 18:47) | Too new; data only |
| uv | 0.13.14 | 0.13.15, 2026-12-19 10:36 UTC (0.13.17 on 2026-12-23 21:39) | Too new |
| mise in CI | 2026.12.6 | 2026.12.7, 2026-12-19 11:45 UTC (2026.12.10 on 2026-12-23 12:24) | Too new |
| ClearURLs rules | `c10b137` | `dd46755`, 2026-12-19 15:46 UTC | Too new; adds a YouTube parameter |
| tinytag (TV scripts) | 2.3.2 | 2.3.3, 2026-12-19 23:23 UTC | Too new |
| release-please-action | 5.0.1 | 5.0.3, 2026-12-21 17:40 UTC | 5.0.2 passes but runs 5.0.1's code (above) |
| Xcode | 27.2 | 27.3, 2026-12-21 | Too new |
| @types/react | 19.3.3 | 19.3.4, 2026-12-21 16:42 UTC | Too new |
| jdx/mise-action | 5.6.0 | 5.6.1 2026-12-21 01:29 UTC; 5.6.2 2026-12-23 04:37 UTC | Too new. 5.6.1 is for GitHub Enterprise only; 5.6.2 hardens the cached-bin and download paths |
| @duckduckgo/autoconsent | 18.23.0 | 19.0.0, 2026-12-21 17:59 UTC (19.3.0 on 2026-12-24 16:41) | A major version: read what changed in the API and the rule format first |
| multidict, urllib3 (TV scripts) | 7.2.1, 2.8.0 | 7.3.0 2026-12-22 17:13 UTC; 2.8.1 2026-12-22 06:58 UTC | Too new |
| Python | 3.14.10 | 3.14.11, 2026-12-22 21:46 UTC | Held: its standalone build was one day old on 2026-12-16 |
| undici-types | 8.9.0 | 8.14.1 | Held: @types/node 26.6.12 still asks for `~8.9.0` |
| PunycodeSwift | 3.0.0 | 5.0.0 | Held: swift-psl 1.1.219 still asks for exactly 3.0.0 |
| srptools | 1.0.1 | 2.0.0 | Held: breaks pyatv 0.18.0's pairing ([audit](../audits/2026-12-05-tv-script-deps.md)) |
| citty, format, @types/unist 2 (scripts lock) | | | Held by `@google/design.md` 0.5.0's ranges and its remark packages |
| @napi-rs/canvas (PDF.js lock) | 1.1.0 | 1.2.1 | Held: optional, never installed |

## 2026-12-22: updates taken

Branch `chore/deps-2026-12-22`, cut from main at `70ccaf23`. The usual
seven days again. `deps.py check` ran at 17:59 UTC; its output is
[`check-output-2026-12-22.md`](2026-12-08-dependencies/check-output-2026-12-22.md).
A release counts when it was published before 2026-12-15 17:59 UTC. Four
items the brief named were on main already: idna 3.22, lucide-react 1.90.0,
acorn 8.19.2 and scriptlets 3.0.1 (late round of 12-17). For four others
the check found a newer passing release than the brief named, and that one
went in: lucide-react 1.92.0, autoconsent 19.1.0, swift-psl 1.1.222 and
mise 2026.12.9. Nothing was
built or run from a package before its read. Downloads and clones sit in a
downloads folder outside the repository; every npm tarball matched the
registry's `dist.integrity`, every wheel PyPI's SHA-256.

| Dependency | From | To (released) | Commit | Read |
| --- | --- | --- | --- | --- |
| jdx/mise-action (PR #18) | 5.6.0 | 5.6.1 (2026-12-14 01:29 UTC) | `b771b330` | Every changed line of `action.yml`, `src/` and `dist/index.js` |
| googleapis/release-please-action (PR #18) | 5.0.2 | 5.0.3 (2026-12-14 17:40 UTC) | `b771b330` | The bundle, module by module (below) |
| mise in CI | 2026.12.6 | 2026.12.9 (2026-12-15 11:30 UTC) | `0525363a` | Below |
| uv | 0.13.14 | 0.13.15 (2026-12-12 10:36 UTC) | `dd01ddf7` | Release notes; every non-test diff of uv's own code |
| urllib3, multidict, tinytag (TV scripts' lock) | 2.8.0, 7.2.1, 2.3.2 | 2.8.1 (2026-12-15 06:58 UTC), 7.3.0 (2026-12-15 17:14 UTC), 2.3.3 (2026-12-12 23:23 UTC) | `cb2fae88` | Every changed Python file of the three wheels; multidict's C part searched, not read |
| @types/react (panel) | 19.3.3 | 19.3.4 (2026-12-14 16:42 UTC) | `6c721980` | The whole diff (one type, printed on other lines) |
| lucide-react | 1.90.0 | 1.92.0 (2026-12-15 06:13 UTC) | `cced379d` | Every non-icon file; the sixteen new icons; the rebuilt `app.js` |
| ClearURLs rules | `c10b137` | `dd46755` (2026-12-12 14:46 UTC) | `173baffd` | The whole diff (one line) |
| swift-psl | 1.1.219 | 1.1.222 (2026-12-15 11:06 UTC) | `bb9e7246` | Three commits, data files only; the manifest is the same file |
| @duckduckgo/autoconsent | 18.23.0 | 19.1.0 (2026-12-15 16:42 UTC) | `626914bb` | The whole bundle diff and its sources; rules compared by script ([audit](../audits/2026-12-22-autoconsent-19.1.0.md)) |

Dependabot's PR #18 is merged into the branch as its own commit, so GitHub
closes it when the branch reaches main.

### What the reads found

- **mise-action 5.6.1.** The tag is `ea69a56`, verified, with upstream's
  `Check dist/` green. The change is about GitHub Enterprise: there, the
  job's token no longer goes to github.com. On github.com the token input
  has the same value as before. Two new inputs carry the server's token
  (empty here) and the job's token, which the action takes out of its
  environment before it starts any process. The bundle's diff is the same
  41 lines as the source's.
- **release-please-action 5.0.3.** The tag is `551209b`, verified. Only
  `dist/` changed in substance: 46,000 lines, most of them modules in a new
  order, because this is the first build with release-please 17.12.0. Both
  bundles were split into their modules (646 and 631) and compared with the
  module numbers set aside. 66 modules are new or changed. 60 of them equal
  a file of the npm packages the lock names. Of the other six, four differ
  from theirs only in how the bundler writes `require` and exports, one is
  the version string and one the config schema, with two options added.
  The bundle's runtime is the same. Then the changes were read:
  - *release-please 17.6.1 to 17.12.0.* A capitalised `Feat:` counts as a
    feature for the next version. The notes say "refs" instead of "closes"
    before an issue number, so merging a release PR closes no issue. A
    commit whose body has a line like `foo(bar(` no longer drops out of the
    notes. A release PR's branch must match the component; ours has none.
    New and unused here: `make-latest`, five "librarian" release types.
  - *code-suggester* moved into release-please, and its review half, with
    the only `child_process` call in the bundle, is gone.
  - *js-yaml 4.1.0 to 4.3.2:* restyled, with limits on nesting and merge
    keys and a safe `__proto__` merge. *git-file-utils 3.2.2:* skips
    submodules. *minimatch 11, brace-expansion 5, balanced-match 4 and the
    glob matcher under them:* searched, not read line by line. They import
    only each other and read one test variable.
  - No new address, and nothing new reads the environment but that
    variable.
- **mise 2026.12.9.** 642 files, +52,018/−5,141, over three releases. Read
  on the questions of the 2026-12-08 read, without test code: `python.rs`,
  `aqua.rs`, `http.rs`, `github.rs`, `versions_host.rs`, the toolset code,
  `config_file/mod.rs`, `config/mod.rs`, `settings.toml`, `cmd.rs`,
  `run.rs`, `exec.rs`, `shims.rs`, `task_executor.rs`, `task/mod.rs` and
  `backend/mod.rs`. Not read: skills, bootstrap, dotfiles, `sbom`,
  `upgrade --pr`, shell completion and the backends we do not use.
  - Installing: `bun.rs` has no diff and the `astral-sh/uv` registry entry
    is byte for byte the same. Python's new code only runs for a lock file
    that pins a build. The sigstore crates (0.17 to 0.18) add the Ed25519ph
    scheme with the same checks for weak keys, and name their errors.
  - Trust got stricter: a config write trusts only the file it wrote, and
    help, dry runs and mistyped tasks trust nothing. CI still trusts the
    checkout ("in tests/CI we trust everything").
  - Tasks: run strings reach the shell as before. A stopped task now also
    stops the children it started in mise's own process group. Retries and
    matrix runs are experimental and off.
  - No new host on our path, and no added line sends a token anywhere new.
    `Cargo.lock` moves 121 crates, read as a version list except the
    sigstore ones. The tag is signed; the release's
    `packslip.sigstore.json` names `release.yml` at the tag, commit
    `f665ff6c`, and the macOS arm64 asset with the digest GitHub shows.
    CI shows whether it installs; the gate does not run CI.
- **uv 0.13.15.** Its cache now revalidates with weak ETags, and a broken
  wheel download resumes only when the server gives a strong one; the
  lock's hash is checked either way. The rest is `uv publish`, two
  functions moved in the lock code, and managed Pythons we do not fetch.
- **urllib3 2.8.1.** Refuses a `Content-Length` or chunk size that is not
  plain digits, replaces a stray CR, LF or NUL in a response header, drops
  `Host` on a redirect to another host, and sends proxy headers only to a
  proxy. **multidict 7.3.0** fixes crashes and quadratic time in its C
  extension. **tinytag 2.3.3** reads ID3v2 extended headers right; its
  wheel has PyPI provenance for the first time.
- **lucide-react 1.92.0.** No existing icon is redrawn and the panel uses
  none of the new ones. The rebuilt `app.js` changes its licence line, the
  minifier's short names and the order of a few statements.
- **ClearURLs `dd46755`.** YouTube's share parameter `is` is removed like
  `si`. The rules match whole names, so `list` stays; the YouTube test now
  checks both.
- **autoconsent 19.1.0.** A major version only because a method nobody here
  calls was removed. 17 more notices without a choice go on the list
  Reject leaves alone. The audit has the rest.

### Xcode 27.3: out, past seven days, not taken

Xcode 27.3 (27C47) came out on 2026-12-14 and passed on 2026-12-21.
Nothing was installed or switched; this is from Apple's release notes for
Xcode, tvOS and Safari 27.3 and the runner image's list.

- **What it changes for us: little.** It keeps Swift 6.4. The tvOS 27.3
  notes list a video App Intents domain, StoreKit testing fixes and a
  Core Image change, none of which the app uses. The Safari notes do not
  name tvOS; its WebKit comes with the TV's own update, not with the SDK.
  Useful: `xctrace` exports call trees as text and has a `triage` report
  for hangs, String Catalogs compile faster with many languages, and UI
  tests can be written with Swift Testing.
- **Known issue to mind:** a simulator can shut down without warning when
  its runtime is mounted again, which can look like a failed UI test.
- **What the update takes:** macOS 26.6 or later (met); room for the app
  and the tvOS and iOS 27.3 simulator runtimes beside 27.2, and the startup
  disk had 28 GB; `.xcode-version`, the README's requirements line and the
  simulator pool; a cold compile cache; then `full-check` and a look on the
  TV, because the app reaches WebKit through private API that only a run
  checks. CI needs nothing else: the `xcode-27` image of 2026-12-16 has
  `Xcode_27.3.app`, build 27C47.
- 27.3 is the last Xcode that ships as a `.xip`. The next one needs an
  installer that reads `.aea`.

### Advisories

None applies. GitHub shows no open Dependabot alert for the repository,
`bun audit` finds nothing in the three `bun.lock` files (96, 20 and 1
packages), and `deps.py` finds nothing in OSV or in the repositories' own
advisories for any pin, the 31 locked Python packages among them. The uv
and zod advisories of 2026-12-08 left with 0.13.13 and 4.6.7.

### Block-list addresses

Every list address in `BlocklistCatalog.swift` answers with a list,
served with today's date; Peter Lowe's is from 2026-12-18.

### What ran

`deps.py check` (17:59 UTC, output beside the note) and its own 21 tests;
`mise run lint` (`lint:design` 91 warnings as before, `lint:strings` 185
warnings, no errors); `test:only` for TrackingParameters, the CookieBanner
suites, MediaRequest, SitePreferences, SearchSuggestions and
BrowserBlockingTests (92 and 49 tests); autoconsent's `rules.py`,
`prehide-selectors.swift` and `autoconsent_notices.py`; `uv lock --script
--check` for the three locked scripts and `atv:deps-check` (7 tests), after
uv and again after the relock; a Debug build for a tvOS simulator.

`test:scripts` (206 bun tests, 317 unittests) passed on its second run. On
the first, two tests of `ui-smoke-step.test.mts` ran past their 5-second
limit while the one-minute load stood near 200.

In a pool simulator, on this branch's Debug build: the phone remote's quick
tier, `e2e` 84 of 84 and `e2e-secure` 98 of 98; `CookieBannerTests` (3 of
3); `PageIsolationTests`, 24 of 25. The one failure,
`testWithoutUserStyleSheetsTheListsCSSStaysOutOfThePage`, was not a leak:
the page gave up waiting for the app's filter engine ("the engine never
came"), after about a minute, with the load between 40 and 60. The same
build then passed that test three times in a row (91, 68 and 42 s, load 36
to 79). It was not run on main for comparison, so a slower engine is not
ruled out, only unlikely: the one input of the engine that changed is the
Public Suffix List, by 1.5 KB.

Not verified: the new actions and mise in CI, which only a run on GitHub
shows, and anything on an Apple TV.

### Not taken, and when each can come in

| Dependency | Pinned | Next release past seven days | Why not today |
| --- | --- | --- | --- |
| Python | 3.14.10 | 3.14.11, 2026-12-22 21:46 UTC | Hours short: its newest standalone build, `20261215`, is what mise installs. Still the newest build today |
| Xcode | 27.2 | 27.3 passes | The owner's call (above) |
| jdx/mise-action | 5.6.1 | 5.6.2, 2026-12-23 04:37 UTC | Too new. Hardens the cached-bin and download paths |
| lucide-react | 1.92.0 | 1.93.0, 2026-12-23 06:11 UTC (1.95.0 on 2026-12-29) | Too new |
| mise in CI | 2026.12.9 | 2026.12.10, 2026-12-23 12:24 UTC (2026.12.15 on 2026-12-28) | Too new |
| @duckduckgo/autoconsent | 19.1.0 | 19.2.0, 2026-12-23 18:20 UTC (19.5.0 on 2026-12-28) | Too new |
| uv | 0.13.15 | 0.13.16, 2026-12-23 03:51 UTC; 0.14.0 2026-12-24 22:59 UTC | Too new; 0.14 may change defaults, read its notes first |
| swift-psl | 1.1.222 | 1.1.223, 2026-12-24 18:47 UTC (1.1.225 on 2026-12-28) | Too new; data only |
| release-please-action | 5.0.3 | 5.0.4, 2026-12-25 16:28 UTC | Too new |
| Bun, bun-types, @types/bun | 1.4.5 | 1.5.0, 2026-12-25 22:02 UTC (types 2026-12-26 00:06) | Too new; a minor version that runs every script |
| protobuf, tinytag (TV scripts) | 7.37.0, 2.3.3 | 7.37.1 2026-12-25 21:01 UTC; 2.3.4 2026-12-26 04:17 UTC | Too new |
| ClearURLs rules | `dd46755` | `0024e16`, 2026-12-28 16:02 UTC | Too new; stops removing Google's `sa` parameter |
| AdGuard Extra (fetched on install) | 1.1.41 reviewed | 1.1.44, 2026-12-29 11:24 UTC | Too new, and unread. Until it is reviewed, the install sheet says "Not the file we reviewed" |
| undici-types | 8.9.0 | 8.14.1 | Held: @types/node 26.6.12 still asks for `~8.9.0` |
| PunycodeSwift | 3.0.0 | 5.0.0 | Held: swift-psl 1.1.222 still asks for exactly 3.0.0 |
| srptools | 1.0.1 | 2.0.0 | Held: breaks pyatv 0.18.0's pairing ([audit](../audits/2026-12-05-tv-script-deps.md)) |
| citty, format, @types/unist 2 (scripts lock) | | | Held by `@google/design.md` 0.5.0's ranges and its remark packages |
| @napi-rs/canvas (PDF.js lock) | 1.1.0 | 1.2.1 | Held: optional, never installed |

Current: SafariConverterLib 4.3.4, `@adguard/scriptlets` 3.0.1, Extended
CSS 2.3.0, PDF.js 6.5.438, Readability, PopupBlocker, React, React Aria,
`actions/checkout` and `actions/cache`.

## 2027-01-01: updates taken

Branch `chore/deps-2027-01-01`, cut from main at `e14e66f6`. The usual seven
days: `deps.py check` ran at 12:00 UTC (output:
[`check-output-2027-01-01.md`](2026-12-08-dependencies/check-output-2027-01-01.md)),
so a release counts when it was out before 2026-12-25 12:00 UTC. Nothing was
installed or built from a package before its read. Downloads and clones sit
outside the repository; every npm tarball matched the registry's integrity
hash and every wheel PyPI's SHA-256.

| Dependency | From | To (released) | Read |
| --- | --- | --- | --- |
| jdx/mise-action (in PR #22) | 5.6.2 | 5.7.0 (2026-12-23 23:46 UTC) | Source and bundle diff; two minified files compared with npm's |
| googleapis/release-please-action (in PR #22) | 5.0.3 | 5.0.4 (2026-12-18 16:28 UTC) | The bundle, module by module |
| mise in CI | 2026.12.9 | 2026.12.18 (2026-12-25 10:46 UTC) | In part (below) |
| uv | 0.13.15 | 0.14.0 (2026-12-17 22:59 UTC) | Release notes; the certificate and unpacking code |
| Python | 3.14.10 | 3.14.11 (2026-12-08; its build 2026-12-15) | The changelog's security and library entries |
| Bun, bun-types, @types/bun | 1.4.5 | 1.5.0 (2026-12-18 22:02 UTC; types to 2026-12-19 00:06) | The list of breaking changes; not its source |
| protobuf, tinytag (TV scripts' lock) | 7.37.0, 2.3.3 | 7.37.1 (2026-12-18 21:01 UTC), 2.3.4 (2026-12-19 04:17 UTC) | Every changed Python file; not protobuf's compiled part |
| lucide-react | 1.92.0 | 1.96.0 (2026-12-23 06:14 UTC) | Every non-icon file; the list of icons |
| swift-psl | 1.1.222 | 1.1.226 (2026-12-24 19:49 UTC) | Four commits, data files only |
| ClearURLs rules | `dd46755` | `0024e16` (2026-12-21 16:02 UTC) | The whole diff |
| @duckduckgo/autoconsent | 19.1.0 | 19.6.0 (2026-12-23 15:26 UTC) | The whole bundle diff and its sources; rules by script ([audit](../audits/2027-01-01-autoconsent-19.6.0.md)) |
| AdGuard Popup Blocker | 2.5.117 | 2.5.120 (2026-12-23 13:57 UTC) | The source diff without tests, and the built file's |

Dependabot's PR #22 holds the same two lines for the actions. They are
commits of their own here, so Dependabot should close it once main has them.

### What the reads found

- **autoconsent 19.6.0 needed one setting.** The rules of 19 sites stopped
  answering Google's second dialog and leave it to a library setting that
  is off. The app now turns it on, with a unit and a UI test.
- **mise-action 5.7.0.** Its own code does not change; a second action
  beside it, which we do not call, is new. The bundled sigstore code checks
  more about a signing certificate.
- **release-please-action 5.0.4.** A `Release-As` footer must now be a
  whole SemVer version. Nothing else touches our setup.
- **mise 2026.12.18.** 1,553 files and 257,000 new lines, most of them
  moved. The lines that are new were picked out and read for what CI runs:
  installing the three tools, tokens, trust and tasks. Trust is stricter,
  and no new host is on that path. Not read: Nix, remote tasks, bootstrap,
  upgrade and skills. Two advisories are fixed (below).
- **uv 0.14.0.** On a Mac it now trusts the system's certificates instead
  of its own copy. None of the flags it removed is used here.
- **Bun 1.5.0.** Its bundler writes other bytes for the same code, so the
  phone panel and loader are rebuilt. The CSS is now for Safari 16.4 and
  newer: the copies for older browsers are gone. It also repairs the digits
  of the pairing code, which the old minifier had left at uneven widths.
- **Popup Blocker 2.5.120.** It asks for two fewer grants and has no new
  request. Its Options menu is made of buttons now, not a `<select>`.
  The remote's click works on a button, so the menu that did nothing
  before now does what it says
  ([bug](../bugs/2026-12-17-popup-blocker-notice-ignores-remote.md)).
- **ClearURLs `0024e16`.** Google's `sa` parameter stays in addresses.
- **lucide-react 1.96.0.** Six icons are redrawn; the panel uses none.

Nothing hostile was found: no install scripts, no hidden code, no new
addresses that we would reach.

### Advisories

One pin had any: mise 2026.12.9, with GHSA-6mpx-394w-6p3x (a revoked
Node.js signing key) and GHSA-88vw-p7pp-r9v8 (npm and pipx tools from Git
that skip the trust check). CI installs neither kind, so neither reached us,
and 2026.12.18 has both fixes. `bun audit` finds nothing in the three
`bun.lock` files (96, 20 and 1 packages), and GitHub shows no open
Dependabot alert.

### What ran

On this Mac, with the new Bun, uv and Python:

- `deps.py check` and its 21 tests; `mise run lint`, no errors
  (`lint:design` 91 warnings and `lint:strings` 185, as before).
- `mise run test`: 3,245 tests. `mise run test:scripts`: 245 bun tests and
  342 unittests. `mise run build:tools`.
- `atv:deps-check` (7 tests) and `uv lock --script --check` for the three
  locked scripts, after uv and again after the relock.
- autoconsent's `rules.py`, `prehide-selectors.swift` and
  `autoconsent_notices.py`.

In a pool simulator (tvOS 27.2, Debug): `CookieBannerTests` (5),
`PageIsolationTests` (25), `PDFReaderTests` (8), `DarkPagesTests` (6),
`ReaderTests` (11) and `TrustedClickTests` (3), all 58 passed. With the new
autoconsent setting off, its test fails, as it should. Popup Blocker's
notice was tried by hand on `/popups?hijack=1`. The pool's check said twice
that this simulator takes no `axe` key presses, also after an erase; the
UI tests press the remote another way and were not affected.

The phone remote's end-to-end checks were not run here; the rebuilt panel
and loader need them.

Not verified: the two actions and mise in CI, which only a run on GitHub
shows (PR #22's own run was green with the two actions); and anything on an
Apple TV or on a real site.

### Not taken, and when each can come in

| Dependency | Pinned | Newer | Why not today |
| --- | --- | --- | --- |
| AdGuard Extra (fetched on install) | 1.1.41 reviewed | 1.1.44 (2026-12-22) | The owner's call: during an ad break on Twitch it can play a recording the channel kept back ([audit](../audits/2027-01-01-adguard-extra-1.1.44.md)). Until then the sheet says "Not the file we reviewed" |
| Xcode | 27.2 | 27.3 (2026-12-14) | The owner's call; see the note of [2026-12-22](#2026-12-22-updates-taken) |
| jdx/mise-action | 5.7.0 | 5.7.1, 5.8.0, 5.9.0 | Pass on 2027-01-02 15:59, 2027-01-04 20:30 and 2027-01-07 12:59 UTC |
| mise in CI | 2026.12.18 | 2026.12.19, 2026.12.23 | Pass on 2027-01-02 and 2027-01-07 12:50 UTC |
| lucide-react | 1.96.0 | 1.97.0, 1.98.0 | Pass on 2027-01-06 06:18 and 2027-01-07 06:13 UTC |
| @adguard/scriptlets | 3.0.1 | 3.0.2 | Passes on 2027-01-04 20:32 UTC |
| unist-util-is, remark-mdx, vfile, unified (scripts lock) | 6.0.1, 3.1.1, 6.0.3, 11.0.5 | 6.0.2, 3.2.0, 6.0.4, 11.0.6 | Pass on 2027-01-06, the last at 15:12 UTC |
| annotated-types, attrs (TV scripts) | 0.8.0, 26.1.0 | 0.9.0, 26.2.0 | Pass on 2027-01-04 01:24 and 2027-01-07 16:03 UTC |
| undici-types | 8.9.0 | 8.14.1 | Held: @types/node 26.6.12 asks for `~8.9.0` |
| PunycodeSwift | 3.0.0 | 5.0.0 | Held: swift-psl 1.1.226 asks for exactly 3.0.0 |
| srptools | 1.0.1 | 2.0.0 | Held: breaks pyatv 0.18.0's pairing ([audit](../audits/2026-12-05-tv-script-deps.md)) |
| citty, format, @types/unist 2 (scripts lock) | | | Held by `@google/design.md` 0.5.0's ranges and its remark packages |
| @napi-rs/canvas (PDF.js lock) | 1.1.0 | 1.2.1 | Held: optional, never installed |

Everything else in the check's output is at its newest release.

## 2027-01-02: checked, nothing taken

`deps.py check` at 10:32 UTC on main at `70a2d923` (output:
[`check-output-2027-01-02.md`](2026-12-08-dependencies/check-output-2027-01-02.md)).
**Everything that may be taken is taken.** No update is past its seven days
and free to come in. Nothing was updated, installed or read line by line.

### Waiting for its seven days

Where several releases came out, the first and the last one pass at the times
given (UTC).

| Dependency | Pinned | Newer | Can come in |
| --- | --- | --- | --- |
| mise in CI | 2026.12.18 | 2026.12.19 to 2027.1.1 | 2027-01-02 10:46 to 2027-01-09 08:49 |
| jdx/mise-action | 5.7.0 | 5.7.1, 5.8.0, 5.9.0, 5.9.1 | 2027-01-02 15:59 to 2027-01-09 03:09 |
| annotated-types (TV scripts) | 0.8.0 | 0.9.0 | 2027-01-04 01:24 |
| @adguard/scriptlets | 3.0.1 | 3.0.2 | 2027-01-04 20:32 |
| lucide-react | 1.96.0 | 1.97.0, 1.98.0 | 2027-01-06 06:18 and 2027-01-07 06:13 |
| remark-mdx, unist-util-is, vfile, unified (scripts lock) | 3.1.1, 6.0.1, 6.0.3, 11.0.5 | 3.2.0, 6.0.2, 6.0.4, 11.0.6 | 2027-01-06, 12:10 to 15:12 |
| attrs (TV scripts) | 26.1.0 | 26.2.0 | 2027-01-07 16:03 |
| pycparser (TV scripts) | 3.12 | 3.13 | 2027-01-08 12:20 |

New since yesterday: mise-action 5.9.1, mise 2027.1.0 and 2027.1.1, and
pycparser 3.13. mise-action 5.9.1 removes credentials from its `upgrade`
action, which we do not call. Scriptlets 3.0.2 lets its "Click to load" page
open http and https links only, and repairs its stand-in for Google's ad
script. One round on 2027-01-09 takes the whole table.

### Held on purpose, and whether the reason still holds

| Dependency | Pinned | Newer | Reason | Still true on 2027-01-02? |
| --- | --- | --- | --- | --- |
| Xcode | 27.2 | 27.3 (2026-12-14) | The owner's call: little in it for us, and a cold compile cache, two new simulator runtimes, a full check and a look on the TV to pay | Yes. It is still the newest release, and CI's image has both versions. The startup disk shows 35 GB free in `df` |
| AdGuard Extra | 1.1.41 reviewed | 1.1.44 (2026-12-22) | The owner's call: in an ad break on Twitch it can play a recording the channel kept back | Yes. The server's file has the same date and size as the one we read |
| PunycodeSwift | 3.0.0 | 5.0.0 | swift-psl asks for exactly 3.0.0 | Yes: swift-psl has no newer release than ours |
| srptools | 1.0.1 | 2.0.0 | Breaks pyatv's pairing | Yes: pyatv has no newer release than ours |
| undici-types | 8.9.0 | 8.14.1 | `@types/node` asks for `~8.9.0` | Yes: `@types/node` has not moved |
| citty, format, @types/unist 2 | | | `@google/design.md`'s own ranges | Yes: it has not moved |
| @napi-rs/canvas | 1.1.0 | 1.2.1 | Optional for PDF.js, never installed | Yes |

### Advisories

None for any pin, by OSV and the repositories' own advisories. GitHub shows no
open Dependabot alert.

### One to watch: AdGuard's converter

SafariConverterLib has three commits after our 4.3.4 and no release. They
change which scriptlet and hiding exceptions apply, so the next update needs a
real read and a merge by hand. Upstream's `ScriptletParser` at `83db39f` still
turns `\\` into `\`, which our second local change prevents. Our other local
changes were not compared with it.

It also has an open bug that we share: pop-up rules block frames
([note](2027-01-01-news-from-other-browsers.md#pop-up-rules-also-block-frames)).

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
the seven-day rule (`--days N` for a round the owner shortens or lengthens),
and asks OSV and the GitHub repositories for
advisories. It installs nothing and changes no file. Its output for this
note is [`check-output.md`](2026-12-08-dependencies/check-output.md).

Tests:
`mise exec -- python -I -m unittest discover -s docs/research/2026-12-08-dependencies`
(21 tests: each kind of pin, the unlisted README, the seven-day arithmetic
and a shorter wait, advisory ranges, and that this repository has no unlisted README). They are
not in `test:scripts`.

The script does not read pins written only in prose outside the `VENDORED`
table, and it does not know the Homebrew tools above. The diffs in
[Updates I recommend](#updates-i-recommend) were read by hand.
