"""Tests for setting-values.py: a launch argument that gives a choice setting a value its enum does
not have is quietly read as the default, so a test that asks for the pointer gets Smart Focus and
checks something else (docs/test-pages.md, row 13k). Such a value must fail the lint."""

import importlib.util
import pathlib
import tempfile
import unittest

spec = importlib.util.spec_from_file_location("setting_values", pathlib.Path(__file__).with_name("setting-values.py"))
setting_values = importlib.util.module_from_spec(spec)
spec.loader.exec_module(setting_values)

SETTINGS = """
final class BrowserSettings {
    init() {
        touchSurface = TouchSurface(rawValue: defaults.string(forKey: Keys.touchSurface) ?? "") ?? .links
    }
    enum Keys {
        static let touchSurface = "settings.touchSurface"
        static let showHints = "settings.showHints"
    }
}

enum TouchSurface: String, CaseIterable {
    case links
    case movePointer, clicksOnly

    var pointerMode: SitePointerMode {
        switch self {
        case .links: .smartFocus
        case .movePointer: .pointer
        case .clicksOnly: .clicksOnly
        }
    }
}
"""


def checkout(files: dict[str, str]) -> pathlib.Path:
    root = pathlib.Path(tempfile.mkdtemp())
    for name, text in {"Browser/Store/BrowserSettings.swift": SETTINGS, **files}.items():
        path = root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
    return root


class SettingValuesTests(unittest.TestCase):
    def test_reads_the_enum_cases_not_the_switch_inside_it(self):
        found = setting_values.choices(checkout({}))
        self.assertEqual(found, {"settings.touchSurface": ("TouchSurface", {"links", "movePointer", "clicksOnly"})})

    def test_an_unknown_value_in_a_doc_fails(self):
        root = checkout({"docs/test-pages.md": "| 13k | Pointer Mode > Pointer (`-settings.touchSurface cursor`) |\n"})
        found = setting_values.findings(root)
        self.assertEqual(len(found), 1)
        self.assertIn("docs/test-pages.md:1", found[0])
        self.assertIn("cursor", found[0])

    def test_an_unknown_value_in_a_ui_test_fails(self):
        swift = 'app.launchArguments = ["-settings.touchSurface", "pointer"]\n'
        found = setting_values.findings(checkout({"BrowserUITests/Pointer.swift": swift}))
        self.assertEqual(len(found), 1)

    def test_known_values_variables_and_other_settings_pass(self):
        root = checkout(
            {
                "docs/a.md": "`-settings.touchSurface movePointer`, and `-settings.touchSurface` alone in prose\n",
                "BrowserUITests/A.swift": (
                    '["-settings.touchSurface", "clicksOnly", "-settings.touchSurface", mode,'
                    ' "-settings.showHints", "NO"]\n'
                ),
                "scripts/a.mts": "['-settings.touchSurface', 'links']\n",
            }
        )
        self.assertEqual(setting_values.findings(root), [])


if __name__ == "__main__":
    unittest.main()
