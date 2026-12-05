# CI's lint:loader lost Lucide's icons to a second panel install

Status: fixed (66bf8093)

Found on 2026-12-05 in CI run 47507774454 on main. A bug in the lint
tasks, not in the app.

## What happened

The Lint step failed with `File not found
".../PhonePanel/node_modules/lucide-react/dist/esm/icons/x.mjs"`, and the
same for `shield-check`, `settings` and `arrow-left`: the four icons the
panel imports. Run 47507647886, a minute earlier on the same lockfile,
passed, and so did `mise run gate` on the Mac.

## Cause

`lint:ts` and `lint:loader` each ran `bun install --cwd
Packages/BrowserCore/PhonePanel`, and `mise run lint` runs its tasks at
once. In the failing run `lint:loader`'s install started at 10:14:56,
`lint:ts`'s at 10:14:58, before the first had finished; `lint:loader`'s
bundle started at 10:15:02 while the second install was still writing,
and found the icon files gone. In the passing run the second install
started a second before the first ended, and the bundle took 0.2 s.

On a checkout that had installed before, both installs have nothing to
do, so the gate and local lint never race. lucide-react 1.82.0 is not at
fault: its `dist/esm/icons/x.mjs` is there after an install.

Reproduced on the Mac with an empty `node_modules` and an empty Bun
cache: a second `bun install` started 0.5 to 0.7 s after the first
deleted `x.mjs` after it had appeared in 6 of 9 runs; one install alone,
in 3 runs, never did.

## Fix

One task, `deps:panel`, installs the panel's packages (after
`scripts/bun-pinned.sh`, which the two lint tasks had skipped), and
`lint:ts`, `lint:loader` and `loader` depend on it. mise runs a
dependency once per run, so nothing writes `PhonePanel/node_modules`
while a bundle reads it.

### The class

`lint:bun-installs` (`scripts/lint/bun-installs.py`, tests in
`scripts/lint/test_bun_installs.py`) fails when two mise tasks install
the same folder. On the old `mise.toml` it names `lint:loader`,
`lint:ts` and `loader`.
