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


class Jobs(unittest.TestCase):
    TESTS = {"Long": ["testA", "testB", "testC"], "Short": ["testD"], "New": ["testE", "testF"]}

    def test_a_long_class_is_split_and_the_longest_job_comes_first(self):
        split = classes.jobs(self.TESTS, {"Long": 1100, "Short": 30})
        # A class nobody measured counts 25 s a test.
        self.assertEqual(split, [["Long/testA", "Long/testC"], ["Long/testB"], ["New"], ["Short"]])

    def test_a_class_has_no_more_jobs_than_tests(self):
        self.assertEqual(classes.jobs({"One": ["testA"]}, {"One": 5000}), [["One"]])

    def test_every_test_of_the_repository_is_in_one_job(self):
        declared = classes.declared(classes.repository())
        run = {name: own for name, own in declared.items() if name not in classes.LEFT_OUT}
        named: list[str] = []
        for name in sum(classes.jobs(run, classes.measured((here / "seconds.txt").read_text())), []):
            named += [name] if "/" in name else [f"{name}/{test}" for test in run[name]]
        self.assertEqual(sorted(named), sorted(f"{name}/{test}" for name, own in run.items() for test in own))

    def test_seconds_add_up_over_a_class_s_jobs(self):
        line = "Test Case '-[BrowserUITests.One %s]' passed (%s seconds).\n"
        self.assertEqual(
            classes.times([line % ("testA", "1.400") + line % ("testB", "2.000"), line % ("testC", "3.100")]), {"One": 6}
        )


if __name__ == "__main__":
    unittest.main()
