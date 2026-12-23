"""What counts as run (results.py): a release goes out on the full check, so a test that skipped itself
or never started must not pass for one that ran."""

import unittest
from importlib.util import module_from_spec, spec_from_file_location
from pathlib import Path

here = Path(__file__).resolve().parent
spec = spec_from_file_location("results", here / "results.py")
results = module_from_spec(spec)
spec.loader.exec_module(results)

TESTS = {"One": ["testA", "testB"], "Two": ["testC"]}
ALLOWED = results.known("# why\n\nOne/testB | tvOS kept the press\npackage/measure() | -\n")


def case(name: str, outcome: str) -> str:
    group, test = name.split("/")
    label = f"-[BrowserUITests.{group} {test}]"
    return f"Test Case '{label}' started.\nTest Case '{label}' {outcome} (1.234 seconds).\n"


def skip(name: str, reason: str) -> str:
    group, test = name.split("/")
    label = f"-[BrowserUITests.{group} {test}]"
    return (
        f"Test Case '{label}' started.\n/src/BrowserUITests/{group}.swift:12: {label} : Test skipped - {reason}\n"
        f"Test Case '{label}' skipped (1.234 seconds).\n"
    )


class UI(unittest.TestCase):
    def test_every_declared_test_ran(self):
        log = case("One/testA", "passed") + case("One/testB", "passed")
        self.assertEqual(results.ui(log, ["One"], TESTS, ALLOWED), ([], True))

    def test_a_listed_skip_passes_and_is_named_with_its_reason(self):
        log = case("One/testA", "passed") + skip("One/testB", "tvOS kept the press in 5 launches")
        lines, passes = results.ui(log, ["One"], TESTS, ALLOWED)
        self.assertTrue(passes)
        self.assertEqual(lines, ["skipped  One/testB: tvOS kept the press in 5 launches (known)"])

    def test_any_other_skip_fails(self):
        for log in [
            skip("One/testA", "tvOS kept the press") + case("One/testB", "passed"),
            # The listed test, for a reason nobody looked at.
            case("One/testA", "passed") + skip("One/testB", "the server is not up"),
            case("One/testA", "passed") + case("One/testB", "skipped"),
        ]:
            lines, passes = results.ui(log, ["One"], TESTS, ALLOWED)
            self.assertFalse(passes)
            self.assertEqual(len(lines), 1)
            self.assertTrue(lines[0].startswith("SKIPPED  One/"), lines)

    def test_a_declared_test_that_never_ran_fails(self):
        lines, passes = results.ui(case("One/testA", "passed"), ["One"], TESTS, ALLOWED)
        self.assertEqual((lines, passes), (["NOT RUN  One/testB"], False))
        # Started and never ended: the host stopped, or the time limit did.
        log = case("One/testA", "passed") + "Test Case '-[BrowserUITests.One testB]' started.\n"
        self.assertEqual(results.ui(log, ["One"], TESTS, ALLOWED)[1], False)
        self.assertEqual(results.ui("", ["Gone"], TESTS, ALLOWED), (["NOT RUN  Gone"], False))

    def test_a_test_nobody_counted_fails(self):
        log = case("Two/testC", "passed") + case("Two/testD", "passed")
        lines, passes = results.ui(log, ["Two"], TESTS, ALLOWED)
        self.assertFalse(passes)
        self.assertTrue(lines[0].startswith("UNKNOWN  Two/testD"), lines)

    def test_one_test_asked_for_is_all_that_must_run(self):
        self.assertEqual(results.ui(case("One/testA", "passed"), ["One/testA"], TESTS, ALLOWED), ([], True))
        # Renamed: xcodebuild runs nothing and ends with 0.
        self.assertEqual(results.ui("", ["One/testOld"], TESTS, ALLOWED), (["NOT RUN  One/testOld"], False))

    def test_a_failed_test_did_run(self):
        self.assertEqual(results.ui(case("Two/testC", "failed"), ["Two"], TESTS, ALLOWED), ([], True))


class Package(unittest.TestCase):
    def test_skips_go_by_the_same_list(self):
        title = '"A part is skipped: the ad\'s time does not count"'
        log = f"◇ Test {title} started.\n✔ Test {title} passed after 0.1 seconds.\n"
        self.assertEqual(results.package(log, ALLOWED), ([], True))
        lines, passes = results.package(log + "➜ Test measure() skipped.\n", ALLOWED)
        self.assertEqual((lines, passes), (["skipped  package/measure(): no reason given (known)"], True))
        lines, passes = results.package('➜ Test "Reads" skipped: "no network"\n➜ Suite Files skipped.\n', ALLOWED)
        self.assertFalse(passes)
        self.assertIn('SKIPPED  package/"Reads": no network', lines[0])
        self.assertIn("SKIPPED  package/Files", lines[1])


class TheList(unittest.TestCase):
    def test_every_entry_names_a_test_there_is(self):
        root = here.parents[1]
        tests = results.classes.declared(results.classes.repository())
        package = "\n".join(p.read_text() for p in (root / "Packages/BrowserCore/Tests").rglob("*.swift"))
        for name in results.known(results.KNOWN.read_text()):
            group, test = name.split("/")
            if group == "package":
                self.assertIn(f"func {test}", package, name)
            else:
                self.assertIn(test, tests.get(group, []), name)


if __name__ == "__main__":
    unittest.main()
