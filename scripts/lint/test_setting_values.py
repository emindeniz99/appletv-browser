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
        pointerMode = PointerMode(rawValue: defaults.string(forKey: Keys.pointerMode) ?? "") ?? .smartFocus
    }
    enum Keys {
        static let pointerMode = "settings.pointerMode"
        static let showHints = "settings.showHints"
    }
}
"""

# The setting's enum lives in BrowserCore, as `PointerMode` does.
POINTER_MODE = """
public enum PointerMode: String, Codable, CaseIterable, Sendable {
    /// Smart focus.
    case smartFocus
    case pointer, clicksOnly

    var systemImage: String {
        switch self {
        case .smartFocus: "square.dashed"
        case .pointer: "cursorarrow"
        case .clicksOnly: "hand.tap"
        }
    }
}
"""


def checkout(files: dict[str, str]) -> pathlib.Path:
    root = pathlib.Path(tempfile.mkdtemp())
    base = {
        "Browser/Store/BrowserSettings.swift": SETTINGS,
        "Packages/BrowserCore/Sources/BrowserCore/SitePreferences.swift": POINTER_MODE,
    }
    for name, text in {**base, **files}.items():
        path = root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
    return root


class SettingValuesTests(unittest.TestCase):
    def test_reads_the_enum_cases_not_the_switch_inside_it(self):
        found = setting_values.choices(checkout({}))
        self.assertEqual(found, {"settings.pointerMode": ("PointerMode", {"smartFocus", "pointer", "clicksOnly"})})

    def test_an_unknown_value_in_a_doc_fails(self):
        root = checkout({"docs/test-pages.md": "| 13k | Pointer Mode > Pointer (`-settings.pointerMode cursor`) |\n"})
        found = setting_values.findings(root)
        self.assertEqual(len(found), 1)
        self.assertIn("docs/test-pages.md:1", found[0])
        self.assertIn("cursor", found[0])

    def test_an_unknown_value_in_a_ui_test_fails(self):
        swift = 'app.launchArguments = ["-settings.pointerMode", "movePointer"]\n'
        found = setting_values.findings(checkout({"BrowserUITests/Pointer.swift": swift}))
        self.assertEqual(len(found), 1)

    def test_known_values_variables_and_other_settings_pass(self):
        root = checkout(
            {
                "docs/a.md": "`-settings.pointerMode pointer`, and `-settings.pointerMode` alone in prose\n",
                "BrowserUITests/A.swift": (
                    '["-settings.pointerMode", "clicksOnly", "-settings.pointerMode", mode,'
                    ' "-settings.showHints", "NO"]\n'
                ),
                "scripts/a.mts": "['-settings.pointerMode', 'smartFocus']\n",
            }
        )
        self.assertEqual(setting_values.findings(root), [])


if __name__ == "__main__":
    unittest.main()
