# The launch-flag lint does not read the packages

Status: fixed (ada81e11)

Found on 2026-12-03 by the security review of everything since `603f6ef`
([audit](../audits/2026-12-03-review-since-1116.md), L5), low. Nothing
uses the gap today.

## What happens

Two checks keep testing switches out of a build for other people
([`testing.md`](../testing.md), The distribution build):

- `scripts/lint/launch-flags.py` fails on a launch argument read outside
  `TestMode.swift`. It walks `Browser` and `TopShelf` only (`:30`).
- `scripts/lint/distribution-build.py` reads the built binaries for the
  flags that `docs/testing.md` lists.

A read of the process's arguments, or of its environment, added to
`Packages/BrowserCore/Sources` passes the first. If its flag is not in the
docs' table it passes the second too, and the switch ships unlisted. Both
packages already hold such code, under `#if !DISTRIBUTION`:
`BrowserCore/LaunchArguments.swift:19` and `BrowserRemote/RemotePorts.swift:26`.

A search of `Browser`, `TopShelf` and `Packages/BrowserCore/Sources` for
`ProcessInfo.processInfo.arguments`, `.environment`, `CommandLine.arguments`
and `getenv(` on main `00282b28` finds those reads and `TestMode.swift`'s
only.

## Suggested fix (small)

`launch-flags.py` also walks `Packages/BrowserCore/Sources`, with
`LaunchArguments.swift` and `RemotePorts.swift` as the files that may hold
such a read, and counts `ProcessInfo.processInfo.environment` and `getenv(`
as ways at the launch's input. `test_launch_flags.py` gets a package file
that reads an argument.

## Fix

`launch-flags.py` walks every `Packages/*/Sources` folder besides `Browser`
and `TopShelf`. The packages have no `EXCLUDED_SOURCE_FILE_NAMES`, so there
the lint asks for what keeps a read out of the distribution build: only
`LaunchArguments.swift` may touch the launch's input, and only inside
`#if !DISTRIBUTION` (or the `#else` of `#if DISTRIBUTION`).
`RemotePorts.swift` needs no exception: it names the key without the dash
and reads nothing. The environment (`ProcessInfo.processInfo.environment`,
`getenv(`) and any `CommandLine.` member count as launch input everywhere.

These tests in `test_launch_flags.py` failed on main: a package file that
reads an argument, the arguments or the environment; the reader without
its guard, or in the `#else` of `!DISTRIBUTION`; an environment read in the
app.

The class guard is `test_this_checkout_passes`. It runs the lint on the
real tree and checks that the walk reached `Packages`, so a folder that
drops out of the walk fails a test instead of passing in silence.
