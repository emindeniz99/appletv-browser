# Contributing

## Build and test

- Build: [`README.md`](README.md#install).
- Tests, the simulator, the Apple TV and diagnosing a site:
  [`docs/testing.md`](docs/testing.md).
- devlock, a lock tool that is not published yet, helps a Mac that runs
  several builds or agents at once. Without it, the scripts and tasks run without locks
  ([Locks](docs/testing.md#locks)); only the simulator pool needs it, and
  `build:sim` and `ui:only` take a simulator's UDID directly.
  `mise run fresh-clone-check` shows that a new clone builds and tests
  without it.
- Before a commit: `mise run lint` passes, and so do the tests for what
  you changed and a Debug build for a simulator
  (`mise run build:sim -- <sim-udid>`).
  [Iterating](AGENTS.md#iterating) says what runs when.

## Continuous integration

`.github/workflows/ci.yml` runs on each pull request and each push to
`main`, on GitHub's `xcode-27` macOS runner with the Xcode that
`.xcode-version` names (the job fails if the image does not have it):

1. `mise run lint`
2. `mise run test:scripts`
3. `mise run test` (the package tests)
4. `mise run blocklists`, skipped when the cache holds lists built from
   the same builder, converter, default lists and scriptlet library
5. `mise run pdfjs`
6. a Debug build for `generic/platform=tvOS Simulator` with
   `CODE_SIGNING_ALLOWED=NO`, through `scripts/xcodebuild.sh`

The runner has no devlock, so the locks fall back as on any Mac without
it ([Locks](docs/testing.md#locks)). The workflow does not run while the
repository is private, except when started by hand.

CI is a second look, not the gate. It runs no UI test, no e2e, no
Release build and nothing on a device. A branch reaches `main` only
through `mise run gate` on the maintainer's Mac, which runs those, and a green
run on GitHub does not replace it.

The workflow follows the same Actions rules as the release workflow
([Releases](#releases)): the plain `pull_request` trigger, nothing
granted at the top and `contents: read` for the job, every action pinned
to a full commit SHA with its tag in a comment, `persist-credentials:
false` on the checkout, and no event field in a `run:` step. Check a
change with `zizmor .github/workflows/`.

## Rules

The working rules (privacy, devices, dependencies, history) are in
[`AGENTS.md`](AGENTS.md); they apply to people as much as to AI assistants.

## Commits

[Conventional Commits](https://www.conventionalcommits.org/) with a scope that
names the area:

```text
<type>(<scope>): <subject>

<body: why the change was needed>
```

- Types: `feat`, `fix`, `docs`, `refactor`, `perf`, `test`, `chore`, `build`,
  `ci`, `revert`.
- Scopes: the area changed, for example `engine`, `video`, `focus`, `remote`,
  `privacy`, `device`, `menu`, `roadmap`, `testing`. Multi-word scopes use
  kebab-case.
- Subject: imperative, lowercase, no trailing period, header at most 72
  characters.
- One commit, one reason.
- AI-authored commits carry a `Co-Authored-By:` trailer naming the model.

## Merging

Merge with a real merge commit (`git merge --no-ff`, or GitHub's "Create a
merge commit"). Do not squash or rebase-merge: the commit history records how
the work was built.

## Dependencies

PDF.js, the PDF reader's engine, is an npm package the build installs from
`Vendor/pdfjs/bun.lock` ([`Vendor/pdfjs/README.md`](Vendor/pdfjs/README.md)).
Dependabot (`.github/dependabot.yml`) checks it daily and opens a pull
request for a new release once the release is seven days old (`cooldown`).
It does the same for the actions the workflows pin, all in one pull
request. The mise version `ci.yml` passes to `jdx/mise-action` is moved by
hand.

- **A dependency PR merges through the gate like any branch:**
  `mise run gate -- origin/<the PR's branch>` (the gate fetches first). The
  gate's Release build installs the new lockfile and copies PDF.js into
  the app, and the package tests run; for a PDF.js update, also run
  `PDFReaderTests` in a simulator
  (`mise run ui:only -- --sim <udid> --build PDFReaderTests`) and read the
  release notes, since the reader's page uses PDF.js's API directly.
- **Never GitHub's merge button**, and never a squash.
- Other packages (the scripts' types, the phone panel) are updated by hand,
  each to a release at least seven days old.

## Releases

The version is `MARKETING_VERSION` in `Config/Version.xcconfig`. It started
at 0.1.0 and stays below 1.0, so breaking changes stay free. Nothing
bumps the build number (`CURRENT_PROJECT_VERSION`, 1): the commit in
`build-info.json` tells builds apart. `mise run lint:version` fails when the
xcconfig and `.release-please-manifest.json` name different versions, or
when the project file sets a version again (it would win over the xcconfig).

[release-please](https://github.com/googleapis/release-please) makes the
releases from the commit messages (`.github/workflows/release-please.yml`,
`release-please-config.json`). On each push to `main` it keeps one release
PR with the next version, `CHANGELOG.md` and the marked line of
`Config/Version.xcconfig`. Below 1.0, `fix` makes the next patch (0.1.1)
and `feat` the next minor (0.2.0); a breaking change (`!` or
`BREAKING CHANGE:`) also makes the next minor, never 1.0.0. The notes list
`feat`, `fix`, `perf` and `revert`. Merging the release PR tags the commit
`v<version>` and creates the GitHub release with that section as its notes.
Nothing is compiled.

- **A release PR merges through the gate like any branch:**
  `mise run gate -- origin/release-please--branches--main` (the gate
  fetches first), a real merge commit, never GitHub's merge button. Once
  the merge is pushed, GitHub marks the PR merged, and release-please's run
  on that push tags it and creates the release.
- **A full check first.** The gate refuses the release PR until
  `mise run full-check` has passed on `main`'s code; files under `docs/` and
  root Markdown files may have changed since. The record is
  `$WB_WORK_ROOT/full-check/passed` on the machine that ran it.
- **One release PR at a time.** Merge it, and wait for the workflow's run
  on `main` before merging anything else, or the next PR can start from a
  stale version.
- **The workflow does nothing while the repository is private.** At the
  public flip, in this order: check that `.release-please-manifest.json`
  says `0.1.0`; turn on "Allow GitHub Actions to create and approve pull
  requests" and keep the default workflow token read-only; create the
  first release by hand,
  `gh release create v0.1.0 --title v0.1.0 --notes "The first public release. The history before it is in git."`;
  set `UPDATE_FEED_URL` in `Config/App.xcconfig` to
  `https:/$()/api.github.com/repos/<owner>/<repo>/releases/latest` in its
  own commit. release-please then counts from the `v0.1.0` tag, and the
  release notes start there rather than at the first commit.
- **The workflow's hardening:** it grants nothing at the top, the job asks
  for `contents`, `pull-requests` and `issues` write only, it has no
  checkout, and the action is pinned to a full commit SHA with its tag in a
  comment. Check a change with `zizmor .github/workflows/`.
