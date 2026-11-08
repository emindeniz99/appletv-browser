# Contributing

## Build and test

- Build: [`README.md`](README.md#build-and-install).
- Tests, the simulator, the Apple TV and diagnosing a site:
  [`docs/testing.md`](docs/testing.md).
- Before a commit: the package tests pass, the Release build succeeds, and
  both lints print nothing (`xcrun swift-format lint --recursive` over
  `Browser Shared TopShelf Packages scripts BrowserUITests`, and
  `scripts/lint/concurrency-callbacks.py`).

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
