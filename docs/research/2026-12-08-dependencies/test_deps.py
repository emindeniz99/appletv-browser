"""Tests for deps.py: that every kind of pin is found, that a library vendored without an entry is
reported instead of missed, and that the seven-day rule (AGENTS.md) is applied to release dates.

    python -I -m unittest discover -s docs/research/2026-12-08-dependencies
"""

import datetime
import pathlib
import subprocess
import sys
import tempfile
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import deps  # noqa: E402

NOW = datetime.datetime(2026, 12, 8, 12, 0, tzinfo=datetime.UTC)


def days_ago(n):
    return NOW - datetime.timedelta(days=n)


FIXTURE = {
    "mise.toml": '[tools]\nbun = "1.4.5"\nuv = "0.13.6"\n',
    ".xcode-version": "27.2\n",
    ".python-version": "3.14.10\n",
    ".github/workflows/ci.yml": (
        "jobs:\n  check:\n    runs-on: xcode-27\n    steps:\n"
        "      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1\n"
        "      - uses: jdx/mise-action@924e7c586e33d7d4bae9c14e26c5d22e2beb6e78 # v5.3.0\n"
        "        with:\n          version: 2026.11.14\n"
    ),
    "Vendor/Lib/Package.swift": (
        '.package(url: "https://github.com/gumob/PunycodeSwift.git", exact: "3.0.0"),\n'
    ),
    "Vendor/Lib/Package.resolved": (
        '{"pins": [{"identity": "punycodeswift", "location": "https://github.com/gumob/PunycodeSwift.git",'
        ' "state": {"revision": "30a462bdb4398ea835a3585472229e0d74b36ba5", "version": "3.0.0"}}], "version": 3}'
    ),
    "panel/package.json": '{"dependencies": {"react": "19.3.1"}}',
    "panel/bun.lock": (
        '{\n  "packages": {\n'
        '    "react": ["react@19.3.1", "", {}, "sha512-x"],\n'
        '    "@types/react": ["@types/react@19.3.3", "", {}, "sha512-y"],\n'
        "  }\n}\n"
    ),
    "scripts/tool.py": (
        '# /// script\n# requires-python = ">=3.14"\n# dependencies = [\n#   "pyatv==0.18.0",\n'
        '#   "srptools<2",\n# ]\n# ///\nprint()\n'
    ),
    "scripts/tool.py.lock": (
        'version = 1\n[[package]]\nname = "pyatv"\nversion = "0.18.0"\n\n'
        '[[package]]\nname = "srptools"\nversion = "1.0.1"\n'
    ),
    "Browser/Resources/AdGuard/README.md": (
        "| x | [`@adguard/scriptlets`](https://github.com/AdguardTeam/Scriptlets) 2.6.0, `dist/x` |\n"
        "| y | [`@adguard/extended-css`](https://github.com/AdguardTeam/ExtendedCss) 2.3.0, `dist/y` |\n"
    ),
    "Browser/Resources/NewLibrary/README.md": "# Something vendored later\n",
}


class CollectTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        root = pathlib.Path(cls.tmp.name)
        for name, text in FIXTURE.items():
            (root / name).parent.mkdir(parents=True, exist_ok=True)
            (root / name).write_text(text)
        subprocess.run(["git", "init", "-q", str(root)], check=True)
        subprocess.run(["git", "-C", str(root), "add", "."], check=True)
        cls.rows = {(d.kind, d.name, d.pinned): d for d in deps.collect(root)}

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def row(self, kind, name, pinned):
        self.assertIn((kind, name, pinned), self.rows, sorted(self.rows))
        return self.rows[(kind, name, pinned)]

    def test_tools_are_found_where_they_are_pinned(self):
        self.assertEqual(self.row("tool", "bun", "1.4.5").source, "gh:oven-sh/bun@bun-v")
        self.row("tool", "uv", "0.13.6")
        self.assertEqual(self.row("tool", "Xcode", "27.2").source, "xcode")
        self.assertEqual(self.row("tool", "Python", "3.14.10").source, "python:3.14")
        self.assertEqual(self.row("tool", "mise (CI)", "2026.11.14").source, "gh:jdx/mise@v")

    def test_actions_are_read_from_their_tag_comment(self):
        # The SHA is the pin, the comment names its release: the release is what we look up.
        self.row("action", "actions/checkout", "7.0.1")
        self.row("action", "jdx/mise-action", "5.3.0")
        self.row("runner", "xcode-27", "-")

    def test_a_moved_package_is_looked_up_where_it_lives_now(self):
        # The manifests name gumob on purpose; its releases are published under futamura.
        row = self.row("swiftpm", "gumob/PunycodeSwift", "3.0.0")
        self.assertEqual(row.source, "gh:futamura/PunycodeSwift@")
        self.assertEqual(row.where, ["Vendor/Lib/Package.swift", "Vendor/Lib/Package.resolved"])

    def test_a_manifest_and_its_lock_are_one_row(self):
        row = self.row("npm", "react", "19.3.1")
        self.assertTrue(row.direct)
        self.assertEqual(row.where, ["panel/package.json", "panel/bun.lock"])
        self.assertFalse(self.row("npm", "@types/react", "19.3.3").direct)

    def test_script_headers_and_their_locks(self):
        self.assertTrue(self.row("pypi", "pyatv", "0.18.0").direct)
        self.row("pypi", "srptools", "<2")  # a range stays its own row, beside the locked version
        self.assertFalse(self.row("pypi", "srptools", "1.0.1").direct)

    def test_vendored_versions_come_from_their_readmes(self):
        self.row("vendored", "@adguard/scriptlets", "2.6.0")
        self.row("vendored", "@adguard/extended-css", "2.3.0")

    def test_a_readme_the_table_does_not_name_is_reported(self):
        # Otherwise a library vendored later would never be checked.
        self.row("unlisted", "Browser/Resources/NewLibrary/README.md", "?")


class VerdictTests(unittest.TestCase):
    def test_a_release_younger_than_seven_days_waits(self):
        newest, eligible, status = deps.verdict("1.0.0", [("1.0.0", days_ago(30), True), ("1.1.0", days_ago(6), True)], NOW)
        self.assertEqual(newest[0], "1.1.0")
        self.assertEqual(eligible[0], "1.0.0")
        self.assertTrue(status.startswith("newer release waits until 2026-12-09"), status)

    def test_a_release_seven_days_old_can_be_taken(self):
        _, eligible, status = deps.verdict("1.0.0", [("1.0.0", days_ago(30), True), ("1.1.0", days_ago(7), True)], NOW)
        self.assertEqual((eligible[0], status), ("1.1.0", "behind"))

    def test_an_older_release_can_be_taken_while_the_newest_waits(self):
        releases = [("1.0.0", days_ago(30), True), ("1.1.0", days_ago(10), True), ("1.2.0", days_ago(1), True)]
        _, eligible, status = deps.verdict("1.0.0", releases, NOW)
        self.assertEqual(eligible[0], "1.1.0")
        self.assertIn("1.1.0 can be taken, 1.2.0 waits", status)

    def test_prereleases_and_undated_releases_never_count(self):
        releases = [("1.0.0", days_ago(30), True), ("2.0.0-beta.1", days_ago(20), False), ("1.5.0", None, True)]
        newest, eligible, status = deps.verdict("1.0.0", releases, NOW)
        self.assertEqual(newest[0], "1.5.0")  # it exists, so it is reported
        self.assertEqual(eligible[0], "1.0.0")  # but without a date it cannot pass the rule
        self.assertNotEqual(status, "behind")

    def test_a_shorter_wait_chosen_for_one_round_takes_a_six_day_old_release(self):
        # The owner may shorten the wait for one round (--days); the default must stay seven days.
        releases = [("1.0.0", days_ago(30), True), ("1.1.0", days_ago(6.5), True)]
        self.assertTrue(deps.verdict("1.0.0", releases, NOW)[2].startswith("newer release waits"))
        _, eligible, status = deps.verdict("1.0.0", releases, NOW, datetime.timedelta(days=6))
        self.assertEqual((eligible[0], status), ("1.1.0", "behind"))
        status = deps.verdict("1.0.0", [("1.1.0", days_ago(5), True)], NOW, datetime.timedelta(days=6))[2]
        self.assertTrue(status.startswith("newer release waits until 2026-12-09"), status)

    def test_versions_compare_as_numbers(self):
        _, _, status = deps.verdict("1.1.209", [("1.1.99", days_ago(90), True), ("1.1.209", days_ago(30), True)], NOW)
        self.assertEqual(status, "current")

    def test_a_commit_pin_compares_with_the_newest_commit(self):
        self.assertEqual(deps.verdict("7c30a16", [("7c30a16c", days_ago(20), True)], NOW)[2], "current")
        status = deps.verdict("7c30a16", [("c10b137a", days_ago(1), True)], NOW)[2]
        self.assertTrue(status.startswith("behind; newest waits until"), status)


