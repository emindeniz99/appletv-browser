"""Bugs and roadmap items as one file each (docs/BUGS.md, docs/ROADMAP.md).

One file per bug (docs/bugs/), finished roadmap item (docs/roadmap/done/) and comparison candidate
(docs/roadmap/candidates/), so branches that record different ones never edit the same lines.
    python -I scripts/docs/entries.py bugs [--open]            list the bugs, newest first
    python -I scripts/docs/entries.py roadmap [done|candidates] list finished items and candidates
    python -I scripts/docs/entries.py lint                     the rules below; exit 1 on a finding
The lint (`mise run lint:docs`): names and first lines; a bug's status line, and that each fixed
commit exists; no entry written back into BUGS.md or ROADMAP.md's Done or candidates; every path
to one of these files anywhere in the repository exists; the links inside them resolve.
"""

import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
BUGS, DONE, CANDIDATES = "docs/bugs", "docs/roadmap/done", "docs/roadmap/candidates"
DATED_NAME = re.compile(r"^(\d{4})-(\d{2})-(\d{2})-[a-z0-9]+(?:-[a-z0-9]+)*\.md$")
CANDIDATE_NAME = re.compile(r"^c(\d{2})-[a-z0-9]+(?:-[a-z0-9]+)*\.md$")
STATUS = re.compile(r"^Status: (open|closed|fixed \(([0-9a-f]{7,40}(?:, [0-9a-f]{7,40})*)\))$")
# A path to one of the files, from anywhere: docs/bugs/<name>.md, ../bugs/<name>.md and the like.
REFERENCE = re.compile(r"(bugs|roadmap/done|roadmap/candidates)/([A-Za-z0-9_.-]+\.md)\b")
# An anchor into BUGS.md from before the split (spelt in two parts so this file holds none).
OLD_ANCHOR = "BUGS.md" + "#"
LINK = re.compile(r"\]\((?!https?:|mailto:|#)([^)\s#]+)")


def read(root, path):
    with open(os.path.join(root, path), encoding="utf-8") as f:
        return f.read()


def entries(root, folder):
    path = os.path.join(root, folder)
    return sorted(n for n in os.listdir(path) if not n.startswith(".")) if os.path.isdir(path) else []


def bug(root, name):
    lines = read(root, f"{BUGS}/{name}").split("\n")
    title = lines[0][2:] if lines[0].startswith("# ") else lines[0]
    status = lines[2][len("Status: "):] if len(lines) > 2 and lines[2].startswith("Status: ") else "?"
    return title, status


def list_bugs(root, only_open):
    for name in reversed(entries(root, BUGS)):
        title, status = bug(root, name)
        if only_open and status != "open":
            continue
        print(f"{status.split(' ')[0]:<7} {name[:10]}  {title}\n        {BUGS}/{name}")


def list_roadmap(root, which):
    for folder in [f for f, w in ((DONE, "done"), (CANDIDATES, "candidates")) if which in (None, w)]:
        print(f"{folder}/")
        for name in entries(root, folder):
            first = read(root, f"{folder}/{name}").split("\n")[0]
            print(f"  {name:<55} {first[2:]}")


# This lint's own tests name made-up bug and candidate files on purpose; they are fixtures, not links.
FIXTURE_FILES = {"scripts/docs/test_entries.py"}


def tracked_files(root):
    try:
        out = subprocess.run(["git", "-C", root, "ls-files"], capture_output=True, text=True, check=True).stdout
        files = [p for p in out.split("\n") if p]
    except (OSError, subprocess.CalledProcessError):
        files = [os.path.relpath(os.path.join(d, n), root) for d, _, ns in os.walk(root) for n in ns]
    return [p for p in files if p not in FIXTURE_FILES]


def commit_exists(root, commit):
    result = subprocess.run(["git", "-C", root, "cat-file", "-e", f"{commit}^{{commit}}"], capture_output=True)
    return result.returncode == 0


