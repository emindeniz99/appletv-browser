# The launch-flag lint does not read the packages

Status: open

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
