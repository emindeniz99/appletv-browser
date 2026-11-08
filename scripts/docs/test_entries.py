"""Tests for scripts/docs/entries.py: the docs lint and the bug list.

Bugs and finished roadmap items are one file each so that branches stop editing the same lines of
BUGS.md and ROADMAP.md. These tests hold the lint to the ways that could quietly come back: a bug
written into BUGS.md again, a status nobody can read, a fix commit that does not exist, and a path
to a bug that was renamed or never written.
"""

import contextlib
import io
import os
import shutil
import subprocess
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import entries  # noqa: E402

BUGS_PAGE = "# Bugs\n\nOne file per bug in [`bugs/`](bugs/).\n"
ROADMAP = """# Roadmap

## Done

One file per item in [`roadmap/done/`](roadmap/done/).

## Later

### Candidates from the comparison (2026-11-08)

One file per candidate.

### Moved here by the owner

- Something the owner moved here.
"""


class LintTests(unittest.TestCase):
    def setUp(self):
        self.root = tempfile.mkdtemp(prefix="docs-entries-")
        self.git("init", "-q", "-b", "main")
        self.git("config", "user.email", "test@example.invalid")
        self.git("config", "user.name", "test")
        self.write("docs/BUGS.md", BUGS_PAGE)
        self.write("docs/ROADMAP.md", ROADMAP)
        self.write("docs/engine.md", "# Engine\n")
        self.write("docs/bugs/2026-11-08-menu-flash.md",
                   "# Menu buttons flashed white\n\nStatus: open\n\nSee [`engine.md`](../engine.md).\n")
        self.write("docs/roadmap/done/2026-11-08-profiles.md", "# Profiles\n\nEvery profile keeps its data.\n")
        self.write("docs/roadmap/candidates/c01-link-mode.md", "# C1: link mode\n\nArea: Input.\n")
        self.write("Browser/Menu.swift", "// White buttons (docs/bugs/2026-11-08-menu-flash.md).\n")
        self.commit()

    def tearDown(self):
        shutil.rmtree(self.root)

    def git(self, *args):
        return subprocess.run(["git", "-C", self.root, *args], capture_output=True, text=True, check=True).stdout

    def write(self, path, text):
        full = os.path.join(self.root, path)
        os.makedirs(os.path.dirname(full), exist_ok=True)
        with open(full, "w", encoding="utf-8") as f:
            f.write(text)

    def commit(self):
        self.git("add", "-A")
        self.git("commit", "-q", "--allow-empty", "-m", "state")
        return self.git("rev-parse", "--short", "HEAD").strip()

    def lint(self):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            status = entries.lint(self.root)
        return status, out.getvalue()

    def assertFinding(self, text):
        self.commit()
        status, out = self.lint()
        self.assertEqual(status, 1, "the lint passed")
        self.assertIn(text, out)

    def test_a_clean_tree_passes(self):
        self.assertEqual(self.lint(), (0, ""))

    def test_a_bug_written_into_bugs_md_fails(self):
        # The conflicts came from every branch appending to one page.
        self.write("docs/BUGS.md", BUGS_PAGE + "\n## Open\n\n### A new bug (2026-11-09)\n")
        self.assertFinding("a bug written into the page")

    def test_an_item_listed_under_done_fails(self):
        self.write("docs/ROADMAP.md", ROADMAP.replace("(roadmap/done/).\n", "(roadmap/done/).\n\n- New work.\n"))
        self.assertFinding("an item listed under '## Done'")

    def test_the_owner_list_under_later_is_not_a_candidate(self):
        # "Moved here by the owner" follows the candidates heading and keeps its list.
        self.commit()
        self.assertEqual(self.lint(), (0, ""))

    def test_a_bug_without_a_status_line_fails(self):
        self.write("docs/bugs/2026-11-09-no-status.md", "# Something broke\n\nIt broke.\n")
        self.assertFinding("third line is not 'Status: open'")

    def test_a_fix_commit_must_exist(self):
        self.write("docs/bugs/2026-11-09-fixed.md", "# Fixed thing\n\nStatus: fixed (abcdef1)\n")
        self.assertFinding("fixed by abcdef1, which is not a commit here")

    def test_a_real_fix_commit_passes(self):
        commit = self.commit()
        self.write("docs/bugs/2026-11-09-fixed.md", f"# Fixed thing\n\nStatus: fixed ({commit})\n")
        self.commit()
        self.assertEqual(self.lint(), (0, ""))

    def test_a_badly_named_bug_fails(self):
        self.write("docs/bugs/Menu Flash.md", "# Menu\n\nStatus: open\n")
        self.assertFinding("name is not YYYY-MM-DD-<slug>.md")

    def test_a_path_to_a_missing_bug_fails_wherever_it_is(self):
        self.write("Browser/Other.swift", "// See docs/bugs/2026-11-08-menu-flashes.md.\n")
        self.assertFinding("Browser/Other.swift:1: names docs/bugs/2026-11-08-menu-flashes.md")

    def test_an_anchor_into_the_old_page_fails(self):
        self.write("docs/engine.md", "[bug](BUGS.md#menu-buttons-flashed-white-2026-11-08)\n")
        self.assertFinding("links into BUGS.md")

    def test_a_broken_link_inside_a_bug_fails(self):
        self.write("docs/bugs/2026-11-08-menu-flash.md",
                   "# Menu buttons flashed white\n\nStatus: open\n\nSee [`engine.md`](engine.md).\n")
        self.assertFinding("link to engine.md, which does not exist")

    def test_a_candidate_titled_with_another_number_fails(self):
        self.write("docs/roadmap/candidates/c02-game-controllers.md", "# C3: game controllers\n")
        self.assertFinding("does not start '# C2: '")


class ListTests(unittest.TestCase):
    def test_open_lists_only_open_bugs(self):
        root = tempfile.mkdtemp(prefix="docs-entries-")
        try:
            os.makedirs(os.path.join(root, "docs/bugs"))
            for name, status in (("2026-11-07-old-fix.md", "fixed (abcdef1)"), ("2026-11-08-still-here.md", "open")):
                with open(os.path.join(root, "docs/bugs", name), "w") as f:
                    f.write(f"# {name}\n\nStatus: {status}\n")
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                entries.list_bugs(root, only_open=True)
            self.assertIn("still-here", out.getvalue())
            self.assertNotIn("old-fix", out.getvalue())
        finally:
            shutil.rmtree(root)


if __name__ == "__main__":
    unittest.main()
