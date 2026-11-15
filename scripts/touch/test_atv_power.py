"""Tests for atv_power.py: mise run test:scripts"""

import asyncio
import unittest
from types import SimpleNamespace

from atv_power import STEPS, power_step


class FakeTV:
    """Records the power commands it gets and reports the attention states it is given, one
    per read; the last one repeats."""

    def __init__(self, *states):
        self.sent = []
        self.states = list(states)
        self.reads = 0

        async def turn_off():
            self.sent.append("turn_off")

        async def turn_on():
            self.sent.append("turn_on")

        async def fetch_attention_state():
            self.reads += 1
            name = self.states.pop(0) if len(self.states) > 1 else self.states[0]
            return SimpleNamespace(name=name)

        self.power = SimpleNamespace(turn_off=turn_off, turn_on=turn_on)
        api = SimpleNamespace(fetch_attention_state=fetch_attention_state)
        self.remote_control = SimpleNamespace(main_instance=SimpleNamespace(api=api))


def run(tv, step, settle=1.0):
    return asyncio.run(power_step(tv, step, settle=settle, poll=0.01))


class PowerStepTests(unittest.TestCase):
    def test_sleep_turns_the_tv_off_and_waits_until_it_says_asleep(self):
        # The TV takes a moment to go to sleep; checklist item 66's "(slept)" path needs it
        # really asleep before the app is relaunched, not just the command sent.
        tv = FakeTV("Awake", "Awake", "Asleep")
        self.assertEqual(run(tv, "sleep"), "Asleep")
        self.assertEqual(tv.sent, ["turn_off"])
        self.assertEqual(tv.reads, 3)

    def test_wake_turns_the_tv_on_and_waits_until_it_says_awake(self):
        tv = FakeTV("Asleep", "Awake")
        self.assertEqual(run(tv, "wake"), "Awake")
        self.assertEqual(tv.sent, ["turn_on"])

    def test_a_tv_that_never_gets_there_returns_what_it_said_instead_of_hanging(self):
        # atv.py fails the run on anything but the wanted state, so an ignored sleep is never
        # mistaken for a slept TV, and the step ends after its settle time.
        tv = FakeTV("Awake")
        self.assertEqual(run(tv, "sleep", settle=0.05), "Awake")
        self.assertNotEqual(STEPS["sleep"][1], "Awake")

    def test_the_screen_saver_is_not_sleep(self):
        # The screen saver is not sleep (device checklist 66): the app's "(slept)" reason
        # needs the TV asleep, so a sleep step that only reaches the screen saver fails.
        tv = FakeTV("Screensaver")
        self.assertEqual(run(tv, "sleep", settle=0.05), "Screensaver")


if __name__ == "__main__":
    unittest.main()
