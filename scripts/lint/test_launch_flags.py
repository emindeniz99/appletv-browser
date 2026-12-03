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


def checkout(code: str, name: str = "TestMode.swift", folder: str = "Browser") -> pathlib.Path:
    """A checkout whose distribution build leaves out TestMode.swift, with `code` in `folder/name`."""
    root = pathlib.Path(tempfile.mkdtemp())
    (root / "docs").mkdir()
    (root / launch_flags.DOC).write_text(TABLE)
    (root / "Config").mkdir()
    (root / launch_flags.DISTRIBUTION).write_text("EXCLUDED_SOURCE_FILE_NAMES = TestMode.swift Probe.swift\n")
    (root / folder).mkdir(parents=True)
    (root / folder / name).write_text(code)
    return root


PACKAGE = "Packages/BrowserCore/Sources/BrowserCore"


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
        self.assertTrue(found[0].startswith("Browser/TestMode.swift:1:"), found)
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

    def test_the_phone_remotes_helper_counts_as_a_read(self):
        root = checkout('static let secret = first("WBSecretSwitch")\n')
        self.assertEqual(len(launch_flags.findings(root)), 1)

    # The distribution build compiles every file but the ones it leaves out; a flag read in one of
    # those would be in a build handed to someone else, its name in the binary.
    def test_a_documented_read_outside_the_left_out_files_is_a_finding(self):
        root = checkout('let a = LaunchArguments.current.bool("WBTestPrivate")\n', name="Tab.swift")
        found = launch_flags.findings(root)
        self.assertEqual(len(found), 1)
        self.assertTrue(found[0].startswith("Browser/Tab.swift:1:"), found)
        self.assertIn("distribution build", found[0])

    def test_any_way_at_the_arguments_outside_them_is_a_finding(self):
        for code in (
            "let arguments = ProcessInfo.processInfo.arguments\n",
            "let all = CommandLine.arguments\n",
            "let reader = LaunchArguments.current\n",
            'let i = arguments.firstIndex(of: "-WBPageProbe")\n',
        ):
            with self.subTest(code=code):
                self.assertEqual(len(launch_flags.findings(checkout(code, name="Tab.swift"))), 1)

    def test_a_flag_named_in_a_compiled_string_is_a_finding(self):
        root = checkout('log("Advanced rules from -WBTestAdvancedRules: \\(count)")\n', name="Tab.swift")
        found = launch_flags.findings(root)
        self.assertEqual(len(found), 1)
        self.assertIn("names -WBTestAdvancedRules in a string", found[0])

    def test_every_left_out_file_may_read_them(self):
        root = checkout('let a = LaunchArguments.current.bool("WBTestPrivate")\n', name="Probe.swift")
        self.assertEqual(launch_flags.findings(root), [])

    def test_a_member_the_stand_in_lacks_is_a_finding(self):
        # The distribution build compiles the stand-in instead of TestMode.swift, so a member only
        # TestMode.swift declares stops that build: Dark Pages' -WBTestNoColorFilter did, 2026-11-17.
        root = checkout(
            "enum TestMode {\n"
            '    static let privateTabs = LaunchArguments.current.bool("WBTestPrivate")\n'
            "    static var isProbe: Bool { true }\n"
            "    private static func first(_ name: String) -> String? { nil }\n"
            "}\n"
        )
        (root / "Browser" / launch_flags.STAND_IN).write_text("enum TestMode {\n    static let privateTabs = false\n}\n")
        self.assertEqual(
            launch_flags.findings(root),
            ["Browser/TestMode.swift:3: TestMode.isProbe has no normal value in TestModeDistribution.swift,"
             " so the distribution build stops"],
        )

    def test_a_stand_in_with_every_member_passes(self):
        root = checkout(
            "enum TestMode {\n"
            '    static let privateTabs = LaunchArguments.current.bool("WBTestPrivate")\n'
            "}\n"
            "extension TestMode {\n"
            "    static func runIfAsked() {}\n"
            "}\n"
            "struct Other {\n"
            "    static let notTestMode = 1\n"
            "}\n"
        )
        (root / "Browser" / launch_flags.STAND_IN).write_text(
            "enum TestMode {\n    static let privateTabs = false\n    static func runIfAsked() {}\n}\n"
        )
        self.assertEqual(launch_flags.findings(root), [])

    # The environment is the launch's input as much as the arguments are: `simctl launch` and Xcode
    # set it, and a read of it is a switch the docs' table does not list.
    def test_the_environment_is_a_way_at_the_launch(self):
        for code in (
            'let a = ProcessInfo.processInfo.environment["WB_TEST"]\n',
            'let b = getenv("WB_TEST")\n',
        ):
            with self.subTest(code=code):
                self.assertEqual(len(launch_flags.findings(checkout(code, name="Tab.swift"))), 1)

    # The packages are compiled into the app, the distribution build too. The audit of 2026-12-03
    # (L5) found the lint walked Browser and TopShelf only, so a read added to BrowserCore passed.
    def test_a_read_in_a_package_is_a_finding(self):
        for code in (
            'let a = LaunchArguments.current.bool("WBTestPrivate")\n',
            "let all = ProcessInfo.processInfo.arguments\n",
            'let b = ProcessInfo.processInfo.environment["WB_TEST"]\n',
        ):
            with self.subTest(code=code):
                found = launch_flags.findings(checkout(code, name="Tab.swift", folder=PACKAGE))
                self.assertEqual(len(found), 1, found)
                self.assertTrue(found[0].startswith(f"{PACKAGE}/Tab.swift:1:"), found)

    def test_an_undocumented_flag_in_a_package_is_a_finding(self):
        root = checkout('let a = LaunchArguments.current.bool("WBSecretSwitch")\n', name="Tab.swift", folder=PACKAGE)
        self.assertTrue(any("-WBSecretSwitch is not in" in line for line in launch_flags.findings(root)))

    # A package file has no EXCLUDED_SOURCE_FILE_NAMES: the one reader it may hold is kept out of
    # the distribution build by `#if !DISTRIBUTION`, so that guard is what the lint asks for.
    def test_the_package_reader_passes_under_its_guard(self):
        code = (
            "#if !DISTRIBUTION\n"
            "    public struct LaunchArguments {\n"
            "        public static let current = LaunchArguments(ProcessInfo.processInfo.arguments)\n"
            "    }\n"
            "#endif\n"
        )
        root = checkout(code, name=launch_flags.PACKAGE_READER, folder=PACKAGE)
        self.assertEqual(launch_flags.findings(root), [])

    def test_the_package_reader_without_its_guard_is_a_finding(self):
        for code in (
            "public struct LaunchArguments {\n"
            "    public static let current = LaunchArguments(ProcessInfo.processInfo.arguments)\n"
            "}\n",
            "#if DISTRIBUTION\n#else\n#endif\n"
            "let all = ProcessInfo.processInfo.arguments\n",
            "#if !DISTRIBUTION\n#else\n"
            "let all = ProcessInfo.processInfo.arguments\n"
            "#endif\n",
        ):
            with self.subTest(code=code):
                root = checkout(code, name=launch_flags.PACKAGE_READER, folder=PACKAGE)
                found = launch_flags.findings(root)
                self.assertTrue(found and all("#if !DISTRIBUTION" in line for line in found), found)

    def test_this_checkout_passes(self):
        # The real tree, packages included: the lint's own run, kept here so a change to the walk
        # that misses a folder shows as a test, not only as a quiet lint.
        self.assertEqual(launch_flags.findings(launch_flags.ROOT), [])
        walked = {path.relative_to(launch_flags.ROOT).parts[0] for path in launch_flags.swift_files(launch_flags.ROOT)}
        self.assertIn("Packages", walked)

    def test_comments_are_not_reads(self):
        root = checkout('// `UserDefaults.standard.bool(forKey: "WBOld")` was how it was read\n')
        self.assertEqual(launch_flags.findings(root), [])


if __name__ == "__main__":
    unittest.main()
