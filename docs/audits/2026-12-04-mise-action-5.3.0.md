# Audit: jdx/mise-action 5.2.7 to 5.3.0, 2026-12-04

Dependabot's pull request #1 moves `ci.yml`'s `jdx/mise-action` from
`b44d12e` (v5.2.7) to `924e7c5` (v5.3.0). The action runs in the CI job with
the job's read-only token, so the question was whether 5.3.0 sends data
anywhere new, reads secrets or the token beyond what installing mise needs,
or installs a binary it has not checked.

**Verdict: merge.** The committed bundle rebuilds byte for byte from the
tagged source and its lockfile. The source changes touch nothing our job
uses except how a downloaded file is moved into place. The bundle has no new
address, no new environment read and one new input (`mise_env`), which we do
not set.

| What | Result |
| --- | --- |
| Release | v5.3.0, tagged 2026-11-21 (13 days before the bump), 17 commits after v5.2.7 |
| Source diff (`src/`, `action.yml`, `package.json`, `scripts/*.test.mjs`) | read line by line: 7 files, +217 −28 |
| `dist/index.js` at `924e7c5` | rebuilt in a container from the tag and its lockfile: SHA-256 `391a6f2b…bfcd407a`, identical; `index.js.map` and `licenses.txt` identical too |
| Bundled third-party code | 11 packages moved (below); every changed module diffed through the source maps |
| `zizmor .github/workflows/` on the pull request's branch | no findings |

## What changed in the source

- **`mise_env` input** (`action.yml`, `setMiseEnv` in `src/index.ts`):
  when set, the action exports it as `MISE_ENV` before the cache key is
  computed. Empty by default, and then nothing happens. We do not set it.
- **curl downloads** (`requestOnce`, `src/download-retry.ts`): the
  `--write-out` format lost its leading newline (MSYS curl on Windows split
  it), and the response body now always goes to a file in a temporary
  folder that is removed afterwards, instead of being read back from
  standard output. Same URLs, same flags otherwise (`-sSL`).
- **Moving the downloaded binary** (`src/file-move.ts`, new): a rename that
  fails with `EXDEV` (temporary folder and mise's data folder on different
  drives) falls back to copy and delete. Temporary folders now prefer
  `RUNNER_TEMP` over `os.tmpdir()`. Any other error is thrown as before.
- **packslip** 1.11.2 to 1.11.4, the library that verifies mise's signed
  release manifest. Its bundled modules are byte-identical between the two
  versions; the change is outside what the action bundles.

The checksum path is untouched. With our pinned mise (2026.10.24, newer than
2026.9.3) the downloaded archive is verified against mise's signed packslip;
older versions fall back to `SHASUMS256.txt` checked with minisign, and an
explicit `sha256` input overrides both. `src/github-token.ts`, which reads
`github_token` and `MISE_GITHUB_TOKEN`, did not change: the token is masked,
handed to mise's own processes, and exported to later steps only when
`persist_github_token` is set, which we do not set.

## What changed in the bundle

A diff of the bundle's own strings between v5.2.7 and v5.3.0: no new
`http://` or `https://` address, no new `process.env` read (one fewer
`__MINIMATCH_TESTING_PLATFORM__`), one new `getInput` (`mise_env`).

The 11 third-party packages that moved, each diff read through the
`sourcesContent` of the two source maps:

| Package | From, to | What changed |
| --- | --- | --- |
| `@typespec/ts-http-runtime` | 0.3.9, 0.3.11 | Node HTTP client (used by the Azure storage client behind `@actions/cache`): `Expect: 100-continue` support, stream clean-up on errors and aborts, response bodies released on redirect and retry. No new host or header source |
| `@azure/core-rest-pipeline` (under `storage-common`), `@azure/core-client`, `@azure/core-xml` | patch releases | abort-signal clean-up after the response ends; `Object.defineProperty` in place of `obj[key] =` when deserialising, so a `__proto__` key in a response cannot reach the prototype |
| `fast-xml-parser`, `fast-xml-builder` | 5.12.0 to 5.12.1, 1.3.1 to 1.3.2 | a linear attribute regular expression in place of a backtracking one; name validation in the builder |
| `brace-expansion` | 5.0.12, 5.0.13 | a step budget so one pattern cannot block the event loop |
| `minipass-fetch` | 6.0.0, 6.0.1 | decodes `br` only when the request asked for it |
| `cacache`, `glob` | 21.0.1 to 21.0.2, 13.0.6 to 14.0.6 | `glob` is now hoisted; its minified build (102 KB) was searched, not read: it requires only `fs`, `path`, `url`, `events`, `stream`, `string_decoder` and `diagnostics_channel`, with no address, `eval` or child process. npm lists 14.0.6 (2026-11-12) with SLSA provenance |
| `packslip` | 1.11.2, 1.11.4 | no bundled module changed |

## How the bundle was rebuilt

Nothing from the project ran on the Mac. In a throwaway
`node:24.22.3-bookworm-slim` container (Node as `mise.lock` pins it), with
the `v5.3.0` tree mounted:

1. Fetched aube 2.10.0, the package manager `mise.lock` pins, from its
   GitHub release for `aarch64-unknown-linux-gnu` (SHA-256 `cce81d91…`).
2. `aube install --frozen-lockfile --ignore-scripts`. pnpm cannot read this
   lockfile: it does not know the `aliasOf` field `aube-lock.yaml` uses for
   `@typescript/native`.
3. `./node_modules/.bin/rollup --config rollup.config.mjs`, which is the
   `package` script without its `rimraf`.
4. Compared SHA-256 of `dist/index.js`, `dist/index.js.map` and
   `dist/licenses.txt` with the tag's files: all three identical.

The upstream `Check dist/` job, which does the same with `aube ci` and
`aubr bundle`, passed on `924e7c5` as well.

## Not checked

- The 739 unchanged bundled modules: they are the code v5.2.7 already ran
  in our CI.
- The minified `glob` build, beyond the search above.
- The mise binary itself, which the action downloads and verifies; its
  version is pinned separately in `ci.yml`.
