"""Tests for atv_connect.py: mise run test:scripts"""

import asyncio
import contextlib
import io
import unittest

from atv_connect import connected


class Dropped(Exception):
    pass


def attempt(*outcomes):
    """Runs `connected` over a connect that raises or returns each of `outcomes`; the result and how
    many were used."""
    used = []

    async def connect():
        used.append(outcomes[len(used)])
        if isinstance(used[-1], Exception):
            raise used[-1]
        return used[-1]

    try:
        with contextlib.redirect_stderr(io.StringIO()):
            return asyncio.run(connected(connect, (Dropped,), pause=0)), len(used)
    except Exception as error:
        return error, len(used)


class ConnectedTests(unittest.TestCase):
    def test_a_connection_the_tv_drops_is_opened_again(self):
        self.assertEqual(attempt(Dropped(), "atv", "another"), ("atv", 2))

    def test_a_tv_that_never_answers_is_still_an_error(self):
        error, used = attempt(Dropped(), Dropped(), Dropped(), "late")
        self.assertIsInstance(error, Dropped)
        self.assertEqual(used, 3)

    def test_any_other_error_ends_it_at_once(self):
        error, used = attempt(ValueError(), "atv")
        self.assertIsInstance(error, ValueError)
        self.assertEqual(used, 1)


if __name__ == "__main__":
    unittest.main()
