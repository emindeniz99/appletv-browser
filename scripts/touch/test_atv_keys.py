"""Tests for atv_keys.py: mise run test:scripts"""

import asyncio
import unittest

from atv_keys import HOLD_MAX_S, HOLD_MIN_S, PYATV_HOLD, hold_key, parse_key, press_key


class ParseKeyTests(unittest.TestCase):
    def test_a_bare_key_is_one_press(self):
        self.assertEqual(parse_key(["select"]), ("select", None))

    def test_hold_alone_keeps_pyatvs_one_second_hold(self):
        # Steps written before the timed hold (key:left:hold moving the pointer 640 to 780
        # points, key:play_pause:hold playing a page's video) must keep doing what they did.
        self.assertEqual(parse_key(["left", "hold"]), ("left", PYATV_HOLD))
        self.assertEqual(parse_key(["play_pause", "hold"]), ("play_pause", PYATV_HOLD))

    def test_hold_takes_seconds_like_wait(self):
        # Device checklist item 89 holds Select, Left and Right for about 3 s.
        self.assertEqual(parse_key(["select", "hold", "3"]), ("select", 3.0))
        self.assertEqual(parse_key(["right", "hold", "2.5"]), ("right", 2.5))

    def test_the_bounds_themselves_are_allowed(self):
        self.assertEqual(parse_key(["select", "hold", "0.1"]), ("select", HOLD_MIN_S))
        self.assertEqual(parse_key(["select", "hold", "10"]), ("select", HOLD_MAX_S))

    def test_holds_out_of_range_are_refused(self):
        # A hold of 0 is no hold, and a typo such as 30 would keep a button down on a TV
        # someone may be about to use.
        for seconds in ("0", "0.05", "-3", "10.5", "30", "inf", "nan"):
            with self.subTest(seconds=seconds), self.assertRaisesRegex(ValueError, "0.1 to 10"):
                parse_key(["select", "hold", seconds])

    def test_malformed_holds_are_refused_not_read_as_a_press(self):
        # Before the timed hold, key:select:hld pressed Select once without a word; a step
        # that does something other than what it says misleads the check it is part of.
        for args in (
            ["select", "hold", "3s"],
            ["select", "hold", ""],
            ["select", "hold", "3", "4"],
            ["select", "hld"],
            ["select", "3"],
        ):
            with self.subTest(args=args), self.assertRaises(ValueError):
                parse_key(args)

    def test_unknown_keys_are_refused(self):
        for args in (["enter"], [""], []):
            with self.subTest(args=args), self.assertRaisesRegex(ValueError, "Unknown key"):
                parse_key(args)


class FakeAPI:
    """Records the Companion HID commands it is sent, and the waits in between."""

    def __init__(self):
        self.log = []

    async def hid_command(self, down, command):
        self.log.append(("down" if down else "up", command))

    async def sleep(self, seconds):
        self.log.append(("wait", seconds))


class PressKeyTests(unittest.TestCase):
    def test_up_does_not_wait_for_the_answer_to_down(self):
        # On a slow network the wait made the press long enough for a held menu. This TV answers
        # nothing until it has both.
        log, both = [], asyncio.Event()

        class SlowAPI:
            async def hid_command(self, down, command):
                log.append(("down" if down else "up", command))
                if len(log) == 2:
                    both.set()
                await both.wait()

        asyncio.run(asyncio.wait_for(press_key(SlowAPI(), "Select"), 1))
        self.assertEqual(log, [("down", "Select"), ("up", "Select")])


class HoldKeyTests(unittest.TestCase):
    def test_the_button_is_down_for_the_whole_wait(self):
        api = FakeAPI()
        asyncio.run(hold_key(api, "Select", 3.0, sleep=api.sleep))
        self.assertEqual(api.log, [("down", "Select"), ("wait", 3.0), ("up", "Select")])

    def test_an_interrupted_hold_still_lets_the_button_go(self):
        # Ctrl-C during a hold must not leave Select down on the TV, where it would keep the
        # video at 2x for whoever picks up the remote next.
        api = FakeAPI()

        async def cut_short(seconds):
            raise asyncio.CancelledError

        with self.assertRaises(asyncio.CancelledError):
            asyncio.run(hold_key(api, "Select", 3.0, sleep=cut_short))
        self.assertEqual(api.log, [("down", "Select"), ("up", "Select")])


if __name__ == "__main__":
    unittest.main()
