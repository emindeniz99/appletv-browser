"""Checks that every view with `tvOnly.` identifiers is a question the phone remote knows is up.

A control whose accessibility identifier starts with `tvOnly.` is the Siri Remote's alone: no
paired phone lists or presses it (`AgentSnapshot.Element.isTVOnly`). The prefix alone did not
keep the install sheet's buttons off a phone's screen list
(docs/bugs/2026-12-04-phone-screen-list-shows-tv-only-sheet.md), so while such a question is up
the phones get no control at all and their commands answer `busy`: `PhoneRemote.isAsking`, which
knows a question in one of three ways. The view that holds each `tvOnly.` identifier must be on
screen through one of them:

- it is marked `.tvOnlyQuestion()` (the install sheets);
- `TVQuestions.present(…, tvOnly: true)` presents it (Browser/UI/TVQuestions.swift);
- `PhoneRemote` presents it while it holds it in `approvalQuestions` or `sharePrompt`
  (Browser/Remote/PhoneRemote.swift).

A lone TV-only control on a screen the phones may list (a switch on a settings page) goes into
tv-only.allow, `path | identifier`, with the reason in a comment above it. An entry that matches
nothing any more is a finding too.

    python -I scripts/lint/tv-only.py      (mise run lint:tv-only)
"""

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
ALLOW = pathlib.Path(__file__).with_name("tv-only.allow")
TV_QUESTIONS = "Browser/UI/TVQuestions.swift"
PHONE_REMOTE = "Browser/Remote/PhoneRemote.swift"

IDENTIFIER = re.compile(r'accessibilityIdentifier\(\s*"(tvOnly\.[^"]*)"')
# A type declared at the top level of a file (no indentation).
TOP_LEVEL = re.compile(r"^(?:@\w+\s+)*(?:(?:private|fileprivate|public|internal|final)\s+)*"
                       r"(?:struct|class|enum|extension|actor)\s+(\w+)")
MARK = ".tvOnlyQuestion()"


def code(line: str) -> str:
    """The line without a trailing // comment."""
    return line.split("//", 1)[0]


def types(lines: list[str]) -> list[tuple[str, int, int]]:
    """(name, first line index, end index) of each top-level declaration."""
    starts = [(i, m.group(1)) for i, line in enumerate(lines) if (m := TOP_LEVEL.match(line))]
    return [(name, start, starts[k + 1][0] if k + 1 < len(starts) else len(lines))
            for k, (start, name) in enumerate(starts)]


def identifiers(lines: list[str]) -> list[tuple[int, str, str | None, bool]]:
    """(line number, identifier, the top-level type around it, whether that type is marked)."""
    spans = types(lines)
    found = []
    for number, line in enumerate(lines, 1):
        for match in IDENTIFIER.finditer(code(line)):
            span = next(((name, start, end) for name, start, end in spans if start < number <= end), None)
            marked = bool(span) and any(MARK in code(rest) for rest in lines[span[1]:span[2]])
            found.append((number, match.group(1), span[0] if span else None, marked))
    return found


def tv_only_presents(text: str) -> set[str]:
    """The views `present(<view>(…), in: browser, tvOnly: true)` presents (comments dropped): a call
    with `tvOnly: false`, or none, does not count."""
    flat = "\n".join(code(line) for line in text.splitlines())
    starts = [m for m in re.finditer(r"\bpresent\(\s*([A-Z]\w*)\s*\(", flat)]
    names = set()
    for k, match in enumerate(starts):
        end = starts[k + 1].start() if k + 1 < len(starts) else len(flat)
        if re.search(r"tvOnly:\s*true\s*\)", flat[match.start():end]):
            names.add(match.group(1))
    return names


def presented(sources: dict[str, str]) -> set[str]:
    """The views the phone remote knows are up while they are on screen, other than marked ones."""
    names = set()
    # TVQuestions' `present(<view>, in: browser, tvOnly: true)`; a `tvOnly: false` call does not count.
    names |= tv_only_presents(sources.get(TV_QUESTIONS, ""))
    # PhoneRemote's questions: a hosting controller whose view it keeps in `approvalQuestions` or
    # `sharePrompt` until it is answered.
    phone = sources.get(PHONE_REMOTE, "")
    for function in re.split(r"\n\s*(?:private |fileprivate )?func ", phone):
        if re.search(r"approvalQuestions\[[^\]]+\]\s*=|sharePrompt\s*=\s*\(", function):
            names |= set(re.findall(r"UIHostingController\(\s*rootView:\s*([A-Z]\w*)\s*\(", function))
    return names


def load_allowlist(text: str) -> list[tuple[int, str, str]]:
    """(line number, path, identifier) for each entry."""
    entries = []
    for number, line in enumerate(text.splitlines(), 1):
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        path, _, rest = line.partition("|")
        entries.append((number, path.strip(), rest.strip()))
    return entries


def problems(sources: dict[str, str], allow_text: str) -> list[str]:
    """Each `tvOnly.` identifier in a view the phone remote does not know is up, and each unused entry."""
    known = presented(sources)
    unused = load_allowlist(allow_text)
    out = []
    for relative in sorted(sources):
        for number, identifier, owner, marked in identifiers(sources[relative].splitlines()):
            if marked or owner in known:
                continue
            entry = next((e for e in unused if e[1] == relative and e[2] == identifier), None)
            if entry:
                unused.remove(entry)
                continue
            out.append(
                f"{relative}:{number}: `{identifier}` in {owner or 'no type'}, which the phone remote does not "
                "know is up: while it shows, a phone would still get the screen's other controls. Mark the view "
                f"`{MARK}`, present it with `TVQuestions.present(…, tvOnly: true)`, or list a lone control on a "
                "screen the phones may list in scripts/lint/tv-only.allow with the reason")
    for number, path, identifier in unused:
        out.append(f"scripts/lint/tv-only.allow:{number}: matches nothing now: {path} | {identifier}")
    return out


def main() -> int:
    sources = {
        str(path.relative_to(ROOT)): path.read_text(encoding="utf-8")
        for path in sorted((ROOT / "Browser").rglob("*.swift"))
    }
    found = problems(sources, ALLOW.read_text(encoding="utf-8") if ALLOW.exists() else "")
    for line in found:
        print(line)
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
