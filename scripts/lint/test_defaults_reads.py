"""Tests for defaults-reads.py: the reads that missed a launch argument must fail, the fixes pass."""

import importlib.util
import pathlib
import unittest

spec = importlib.util.spec_from_file_location("defaults_reads", pathlib.Path(__file__).with_name("defaults-reads.py"))
defaults_reads = importlib.util.module_from_spec(spec)
spec.loader.exec_module(defaults_reads)

# Lock After and the store formats before the fix, and iCloud sync before its own.
MISSED = """
lockAfter = (device.object(forKey: Keys.lockAfter) as? Int).flatMap(LockAfter.init(rawValue:)) ?? .default
public func format(forKey key: String) -> Int? { UserDefaults.standard.object(forKey: key) as? Int }
let sync = defaults.object(forKey: "icloud.sync") as? Bool ?? true
let zoom = defaults.object(forKey: key(for: site)) as? Double
"""

FIXED = """
lockAfter = device.optionalInt(forKey: Keys.lockAfter).flatMap(LockAfter.init(rawValue:)) ?? .default
let sync = defaults.optionalBool(forKey: "icloud.sync") ?? true
if let image = images.object(forKey: key) { return image }
override func data(forKey defaultName: String) -> Data? { object(forKey: defaultName) as? Data }
// `object(forKey:) as? Int` missed it.
"""


class DefaultsReadsTests(unittest.TestCase):
    def test_the_reads_that_missed_a_launch_argument_fail(self):
        self.assertEqual(defaults_reads.findings(MISSED), [2, 3, 4, 5])

    def test_the_fixes_and_other_types_pass(self):
        self.assertEqual(defaults_reads.findings(FIXED), [])

    def test_the_app_passes(self):
        self.assertEqual(defaults_reads.main(), 0)


if __name__ == "__main__":
    unittest.main()
