#!/usr/bin/env python3
"""Tests for probe.py against hostile_server.py: each server misbehaviour must show up as the
problem the note names, and a well-behaved server must show none. If the probe stopped seeing a
misbehaviour, the checklist in the note would be checked against a blind tool.

Run: python3 -I docs/research/2026-12-13-native-player-loading/test_probe.py
"""

import io
import json
import os
import sys
import time
import unittest
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import hostile_server  # noqa: E402
import probe  # noqa: E402


class ProbeAgainstHostileServer(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.server = hostile_server.serve()
        cls.base = f"http://127.0.0.1:{cls.server.server_port}"

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()

    def problems(self, mode, profile="webkit", query="", seeks=3, **options):
        lines = probe.run(f"{self.base}/media/{mode}.mp4{query}", profile, seeks=seeks, pattern=True, **options)
        return lines, {problem for line in lines for problem in line["problems"]}

    def requests(self, key):
        with urllib.request.urlopen(f"{self.base}/state") as response:
            return json.load(response)["requests"].get(key, 0)

    def test_a_good_server_shows_no_problem_for_either_profile(self):
        # The baseline: without it every other assertion could pass on a probe that flags all.
        for profile in ("webkit", "loader"):
            with self.subTest(profile=profile):
                self.assertEqual(self.problems("good", profile)[1], set())

    def test_each_misbehaviour_is_named(self):
        expected = {
            "ignore-range": "range-ignored",
            "cap": "short",
            "no-content-range": "no-content-range",
            "star-total": "unknown-total",
            "wrong-start": "wrong-start",
            "accept-ranges-none": "no-accept-ranges",
            "drop": "body-short",
            "changing": "total-changed",
            "origin-required": "status-403",
        }
        for mode, problem in expected.items():
            with self.subTest(mode=mode):
                self.assertIn(problem, self.problems(mode)[1])

    def test_a_capped_answer_to_a_range_to_the_end_counts_as_short(self):
        # The loader streams `bytes=N-`; a server that answers 16 KB of it has not reached the end
        # of the file, and finishing the request there would tell AVFoundation it had.
        lines, _ = self.problems("cap", "loader")
        stream = next(line for line in lines if line["step"] == "stream")
        self.assertIn("short", stream["problems"])

    def test_gzip_hits_the_loader_but_not_webkit(self):
        # WebKit sends Accept-Encoding: identity on ranges; URLSession's default offers gzip, so
        # only the loader's requests get a compressed whole file whose length is not the file's.
        self.assertEqual(self.problems("gzip", "webkit")[1], set())
        self.assertTrue({"encoded-gzip", "range-ignored"} <= self.problems("gzip", "loader")[1])

    def test_hotlink_protection_checks_every_range(self):
        need = f"?need={self.base}/page"
        self.assertIn("status-404", self.problems("referer", query=need)[1])
        self.assertEqual(self.problems("referer", query=need, referer=f"{self.base}/page")[1], set())

    def test_the_loader_spends_a_counted_token_before_playback_starts(self):
        # A token good for three requests: WebKit's opening (bytes=0-1, then the first range)
        # leaves one for the tail; the loader's hand-off check and sniff use two before its own
        # stream, so its stream is the last good request and the tail already fails.
        referer = f"{self.base}/page"
        webkit, _ = self.problems("token", "webkit", query="?t=w&uses=3", referer=referer)
        loader, _ = self.problems("token", "loader", query="?t=l&uses=3", referer=referer)
        self.assertEqual([line["step"] for line in loader[:3]], ["hop-check", "sniff", "stream"])
        self.assertEqual([line["status"] for line in webkit[:3]], [206, 206, 206])
        self.assertEqual([line["status"] for line in loader[:4]], [206, 206, 206, 404])

    def test_an_expired_address_answers_410(self):
        self.assertIn("status-410", self.problems("expires", query=f"?exp={time.time() - 1:.0f}")[1])

    def test_a_short_lived_redirect_target_fails_when_kept(self):
        # Following the redirector each time works; keeping the signed target it handed out
        # (as MediaRedirects.crossHostTarget does at the hand-off) fails once its time is up.
        lines, problems = self.problems("redirect", query="?ttl=1", seeks=0)
        self.assertEqual(problems, set())
        self.assertTrue(lines[0]["hops"])
        target = probe.fetch(f"{self.base}/media/redirect.mp4?ttl=1", {}, 0, 1, True)["url"]
        time.sleep(1.5)
        self.assertEqual(probe.fetch(target, {}, 0, 1, True)["status"], 403)

    def test_parallel_ranges_meet_a_rate_limit(self):
        lines, _ = self.problems("parallel", seeks=0)
        statuses = [line["status"] for line in lines if line["step"] == "parallel"]
        self.assertIn(429, statuses)

    def test_addresses_are_never_printed_in_full(self):
        out = io.StringIO()
        probe.run(f"{self.base}/media/good.mp4?t=secret-token", "loader", seeks=1, out=out)
        self.assertNotIn("secret-token", out.getvalue())
        self.assertNotIn("/media/", out.getvalue())


if __name__ == "__main__":
    unittest.main()