class AdvisoryRangeTests(unittest.TestCase):
    # GitHub's repository advisories write ranges as text; a wrong reading hides an advisory.
    def test_bounds(self):
        self.assertTrue(deps.in_range("1.4.4", ">= 1.3.14, < 1.4.5"))
        self.assertFalse(deps.in_range("1.4.5", ">= 1.3.14, < 1.4.5"))
        self.assertTrue(deps.in_range("2026.9.18", "<= 2026.9.18"))
        self.assertFalse(deps.in_range("2026.11.14", "<= 2026.9.18"))
        self.assertTrue(deps.in_range("0.13.6", ">=0.1.29, <=0.13.9"))
        self.assertFalse(deps.in_range("0.13.10", ">=0.1.29, <=0.13.9"))

    def test_an_exact_version(self):
        self.assertTrue(deps.in_range("2026.9.6", "v2026.9.6"))
        self.assertFalse(deps.in_range("2026.9.7", "v2026.9.6"))

    def test_an_unreadable_range_is_not_a_no(self):
        self.assertIsNone(deps.in_range("1.0.0", "all versions before the fix"))

    def test_a_lower_bound_alone_ends_at_the_patched_version(self):
        # mise's GHSA-436v-8fw5-4mj8 reads ">= 2026.2.18" with the fix in patched_versions only.
        advisory = {"ghsa_id": "GHSA-a", "vulnerabilities": [
            {"package": {"name": "mise"}, "vulnerable_version_range": ">= 2026.2.18", "patched_versions": "2026.6.4"}]}
        self.assertIsNone(deps.advisory_hit(advisory, "jdx/mise", "2026.11.14"))
        self.assertEqual(deps.advisory_hit(advisory, "jdx/mise", "2026.5.1"), "GHSA-a")

    def test_a_sibling_package_in_the_same_advisory_does_not_count(self):
        # GHSA-r9rm-ppfv-c993 also names mise-sigstore ">= 0.1.0", which says nothing about mise.
        advisory = {"ghsa_id": "GHSA-b", "vulnerabilities": [
            {"package": {"name": "mise"}, "vulnerable_version_range": ">= 2025.9.13, < 2026.10.0", "patched_versions": "2026.10.0"},
            {"package": {"name": "mise-sigstore"}, "vulnerable_version_range": ">= 0.1.0", "patched_versions": None}]}
        self.assertIsNone(deps.advisory_hit(advisory, "jdx/mise", "2026.11.14"))
        self.assertEqual(deps.advisory_hit(advisory, "jdx/mise", "2026.9.1"), "GHSA-b")


class RepositoryTests(unittest.TestCase):
    def test_every_vendored_readme_is_in_the_table(self):
        # Fails when a library is vendored without telling deps.py where its version is recorded.
        unlisted = [d.name for d in deps.collect(deps.ROOT) if d.kind == "unlisted"]
        self.assertEqual(unlisted, [])

    def test_every_vendored_version_is_found(self):
        missing = [d.name for d in deps.collect(deps.ROOT) if d.kind == "vendored" and d.pinned == "?"]
        self.assertEqual(missing, [])


if __name__ == "__main__":
    unittest.main()
