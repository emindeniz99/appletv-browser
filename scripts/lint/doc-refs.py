"""Fails when a setup doc names something the repository does not have: a `mise run` task that
mise.toml does not define, a repository path that is neither tracked nor one git ignores (a file
the doc tells you to make, such as Config/Local.xcconfig), or a link to a file or heading that is
gone.

docs/install-with-an-agent.md is a script an AI agent follows on someone else's Mac, after the
README hands it a one-line prompt. A renamed task, script or heading there does not fail any build;
it strands the agent halfway through an install. The README's install steps, AGENTS.md and
CONTRIBUTING.md have the same problem for a person or an agent working here, so they are checked
too. docs/testing.md is not: it names UI test classes as `BrowserUITests/<Class>`, which read as
paths.

Paths are read from code (inline and fenced) when their first part is a top-level entry of the
repository and they have a `/` or a `.`; a placeholder (`<…>`) or a glob is skipped. Links are
Markdown links to files in the repository, with a heading anchor when they have one.

    python -I scripts/lint/doc-refs.py      (mise run lint:doc-refs)
"""

import pathlib
import re
import subprocess
import sys
import tomllib

ROOT = pathlib.Path(__file__).resolve().parents[2]
DOCS = ("README.md", "AGENTS.md", "CONTRIBUTING.md", "docs/install-with-an-agent.md")

FENCE = re.compile(r"^\s*(```|~~~)")
INLINE_CODE = re.compile(r"`([^`\n]+)`")
TASK = re.compile(r"\bmise run ([A-Za-z0-9:_-]+)")
LINK = re.compile(r"\]\(([^)\s]+)\)")
HEADING = re.compile(r"^(#{1,6})\s+(.*?)\s*#*\s*$")
# What separates words in a command line: `"$(scripts/bundle-id.sh)"` gives scripts/bundle-id.sh.
SEPARATORS = re.compile(r"""[\s"'()$=,;|&]+""")


def git(root: pathlib.Path, *args: str) -> subprocess.CompletedProcess:
    return subprocess.run(["git", "-C", str(root), *args], capture_output=True, text=True)


def tracked(root: pathlib.Path) -> set[str]:
    """Tracked files, new ones git does not ignore, and every folder above one."""
    names = set()
    for name in git(root, "ls-files", "--cached", "--others", "--exclude-standard", "-z").stdout.split("\0"):
        if not name:
            continue
        parts = name.split("/")
        names.update("/".join(parts[:i]) for i in range(1, len(parts) + 1))
    return names


def tasks(root: pathlib.Path) -> set[str]:
    with open(root / "mise.toml", "rb") as file:
        return set(tomllib.load(file).get("tasks", {}))


def slug(text: str) -> str:
    """GitHub's anchor for a heading: lowercase, punctuation dropped, spaces to hyphens."""
    text = re.sub(r"`|\*\*|\[([^\]]*)\]\([^)]*\)", r"\1", text).strip().lower()
    return re.sub(r"\s", "-", re.sub(r"[^\w\s-]", "", text))


def lines_outside_fences(text: str) -> list[tuple[int, str, bool]]:
    """Each line with its number and whether it sits inside a fenced code block."""
    result, fenced = [], False
    for number, line in enumerate(text.splitlines(), 1):
        if FENCE.match(line):
            fenced = not fenced
            result.append((number, line, True))
            continue
        result.append((number, line, fenced))
    return result


def anchors(path: pathlib.Path) -> set[str]:
    found, seen = set(), {}
    for _, line, fenced in lines_outside_fences(path.read_text()):
        match = None if fenced else HEADING.match(line)
        if not match:
            continue
        base = slug(match.group(2))
        count = seen.get(base, 0)
        seen[base] = count + 1
        found.add(base if count == 0 else f"{base}-{count}")
    return found


def path_words(code: str, top: set[str]) -> list[str]:
    words = []
    for word in SEPARATORS.split(code):
        word = word.rstrip(".:").removeprefix("./")
        if not word or "<" in word or ">" in word or "*" in word:
            continue
        first = word.split("/")[0]
        if first in top and ("/" in word or "." in word):
            words.append(word.rstrip("/"))
    return words


def ignored(root: pathlib.Path, name: str) -> bool:
    """Ignored as a file or as a folder (`node_modules/`), whether or not it exists here."""
    return any(git(root, "check-ignore", "-q", "--no-index", n).returncode == 0 for n in (name, name + "/"))


def findings(root: pathlib.Path, docs: tuple[str, ...] = DOCS) -> list[str]:
    known = tracked(root)
    top = {name for name in known if "/" not in name}
    defined = tasks(root)
    found = []
    for doc in docs:
        doc_path = root / doc
        if not doc_path.is_file():
            found.append(f"{doc}: missing")
            continue
        for number, line, fenced in lines_outside_fences(doc_path.read_text()):
            codes = [line] if fenced else INLINE_CODE.findall(line)
            for code in codes:
                for task in TASK.findall(code):
                    if task not in defined:
                        found.append(f"{doc}:{number}: mise run {task}: no such task in mise.toml")
                for word in path_words(code, top):
                    if word not in known and not ignored(root, word):
                        found.append(f"{doc}:{number}: {word}: not in the repository")
            if fenced:
                continue
            for target in LINK.findall(line):
                if re.match(r"[a-z]+:", target):
                    continue
                file, _, anchor = target.partition("#")
                linked = (doc_path.parent / file if file else doc_path).resolve()
                try:
                    name = linked.relative_to(root.resolve()).as_posix()
                except ValueError:
                    found.append(f"{doc}:{number}: {target}: outside the repository")
                    continue
                if name not in known:
                    found.append(f"{doc}:{number}: {target}: no such file")
                elif anchor and linked.suffix == ".md" and anchor not in anchors(linked):
                    found.append(f"{doc}:{number}: {target}: no such heading in {name}")
    return found


def main() -> int:
    found = findings(ROOT)
    for finding in found:
        print(finding)
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
