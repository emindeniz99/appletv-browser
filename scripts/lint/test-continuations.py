"""Fails on a package test that waits in a continuation which cancellation cannot resume.

Swift Testing ends a test at its `.timeLimit` by cancelling it, then waits for the test's tasks. A
task suspended in `withCheckedContinuation` that nothing resumes never ends, so the run hangs past
the limit: on 2026-12-17 one hung 7 minutes past a 1-minute limit (docs/testing.md, Timing in
tests). A stand-in for a callback that never comes resumes on cancellation instead: its
continuation sits in the operation of `withTaskCancellationHandler`, whose `onCancel` resumes it,
as `ProfileLeaveTests` and `DeadlineTests` do. A callback the code answers before it returns is
read at once, without a continuation.

It looks at each `with(Checked|Unsafe)(Throwing)Continuation` in Packages/*/Tests and passes it when
it is inside the operation block of a `withTaskCancellationHandler` (on the same line, or opened on
an earlier line and not yet closed). A deliberate one carries `// continuation-ok: <why>` on its
line or the line above.

The same hang comes from a limit the time limit cannot cut short: `Deadline.wait` ignores
cancellation, so a test that hands it a day waits a day when Deadline breaks. In a file with a
`.timeLimit(.minutes(N))`, a duration literal (`.seconds(86_400)`, `.seconds(1_800)`) of N minutes or
more fails; a deliberate one carries `// time-limit-ok: <why>`.

    python -I scripts/lint/test-continuations.py      (mise run lint:test-continuations)
"""

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
CONTINUATION = re.compile(r"\bwith(?:Checked|Unsafe)(?:Throwing)?Continuation\b")
HANDLER = re.compile(r"\bwithTaskCancellationHandler\b")
STRING = re.compile(r'"(?:[^"\\]|\\.)*"')
OPT_OUT = re.compile(r"//\s*continuation-ok:\s*\S")
TIME_LIMIT = re.compile(r"\.timeLimit\(\s*\.minutes\(\s*([\d_]+)\s*\)")
DURATION = re.compile(r"\.(milliseconds|seconds|minutes|hours)\(\s*([\d_]+(?:\.\d+)?)\s*\)")
SECONDS = {"milliseconds": 0.001, "seconds": 1, "minutes": 60, "hours": 3600}
LIMIT_OPT_OUT = re.compile(r"//\s*time-limit-ok:\s*\S")


def code(line: str) -> str:
    """The line without its string literals and its comment, so neither counts as a brace or a call."""
    return STRING.sub('""', line).split("//", 1)[0]


def findings(text: str) -> list[int]:
    """The line numbers of continuations outside a cancellation handler's operation, opted-out ones left out."""
    lines = text.splitlines()
    # The brace depth at the start of each line, and the depth inside each handler's operation block
    # that is still open.
    depth = 0
    open_handlers: list[int] = []
    # A handler named whose operation block has not opened yet (`withTaskCancellationHandler(` and
    # `operation: {` on the next line).
    awaiting_block = False
    found = []
    for index, line in enumerate(lines):
        body = code(line)
        handler_at = HANDLER.search(body)
        continuation_at = CONTINUATION.search(body)
        if continuation_at:
            # Inside when a handler's operation opened earlier on this line, or on an earlier line and
            # is still open.
            same_line = handler_at is not None and handler_at.start() < continuation_at.start() and "{" in body[handler_at.end() : continuation_at.start()]
            inside = same_line or any(depth >= opened for opened in open_handlers)
            opted_out = OPT_OUT.search(line) or (index > 0 and OPT_OUT.search(lines[index - 1]))
            if not inside and not opted_out:
                found.append(index + 1)
        # Walk the braces: a handler's operation is the first block opened after its name.
        start = handler_at.end() if handler_at else 0
        awaiting_block = awaiting_block or handler_at is not None
        for position, character in enumerate(body):
            if character == "{":
                depth += 1
                if awaiting_block and position >= start:
                    open_handlers.append(depth)
                    awaiting_block = False
            elif character == "}":
                open_handlers = [opened for opened in open_handlers if opened < depth]
                depth -= 1
    return found


def long_limits(text: str) -> list[int]:
    """The line numbers of duration literals at or past the file's shortest time limit, opted-out ones left out."""
    lines = text.splitlines()
    limits = [int(minutes.replace("_", "")) * 60 for line in lines for minutes in TIME_LIMIT.findall(code(line))]
    if not limits:
        return []
    found = []
    for index, line in enumerate(lines):
        body = code(line)
        if TIME_LIMIT.search(body):
            continue
        if not any(float(amount.replace("_", "")) * SECONDS[unit] >= min(limits) for unit, amount in DURATION.findall(body)):
            continue
        if LIMIT_OPT_OUT.search(line) or (index > 0 and LIMIT_OPT_OUT.search(lines[index - 1])):
            continue
        found.append(index + 1)
    return found


def main() -> int:
    found = []
    for path in sorted(ROOT.glob("Packages/*/Tests/**/*.swift")):
        text = path.read_text(encoding="utf-8")
        for number in findings(text):
            found.append((
                path, number,
                "a continuation outside withTaskCancellationHandler holds the run past the suite's time limit "
                "when nothing resumes it; resume it in onCancel, read a callback that answers at once without "
                "one, or mark it `// continuation-ok: <why>`"))
        for number in long_limits(text):
            found.append((
                path, number,
                "a duration as long as the time limit or longer: a wait that ignores cancellation (Deadline.wait) "
                "runs past the limit when the code breaks; use one below it, or mark it `// time-limit-ok: <why>`"))
    for path, number, why in sorted(found):
        print(f"{path.relative_to(ROOT)}:{number}: {why} (scripts/lint/test-continuations.py)")
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
