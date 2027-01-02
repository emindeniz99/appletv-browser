"""The lint for slow waits in the UI tests (ui-waits.py)."""

import unittest
from importlib.util import module_from_spec, spec_from_file_location
from pathlib import Path

spec = spec_from_file_location("ui_waits", Path(__file__).resolve().parent / "ui-waits.py")
ui_waits = module_from_spec(spec)
spec.loader.exec_module(ui_waits)


class UIWaits(unittest.TestCase):
    def test_xctest_s_own_predicate_waits_are_found(self):
        text = "a\nXCTNSPredicateExpectation(predicate: p, object: o)\n[expectation(for: gone, evaluatedWith: o)]\n"
        self.assertEqual([line.split(":")[1] for line in ui_waits.findings("One.swift", text)], ["2", "3"])

    def test_ours_and_comments_pass(self):
        text = "PredicateExpectation(predicate: p, object: o)\n// XCTNSPredicateExpectation( waits a second\n"
        self.assertEqual(ui_waits.findings("One.swift", text), [])


if __name__ == "__main__":
    unittest.main()
