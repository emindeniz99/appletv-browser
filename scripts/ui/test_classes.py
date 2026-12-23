"""The full check's split of the UI test classes (classes.py): no class may fall out of it."""

import re
import unittest
from importlib.util import module_from_spec, spec_from_file_location
from pathlib import Path

here = Path(__file__).resolve().parent
spec = spec_from_file_location("classes", here / "classes.py")
classes = module_from_spec(spec)
spec.loader.exec_module(classes)

ONE = """nonisolated final class One: XCTestCase {
    @MainActor
    func testA() {}
    func testB() async throws {}
    func helper() {}
    func testing(_ what: String) {}
    func testState() -> [String: Any] {
        [:]
    }
}
"""
MORE = """extension One {
    func testC() {}
}
final class Helper {
    func testLooksLikeOne() {}
}
"""


class Counts(unittest.TestCase):
    def test_an_extension_in_another_file_counts_and_a_helper_class_does_not(self):
        self.assertEqual(classes.counts([ONE, MORE]), {"One": 3})
        self.assertEqual(classes.counts([MORE, ONE]), {"One": 3})

    def test_a_helper_that_returns_something_is_no_test(self):
        self.assertEqual(classes.declared([ONE])["One"], ["testA", "testB"])

    def test_the_repository_s_own_tests_are_all_counted(self):
        texts = [path.read_text() for path in (here.parents[1] / "BrowserUITests").glob("*.swift")]
        declared = set(re.findall(r"class (\w+): XCTestCase", "\n".join(texts)))
        counted = classes.counts(texts)
        self.assertEqual(set(counted), declared)
        self.assertEqual([name for name, count in counted.items() if count == 0], [])


class Shares(unittest.TestCase):
    def test_every_class_is_in_one_part_and_the_parts_are_even(self):
        tests = {"Long": 100, "Middle": 60, "Short": 30, "Tiny": 5}
        split = classes.shares(tests, 2)
        self.assertEqual(split, [["Long"], ["Middle", "Short", "Tiny"]])
        self.assertEqual(sorted(sum(split, [])), sorted(tests))

    def test_one_part_holds_everything(self):
        self.assertEqual(classes.shares({"A": 1, "B": 2}, 1), [["B", "A"]])


if __name__ == "__main__":
    unittest.main()
