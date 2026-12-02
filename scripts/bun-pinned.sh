#!/bin/sh
# Stops a task whose `bun` is not the Bun mise.toml pins. A shell that reads ~/.zshenv can put
# Homebrew's older Bun ahead of mise's on PATH even inside `mise run`; `bun install
# --frozen-lockfile` then fails with "lockfile had changes", or with no message at all
# (docs/testing.md, TypeScript scripts). The tasks that install or run Bun packages run this first.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
pinned=$(sed -n 's/^bun = "\(.*\)"$/\1/p' "$root/mise.toml")
found=$(bun --version 2>/dev/null || echo none)
[ "$found" = "$pinned" ] && exit 0
echo "bun-pinned: $(command -v bun || echo bun) is Bun $found, but mise.toml pins $pinned. Another Bun is first on PATH, as from a shell that reads ~/.zshenv: run the script with zsh -f, or put \"\$(mise where bun)/bin\" first on PATH (docs/testing.md, TypeScript scripts)." >&2
exit 1
