"""Tests for bun-installs.py: two tasks of one `mise run` that install the same folder race, and
the second install deletes files the first one's dependants are already reading (CI run
47507774454 lost lucide-react's icons that way)."""

import importlib.util
import pathlib
import tempfile
import unittest

spec = importlib.util.spec_from_file_location("bun_installs", pathlib.Path(__file__).with_name("bun-installs.py"))
bun_installs = importlib.util.module_from_spec(spec)
spec.loader.exec_module(bun_installs)

PANEL = "bun install --cwd Packages/BrowserCore/PhonePanel --frozen-lockfile --silent"


def checkout(mise: str) -> pathlib.Path:
    root = pathlib.Path(tempfile.mkdtemp())
    (root / "mise.toml").write_text(mise)
    return root


class BunInstallsTests(unittest.TestCase):
    def test_the_repository_passes(self):
        self.assertEqual(bun_installs.findings(bun_installs.ROOT), [])

    def test_two_tasks_installing_one_folder_fail(self):
        # The shape main had before 2026-12-05: lint:ts and lint:loader each installed the panel.
        root = checkout(
            f'[tasks."lint:ts"]\nrun = ["{PANEL}", "bun check -p x"]\n\n'
            f'[tasks."lint:loader"]\nrun = ["{PANEL}", "bun scripts/remote/loader.mts --check"]\n'
        )
        found = bun_installs.findings(root)
        self.assertEqual(len(found), 1)
        self.assertIn("Packages/BrowserCore/PhonePanel", found[0])
        self.assertIn("lint:loader, lint:ts", found[0])

    def test_one_install_task_the_others_depend_on_passes(self):
        root = checkout(
            f'[tasks."deps:panel"]\nrun = ["sh scripts/bun-pinned.sh", "{PANEL}"]\n\n'
            '[tasks."lint:ts"]\ndepends = ["deps:panel"]\nrun = "bun check -p x"\n\n'
            '[tasks."lint:loader"]\ndepends = ["deps:panel"]\nrun = "bun scripts/remote/loader.mts --check"\n'
        )
        self.assertEqual(bun_installs.findings(root), [])

    def test_different_folders_pass(self):
        root = checkout(
            '[tasks.a]\nrun = "bun install --cwd scripts --frozen-lockfile"\n\n'
            '[tasks.b]\nrun = "bun install --cwd Vendor/pdfjs --frozen-lockfile"\n'
        )
        self.assertEqual(bun_installs.findings(root), [])

    def test_the_spellings_of_one_folder_are_one_folder(self):
        # --cwd=, a trailing slash and no --cwd at all (the repository root) are each caught.
        root = checkout(
            '[tasks.a]\nrun = "bun install --cwd=scripts/"\n\n'
            '[tasks.b]\nrun = "bun install --cwd scripts"\n\n'
            '[tasks.c]\nrun = "bun install"\n\n'
            '[tasks.d]\nrun = "bun install --frozen-lockfile"\n'
        )
        self.assertEqual(len(bun_installs.findings(root)), 2)

    def test_a_task_that_installs_twice_is_not_a_race(self):
        root = checkout(f'[tasks.a]\nrun = ["{PANEL}", "{PANEL}"]\n')
        self.assertEqual(bun_installs.findings(root), [])


if __name__ == "__main__":
    unittest.main()
