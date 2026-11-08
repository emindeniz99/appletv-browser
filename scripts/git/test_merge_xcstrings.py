"""Tests for the String Catalog merge driver (merge-xcstrings.py), through real git merges.

Each case makes a scratch repository whose base is the app's own Localizable.xcstrings, changes it
on two branches the way Xcode and scripts/strings-sync.sh do, and merges. The first case is the
reason the driver exists: two branches adding neighbouring strings conflict under git's line
merge and must merge cleanly with the driver.
"""

import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
CATALOG = os.path.join(ROOT, "Browser", "Resources", "Localizable.xcstrings")
DRIVER = f"{sys.executable} -I {os.path.join(HERE, 'merge-xcstrings.py')} %O %A %B %P"
FILE = "Localizable.xcstrings"


def dump(value):
    return json.dumps(value, indent=2, separators=(",", " : "), ensure_ascii=False, sort_keys=True) + "\n"


def entry(turkish=None):
    value = {}
    if turkish is not None:
        value["localizations"] = {"tr": {"stringUnit": {"state": "translated", "value": turkish}}}
    return value


class MergeTests(unittest.TestCase):
    def setUp(self):
        with open(CATALOG, encoding="utf-8") as f:
            self.base = json.load(f)
        self.repo = tempfile.mkdtemp(prefix="merge-xcstrings-")
        self.git("init", "-q", "-b", "main")
        self.git("config", "user.email", "test@example.invalid")
        self.git("config", "user.name", "test")
        with open(os.path.join(self.repo, ".gitattributes"), "w") as f:
            f.write("*.xcstrings merge=xcstrings\n")
        self.commit(self.base, "base", add_all=True)

    def tearDown(self):
        shutil.rmtree(self.repo)

    def git(self, *args, check=True):
        return subprocess.run(["git", "-C", self.repo, *args], capture_output=True, text=True, check=check)

    def commit(self, catalog, message, add_all=False):
        with open(os.path.join(self.repo, FILE), "w", encoding="utf-8") as f:
            f.write(dump(catalog))
        self.git("add", "-A" if add_all else FILE)
        self.git("commit", "-q", "-m", message)

    def branch(self, name, change):
        self.git("checkout", "-q", "-b", name, "main")
        catalog = json.loads(json.dumps(self.base))
        change(catalog["strings"])
        self.commit(catalog, name)
        self.git("checkout", "-q", "main")

    def merge(self, with_driver):
        """Merges branch a into main (fast-forward), then b; returns the second merge's result."""
        self.git("merge", "-q", "a")
        config = ["-c", f"merge.xcstrings.driver={DRIVER}"] if with_driver else []
        result = subprocess.run(
            ["git", "-C", self.repo, *config, "merge", "--no-ff", "-m", "merge b", "b"],
            capture_output=True, text=True)
        with open(os.path.join(self.repo, FILE), encoding="utf-8") as f:
            return result, f.read()

    def first_key(self):
        return sorted(self.base["strings"])[0]

    def test_neighbouring_new_strings_merge_cleanly(self):
        # Two branches each add a string that sorts next to the other: the shape of every
        # Localizable.xcstrings conflict between agent branches.
        self.branch("a", lambda s: s.__setitem__("Zz merge test A", entry("Deneme A")))
        self.branch("b", lambda s: s.__setitem__("Zz merge test B", entry("Deneme B")))

        without, _ = self.merge(with_driver=False)
        self.assertNotEqual(without.returncode, 0, "git's line merge was expected to conflict")
        self.git("merge", "--abort")

        with_driver, text = self.merge(with_driver=True)
        self.assertEqual(with_driver.returncode, 0, with_driver.stdout + with_driver.stderr)
        merged = json.loads(text)
        self.assertIn("Zz merge test A", merged["strings"])
        self.assertIn("Zz merge test B", merged["strings"])
        self.assertEqual(len(merged["strings"]), len(self.base["strings"]) + 2)
        self.assertEqual(text, dump(merged), "the merge must be written the way Xcode writes it")

    def test_changes_to_different_fields_of_one_string_both_land(self):
        key = self.first_key()
        self.branch("a", lambda s: s[key].__setitem__("extractionState", "stale"))
        self.branch("b", lambda s: s[key].__setitem__("comment", "Shown in the menu"))
        result, text = self.merge(with_driver=True)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        merged = json.loads(text)["strings"][key]
        self.assertEqual(merged["extractionState"], "stale")
        self.assertEqual(merged["comment"], "Shown in the menu")

    def test_a_deletion_on_one_side_holds(self):
        key = self.first_key()
        self.branch("a", lambda s: s.pop(key))
        self.branch("b", lambda s: s.__setitem__("Zz merge test B", entry()))
        result, text = self.merge(with_driver=True)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        merged = json.loads(text)["strings"]
        self.assertNotIn(key, merged)
        self.assertIn("Zz merge test B", merged)

    def test_two_different_translations_of_one_string_stop_the_merge(self):
        # Picking either translation silently would lose the other: git must stop.
        self.branch("a", lambda s: s.__setitem__("Zz merge test", entry("Birinci")))
        self.branch("b", lambda s: s.__setitem__("Zz merge test", entry("İkinci")))
        result, _ = self.merge(with_driver=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Zz merge test > localizations > tr > stringUnit > value", result.stdout + result.stderr)
        self.assertIn(FILE, self.git("diff", "--name-only", "--diff-filter=U").stdout)


if __name__ == "__main__":
    unittest.main()
