"""Tests for launch-flags.py: a testing flag read through UserDefaults stays on from a value written
into the app's container, and one missing from docs/testing.md's table is a switch nobody knows
the TV has, so either must fail the lint."""

import importlib.util
import pathlib
import tempfile
import unittest

spec = importlib.util.spec_from_file_location("launch_flags", pathlib.Path(__file__).with_name("launch-flags.py"))
launch_flags = importlib.util.module_from_spec(spec)
spec.loader.exec_module(launch_flags)

TABLE = """# Testing

`-WBElsewhere YES` is mentioned here, outside the table.

## Launch flags in Release builds

| Flag | What it does |
| --- | --- |
| `-WBTestPrivate YES` | private tabs |
| `-WBPageProbe <expression>`, `-WBPageProbeDelay <seconds>` | a probe |

## Diagnosing a site
"""


def checkout(code: str) -> pathlib.Path:
    root = pathlib.Path(tempfile.mkdtemp())
    (root / "docs").mkdir()
    (root / launch_flags.DOC).write_text(TABLE)
    (root / "Browser").mkdir()
    (root / "Browser" / "Code.swift").write_text(code)
    return root


class LaunchFlagsTests(unittest.TestCase):
    def test_documented_argument_reads_pass(self):
        root = checkout(
            'let a = LaunchArguments.current.bool("WBTestPrivate")\n'
            'let b = arguments.firstIndex(of: "-WBPageProbe")\n'
            'let c = LaunchArguments.current.double("WBPageProbeDelay")\n'
        )
        self.assertEqual(launch_flags.findings(root), [])

    def test_a_defaults_read_is_a_finding_even_when_documented(self):
        root = checkout('let a = UserDefaults.standard.bool(forKey: "WBTestPrivate")\n')
        found = launch_flags.findings(root)
        self.assertEqual(len(found), 1)
        self.assertTrue(found[0].startswith("Browser/Code.swift:1:"), found)
        self.assertIn("UserDefaults", found[0])

    def test_any_defaults_object_counts(self):
        root = checkout('let a = device.double(forKey: "WBTestPrivate")\n')
        self.assertEqual(len(launch_flags.findings(root)), 1)

    def test_an_undocumented_flag_is_a_finding(self):
        root = checkout('let a = LaunchArguments.current.bool("WBSecretSwitch")\n')
        found = launch_flags.findings(root)
        self.assertEqual(len(found), 1)
        self.assertIn("-WBSecretSwitch is not in", found[0])

    def test_a_mention_outside_the_table_does_not_document_a_flag(self):
        root = checkout('let a = PhoneRemote.argument("-WBElsewhere")\n')
        self.assertEqual(len(launch_flags.findings(root)), 1)

    def test_comments_are_not_reads(self):
        root = checkout('// `UserDefaults.standard.bool(forKey: "WBOld")` was how it was read\n')
        self.assertEqual(launch_flags.findings(root), [])


if __name__ == "__main__":
    unittest.main()
