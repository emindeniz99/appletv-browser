"""Tests for owner_rule.py: mise run test:scripts"""

import unittest

from owner_rule import ASLEEP, AWAKE, SCREENSAVER, STALE_AFTER, observe, verdict


def watch(*steps):
    """Feeds (time, state) observations in order; returns the record."""
    record = {}
    for now, state in steps:
        record = observe(record, now, state)
    return record


class OwnerRuleTests(unittest.TestCase):
    def test_an_awake_tv_is_never_claimed(self):
        # Awake is all the TV says while the owner watches or reads; a playing video keeps it
        # awake, and that is the owner's.
        record = watch((0, AWAKE), (500, AWAKE))
        self.assertFalse(verdict(record, 500).away)
        self.assertIn("owner active 0 s ago", verdict(record, 500).reason)

    def test_the_screen_saver_proves_two_minutes_of_quiet(self):
        # tvOS started it 2 min after the last input, so one more minute makes the owner's 3.
        record = watch((0, AWAKE), (125, SCREENSAVER))
        self.assertFalse(verdict(record, 125 + 59).away)
        self.assertEqual(verdict(record, 125 + 59).reason, "owner active 179 s ago")
        self.assertTrue(verdict(record, 125 + 60).away)

    def test_a_paused_video_is_away_once_the_screen_saver_has_run_a_minute(self):
        # The owner's decision (2026-11-08): a paused video left on screen means they left.
        # tvOS treats a paused video like any still screen and starts the screen saver.
        record = watch((0, AWAKE), (30, AWAKE), (150, SCREENSAVER), (180, SCREENSAVER), (210, SCREENSAVER))
        self.assertTrue(verdict(record, 210).away)

    def test_waking_from_the_screen_saver_is_activity(self):
        # A press ends the screen saver: the owner is back, and the window starts again.
        record = watch((0, SCREENSAVER), (400, AWAKE), (410, SCREENSAVER))
        self.assertFalse(verdict(record, 410).away)
        self.assertTrue(verdict(record, 470).away)

    def test_a_screen_saver_found_on_counts_from_its_delay(self):
        # The hold may start while the screen saver already runs: that alone proves the delay.
        record = watch((0, SCREENSAVER))
        self.assertFalse(verdict(record, 59).away)
        self.assertTrue(verdict(record, 60).away)

    def test_putting_the_tv_to_sleep_is_activity(self):
        # Sleeping it takes a press; the owner may have just stepped away, or not.
        record = watch((0, AWAKE), (100, ASLEEP), (250, ASLEEP))
        self.assertFalse(verdict(record, 279).away)
        self.assertTrue(verdict(record, 280).away)

    def test_sleep_after_the_screen_saver_keeps_the_screen_savers_time(self):
        # tvOS puts an idle TV to sleep by itself; that is not a person.
        record = watch((0, AWAKE), (120, SCREENSAVER), (130, ASLEEP))
        self.assertTrue(verdict(record, 180).away)

    def test_old_readings_never_allow_a_claim(self):
        # The watcher lost the TV: the owner may have woken it since.
        record = watch((0, SCREENSAVER))
        self.assertTrue(verdict(record, STALE_AFTER).away)
        self.assertFalse(verdict(record, STALE_AFTER + 1).away)
        self.assertFalse(verdict({}, 0).away)

    def test_an_unknown_state_counts_as_activity(self):
        # pyatv names a state it has not verified (Idle); when in doubt the TV is the owner's.
        record = watch((0, SCREENSAVER), (100, "Idle"))
        self.assertFalse(verdict(record, 200).away)


if __name__ == "__main__":
    unittest.main()
