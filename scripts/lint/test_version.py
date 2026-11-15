"""Tests for version.py: the version release-please bumps and the one the app reports must be the
same line, or a release PR starts from a wrong number and the update check compares against a
version the project file pinned."""

import importlib.util
import json
import pathlib
import tempfile
import unittest

spec = importlib.util.spec_from_file_location("version", pathlib.Path(__file__).with_name("version.py"))
version = importlib.util.module_from_spec(spec)
spec.loader.exec_module(version)


def checkout(xcconfig: str = "0.1.0", manifest: str = "0.1.0", project: str = "", marker: bool = True) -> pathlib.Path:
    root = pathlib.Path(tempfile.mkdtemp())
    (root / "Config").mkdir()
    comment = " // x-release-please-version" if marker else ""
    (root / version.XCCONFIG).write_text(
        f"// the version\nMARKETING_VERSION = {xcconfig}{comment}\nCURRENT_PROJECT_VERSION = 1\n"
    )
    (root / version.MANIFEST).write_text(json.dumps({".": manifest}))
    (root / "Browser.xcodeproj").mkdir()
    (root / version.PROJECT).write_text("buildSettings = {\n" + project + "\t\t\t\tSDKROOT = appletvos;\n};\n")
    return root


class VersionTests(unittest.TestCase):
    def test_the_repository_passes(self):
        self.assertEqual(version.findings(version.ROOT), [])

    def test_equal_versions_pass(self):
        self.assertEqual(version.findings(checkout()), [])

    def test_a_manifest_that_differs_fails(self):
        found = version.findings(checkout(manifest="0.2.0"))
        self.assertEqual(len(found), 1)
        self.assertIn("0.2.0", found[0])

    def test_a_line_without_the_marker_fails(self):
        # release-please's generic updater only rewrites marked lines.
        self.assertEqual(len(version.findings(checkout(marker=False))), 1)

    def test_a_version_the_update_check_cannot_parse_fails(self):
        found = version.findings(checkout(xcconfig="0.1", manifest="0.1"))
        self.assertTrue(any("major.minor.patch" in line for line in found))

    def test_a_version_in_the_project_file_fails(self):
        found = version.findings(checkout(project="\t\t\t\tMARKETING_VERSION = 1.0.0;\n\t\t\t\tCURRENT_PROJECT_VERSION = 1;\n"))
        self.assertEqual(len(found), 2)
        self.assertTrue(all("wins over" in line for line in found))


if __name__ == "__main__":
    unittest.main()
