"""Fails when two mise tasks install the same Bun package folder.

mise runs the tasks of one `mise run` at once, each dependency only once. When lint:ts and
lint:loader each ran `bun install --cwd Packages/BrowserCore/PhonePanel`, the second install
deleted and rewrote files in PhonePanel/node_modules while lint:loader was already bundling from
it. On a fresh CI checkout the bundle then failed with `File not found
.../lucide-react/dist/esm/icons/x.mjs` (run 47507774454, 2026-12-05); a checkout that had
installed before never noticed, as both installs had nothing to do
(docs/bugs/2026-12-05-panel-install-race.md). So each folder is installed by one `deps:*`-style
task that the others depend on.

    python -I scripts/lint/bun-installs.py      (mise run lint:bun-installs)
"""

import pathlib
import shlex
import sys
import tomllib

ROOT = pathlib.Path(__file__).resolve().parents[2]


def install_folder(command: str) -> str | None:
    """The folder a `bun install` command installs into, or None for any other command."""
    words = shlex.split(command)
    if words[:2] != ["bun", "install"]:
        return None
    for index, word in enumerate(words):
        if word == "--cwd" and index + 1 < len(words):
            return words[index + 1].rstrip("/")
        if word.startswith("--cwd="):
            return word.removeprefix("--cwd=").rstrip("/")
    return "."


def findings(root: pathlib.Path) -> list[str]:
    with open(root / "mise.toml", "rb") as file:
        tasks = tomllib.load(file).get("tasks", {})
    installers: dict[str, set[str]] = {}
    for name, task in tasks.items():
        run = task.get("run", []) if isinstance(task, dict) else task
        for command in [run] if isinstance(run, str) else run:
            folder = install_folder(command)
            if folder is not None:
                installers.setdefault(folder, set()).add(name)
    return [
        f"mise.toml: {folder} is installed by {', '.join(sorted(names))}; install it in one task the others depend on"
        for folder, names in sorted(installers.items())
        if len(names) > 1
    ]


def main() -> int:
    result = findings(ROOT)
    for finding in result:
        print(finding)
    return 1 if result else 0


if __name__ == "__main__":
    sys.exit(main())
