"""Fails on a phone-remote e2e check that proves "nothing happened" by waiting a fixed time.

A check that waits for something to happen fails late on a busy Mac, which is safe. A check that
waits a fixed time for something not to happen passes when the thing happens after it looked:
under load a refused message the TV wrongly accepted could act a second later, and the check had
already passed (docs/bugs/2026-11-21-e2e-refusal-checks-pass-under-load.md). Such a check needs
the TV's own answer (a notice, a close code, its log's `Refused:` line) or a barrier: a later
message on the same connection whose effect it waits for, which the TV handles after the first.
Where neither exists (a second connection, a handshake WebKit leaves pending), the wait goes
through `fixedWait` (scripts/remote/channel.mts), so the check's line says it rested on one.

Two shapes are findings in scripts/remote/e2e*.mts:
- a bare `await sleep(<ms>);` (or `await new Promise((done) => setTimeout(done, <ms>));`) as the
  code line right before a `check(` call;
- `(await <name>) === null` inside a `check(` call: an answer that must not come within the
  waiting time of a promise made earlier.

    python -I scripts/lint/refusal-checks.py      (mise run lint:refusals)
"""

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
FOLDER = "scripts/remote"
SLEEP = re.compile(r"^\s*await (sleep\([\w.]+\)|new Promise\(\(done\) => setTimeout\(done, [\w.]+\)\));\s*$")
CHECK = re.compile(r"(?<![\w.])check\(")
NO_ANSWER = re.compile(r"\(await [\w.]+\) === null")
COMMENT = ("//", "/*", "*")


def scripts(root: pathlib.Path) -> list[pathlib.Path]:
    return sorted(path for path in (root / FOLDER).glob("e2e*.mts") if not path.name.endswith(".test.mts"))


def statement(lines: list[str], start: int) -> str:
    """The `check(` call from `start` on, up to the line where its parentheses close (at most 8)."""
    text = ""
    depth = 0
    for line in lines[start : start + 8]:
        text += line + "\n"
        depth += line.count("(") - line.count(")")
        if depth <= 0:
            break
    return text


def findings(root: pathlib.Path, files: list[pathlib.Path]) -> list[str]:
    found = []
    for path in files:
        name = path.relative_to(root).as_posix()
        lines = path.read_text(errors="replace").splitlines()
        for index, line in enumerate(lines):
            code = line.strip()
            if code.startswith(COMMENT) or not CHECK.search(code) or code.startswith(("function ", "async function ")):
                continue
            before = next(
                (lines[i] for i in range(index - 1, -1, -1) if lines[i].strip() and not lines[i].strip().startswith(COMMENT)),
                "",
            )
            if SLEEP.match(before):
                found.append(
                    f"{name}:{index + 1}: a check right after a fixed wait; wait for the TV's answer or a barrier, "
                    "or say it is a fixed wait with fixedWait()"
                )
            if NO_ANSWER.search(statement(lines, index)):
                found.append(
                    f"{name}:{index + 1}: a check that an answer did not come within a wait; prove the refusal "
                    "(the TV's answer, its log) or wait for a barrier"
                )
    return found


def main() -> int:
    found = findings(ROOT, scripts(ROOT))
    for finding in found:
        print(finding)
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