def section(text, heading):
    """The lines under a `## `/`### ` heading, up to the next heading of the same or a higher level."""
    lines, level, out = text.split("\n"), heading.split(" ")[0], None
    for line in lines:
        if out is not None:
            m = re.match(r"^(#+) ", line)
            if m and len(m.group(1)) <= len(level):
                break
            out.append(line)
        elif line == heading:
            out = []
    return out or []


def lint(root):
    findings = []

    def finding(path, why):
        findings.append(f"{path}: {why}")

    bugs_page = read(root, "docs/BUGS.md")
    for number, line in enumerate(bugs_page.split("\n"), 1):
        if re.match(r"^#{2,} ", line):
            finding(f"docs/BUGS.md:{number}", f"a bug written into the page ({line!r}); it goes in {BUGS}/")
    roadmap = read(root, "docs/ROADMAP.md")
    for heading, folder in (("## Done", DONE), ("### Candidates from the comparison (2026-11-08)", CANDIDATES)):
        if any(re.match(r"^(- |\d+[a-z]?\. )", line) for line in section(roadmap, heading)):
            finding("docs/ROADMAP.md", f"an item listed under {heading!r}; it goes in {folder}/")

    for name in entries(root, BUGS):
        path = f"{BUGS}/{name}"
        if not DATED_NAME.match(name):
            finding(path, "name is not YYYY-MM-DD-<slug>.md")
        lines = read(root, path).split("\n")
        if not lines[0].startswith("# "):
            finding(path, "first line is not '# <title>'")
        status = STATUS.match(lines[2]) if len(lines) > 2 and lines[1] == "" else None
        if not status:
            finding(path, "third line is not 'Status: open', 'Status: closed' or 'Status: fixed (<commit>)'")
        elif status.group(2):
            for commit in status.group(2).split(", "):
                if not commit_exists(root, commit):
                    finding(path, f"fixed by {commit}, which is not a commit here")
    for folder, pattern in ((DONE, DATED_NAME), (CANDIDATES, CANDIDATE_NAME)):
        for name in entries(root, folder):
            path = f"{folder}/{name}"
            match = pattern.match(name)
            if not match:
                finding(path, "name is not " + ("YYYY-MM-DD-<slug>.md" if folder == DONE else "cNN-<slug>.md"))
            first = read(root, path).split("\n")[0]
            if not first.startswith("# "):
                finding(path, "first line is not '# <title>'")
            elif folder == CANDIDATES and match and not first.startswith(f"# C{int(match.group(1))}: "):
                finding(path, f"first line does not start '# C{int(match.group(1))}: '")

    for folder in (BUGS, DONE, CANDIDATES):
        for name in entries(root, folder):
            for target in LINK.findall(read(root, f"{folder}/{name}")):
                if not os.path.exists(os.path.normpath(os.path.join(root, folder, target))):
                    finding(f"{folder}/{name}", f"link to {target}, which does not exist")

    names = {f: set(entries(root, f"docs/{f}")) for f in ("bugs", "roadmap/done", "roadmap/candidates")}
    for path in tracked_files(root):
        try:
            text = read(root, path)
        except (UnicodeDecodeError, IsADirectoryError, FileNotFoundError):
            continue
        for number, line in enumerate(text.split("\n"), 1):
            for folder, name in REFERENCE.findall(line):
                if name not in names[folder]:
                    finding(f"{path}:{number}", f"names docs/{folder}/{name}, which does not exist")
            if OLD_ANCHOR in line:
                finding(f"{path}:{number}", "links into BUGS.md, which holds no bugs; name the file in docs/bugs/")
    for line in findings:
        print(line)
    return 1 if findings else 0


def main(argv):
    root = os.environ.get("WB_DOCS_ROOT", ROOT)
    command = argv[1] if len(argv) > 1 else ""
    if command == "bugs" and argv[2:] in ([], ["--open"]):
        list_bugs(root, argv[2:] == ["--open"])
    elif command == "roadmap" and argv[2:] in ([], ["done"], ["candidates"]):
        list_roadmap(root, argv[2] if len(argv) > 2 else None)
    elif command == "lint" and len(argv) == 2:
        return lint(root)
    else:
        print("usage: entries.py bugs [--open] | roadmap [done|candidates] | lint", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
