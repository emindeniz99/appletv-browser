"""Fails on a bare `devlock run` outside scripts/lock.sh.

devlock is a lock tool for a machine that runs several builds or agents at once, and nothing needs
it. Until 2026-11-16 the tasks and scripts called it directly, so on a machine without it `mise
run test`, `mise run build:sim` and `mise run ui:only` failed with "command not found".
scripts/lock.sh runs `devlock run` when devlock is installed and the command directly when it is
not; every lock goes through it. Comment lines may name devlock; code and task lines may not.

    python -I scripts/lint/devlock-run.py      (mise run lint:devlock)
"""

import pathlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
WRAPPER = "scripts/lock.sh"
# The wrapper and its tests, and this lint and its tests, which name what they look for.
ALLOWED = {WRAPPER, "scripts/lock.test.mts", "scripts/lint/devlock-run.py", "scripts/lint/test_devlock_run.py"}
# Files that run: scripts, tasks, workflows. Docs say what runs; they are not checked.
SUFFIXES = {".sh", ".bash", ".zsh", ".py", ".mts", ".ts", ".js", ".mjs", ".cjs", ".toml", ".yml", ".yaml"}
# `devlock run …` in a shell line, or ("devlock", ["run", …]) / spawn('devlock', ['run', …]).
CALL = re.compile(r"""\bdevlock\s+run\b|["']devlock["']\s*,\s*\[?\s*["']run["']""")
COMMENT = ("#", "//", "/*", "*")


def findings(root: pathlib.Path, files: list[str]) -> list[str]:
    found = []
    for name in files:
        if name in ALLOWED or pathlib.PurePath(name).suffix not in SUFFIXES:
            continue
        path = root / name
        if not path.is_file():
            continue
        for number, line in enumerate(path.read_text(errors="replace").splitlines(), 1):
            if line.lstrip().startswith(COMMENT):
                continue
            if CALL.search(line):
                found.append(f"{name}:{number}: a bare devlock run; use {WRAPPER} run, which works without devlock")
    return found


def repository_files(root: pathlib.Path) -> list[str]:
    """Tracked files and new ones git does not ignore, so a file not yet added is checked too."""
    out = subprocess.run(
        ["git", "-C", str(root), "ls-files", "--cached", "--others", "--exclude-standard", "-z"],
        capture_output=True,
        check=True,
    ).stdout
    return [name for name in out.decode().split("\0") if name]


def main() -> int:
    found = findings(ROOT, repository_files(ROOT))
    for finding in found:
        print(finding)
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
