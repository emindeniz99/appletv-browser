"""Tests for measure.swift: it must measure what tvOS draws, CJK included, or a width check built on
it passes labels that are cut on screen. The pair below is the German page-menu value that was cut
off ("Intelligenter Fokus") and the one that fit ("Smart-Fokus"), measured at the row's 25 pt."""

import pathlib
import subprocess
import unittest

SCRIPT = pathlib.Path(__file__).with_name("measure.swift")


def measure(size, *texts):
    out = subprocess.run(["xcrun", "swift", str(SCRIPT), str(size), *texts], capture_output=True, text=True,
                         check=True).stdout
    return [float(line.split()[0]) for line in out.splitlines()]


class MeasureTests(unittest.TestCase):
    def test_width_grows_with_the_text_and_the_size(self):
        one, two = measure(25, "W", "WW")
        self.assertAlmostEqual(two, 2 * one, delta=0.5)
        self.assertGreater(measure(29, "W")[0], one)

    def test_the_cut_german_value_is_wider_than_the_one_that_fit(self):
        cut, fit = measure(25, "Intelligenter Fokus", "Smart-Fokus")
        self.assertGreater(cut, fit + 40)

    def test_cjk_falls_back_to_a_font_that_has_it(self):
        # SF Pro has no CJK glyphs; a measure without fallback counts missing-glyph boxes. A Chinese
        # or Japanese character is about one em wide, a Hangul syllable a little less (43 for two).
        for width in measure(25, "画面", "한국"):
            self.assertTrue(38 <= width <= 52, width)

    def test_no_text_is_a_usage_error(self):
        self.assertEqual(subprocess.run(["xcrun", "swift", str(SCRIPT), "25"], capture_output=True).returncode, 2)


if __name__ == "__main__":
    unittest.main()
