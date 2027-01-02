"""Tests for test-launches.py: a test launch that leaves out the test launch arguments sends what
the test types to Google, since suggestions are on by default (2026-12-05). The lint must catch a
new launch path that forgets them, in a UI test or in a script, and must let through launches
that carry them directly or through a variable, and launches of tvOS's own apps."""

import importlib.util
import pathlib
import tempfile
import unittest

spec = importlib.util.spec_from_file_location("test_launches", pathlib.Path(__file__).with_name("test-launches.py"))
test_launches = importlib.util.module_from_spec(spec)
spec.loader.exec_module(test_launches)


def checkout(files: dict[str, str]) -> pathlib.Path:
    root = pathlib.Path(tempfile.mkdtemp())
    (root / "BrowserUITests").mkdir()
    (root / "scripts").mkdir()
    for name, text in files.items():
        path = root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
    return root


class TestLaunchesTests(unittest.TestCase):
    def test_a_ui_test_launch_without_the_arguments_fails(self):
        swift = 'app.launchArguments = ["-settings.showHints", "NO"]\napp.launch()\n'
        found = test_launches.findings(checkout({"BrowserUITests/A.swift": swift}))
        self.assertEqual(len(found), 2)
        self.assertIn("A.swift:1", found[0])

    def test_a_ui_test_launch_with_the_arguments_passes_also_on_the_next_line(self):
        swift = (
            "app.launchArguments =\n    TestLaunch.arguments + [\"-settings.showHints\", \"NO\"]\n"
            "app.launchArguments += extra\n// app.launchArguments = in a comment\napp.launch()\n"
        )
        self.assertEqual(test_launches.findings(checkout({"BrowserUITests/A.swift": swift})), [])

    def test_a_ui_test_that_launches_without_setting_any_arguments_fails(self):
        found = test_launches.findings(checkout({"BrowserUITests/A.swift": "XCUIApplication().launch()\n"}))
        self.assertEqual(len(found), 1)

    def test_a_script_launch_without_the_arguments_fails(self):
        files = {
            "scripts/a.mts": "execFileSync('xcrun', ['simctl', 'launch', sim, bundle, '-WBOpenURL', url]);\n",
            "scripts/b.sh": 'xcrun simctl launch "$SIM" "$BUNDLE" -settings.showHints NO\n',
            "scripts/c.py": 'subprocess.run(["xcrun", "simctl", "launch", udid, BUNDLE,\n    "-settings.showHints", "NO"])\n',
            "scripts/d.mts": "execFileSync('xcrun', ['devicectl', 'device', 'process', 'launch', '--device', d,\n  bundle, '--', ...appArgs]);\n",
        }
        found = test_launches.findings(checkout(files))
        self.assertEqual([line.split(":")[0] for line in found], ["scripts/a.mts", "scripts/b.sh", "scripts/c.py", "scripts/d.mts"])

    def test_script_launches_with_the_arguments_or_of_system_apps_pass(self):
        files = {
            "scripts/a.mts": "simctl(['launch', sim, bundle, ...testLaunchArgs, '-WBOpenURL', url]);\n",
            "scripts/b.mts": (
                "const launchArgs = [\n  ...testLaunchArgs, '-WBLocalOnly', 'YES',\n];\n"
                "execFileSync('xcrun', ['simctl', 'launch', sim, bundle, ...launchArgs]);\n"
            ),
            "scripts/c.sh": 'xcrun simctl launch "$SIM" "$BUNDLE" -settings.searchSuggestions NO -WBTestNoRemoteGuide YES -icloud.sync NO\n',
            "scripts/d.mts": "execFileSync('xcrun', ['simctl', 'launch', simulator, 'com.apple.TVSettings']);\n",
            "scripts/e.mts": "execFileSync('xcrun', ['simctl', 'spawn', sim, 'launchctl', 'list']);\n",
            "scripts/device/install.sh": 'xcrun devicectl device process launch --device "$udid" "$bundle"\n',
            "scripts/f.test.mts": "tools.run(['simctl', 'launch', udid, bundle]);\n",
        }
        self.assertEqual(test_launches.findings(checkout(files)), [])

    def test_a_script_that_spells_out_only_the_suggestions_flag_fails(self):
        # It would open on the first launch's guide to the remote, which takes the run's first press.
        files = {"scripts/a.sh": 'xcrun simctl launch "$SIM" "$BUNDLE" -settings.searchSuggestions NO\n'}
        found = test_launches.findings(checkout(files))
        self.assertEqual([line.split(":")[0] for line in found], ["scripts/a.sh"])

    def test_a_list_without_one_of_the_flags_fails(self):
        files = {
            "BrowserUITests/TestLaunch.swift": 'static let arguments = ["-settings.searchSuggestions", "NO", "-icloud.sync", "NO"]\n',
            "scripts/test-launch.mts": "export const testLaunchArgs = ['-settings.searchSuggestions', 'NO', '-WBTestNoRemoteGuide', 'YES'];\n",
        }
        found = test_launches.findings(checkout(files))
        self.assertEqual(
            found,
            [
                "BrowserUITests/TestLaunch.swift: the test launch arguments lack -WBTestNoRemoteGuide",
                # A launch that syncs puts the test's settings and profiles on every Apple TV of the account.
                "scripts/test-launch.mts: the test launch arguments lack -icloud.sync",
            ],
        )


if __name__ == "__main__":
    unittest.main()
