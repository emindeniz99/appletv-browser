"""Tests for crash_report.py: mise run test:scripts"""

import json
import os
import subprocess
import tempfile
import unittest

from crash_report import report


def write_ips(folder, threads, timestamp="2026-11-06 22:27:36.00 +0300"):
    """A minimal .ips file: the header line, then the body, as the TV writes them."""
    header = {"timestamp": timestamp, "os_version": "Apple TVOS 27.2", "slice_uuid": "00ff"}
    body = {
        "usedImages": [{"name": "Browser", "base": 0}, {"name": "WebCore", "base": 4096}],
        "threads": threads,
        "faultingThread": 0,
        "exception": {"type": "EXC_BREAKPOINT", "signal": "SIGKILL"},
    }
    path = os.path.join(folder, "Browser-test.ips")
    with open(path, "w", encoding="utf-8") as handle:
        handle.write(json.dumps(header) + "\n" + json.dumps(body))
    return path


def frame(symbol):
    return {"imageIndex": 1, "imageOffset": 16, "symbol": symbol}


MAIN = {"queue": "com.apple.main-thread", "frames": [frame("WebCore::Page::~Page()")]}


class CrashReportTests(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.mkdtemp()

    def test_a_crash_with_pages_in_the_app_process_says_so(self):
        # docs/bugs/2026-11-06-now-playing-webkit-crash.md: the crash came from the UIWebView
        # engine (WebKitLegacy runs pages in the app, on its WebThread), and was then tried for
        # days against WKWebView, whose pages live in another process. The report must say
        # which engine crashed, or the next one is chased in code that no longer runs.
        legacy = {"name": "WebThread", "frames": [frame("-[WebDataSource dealloc]")]}
        text = report(write_ips(self.folder, [MAIN, legacy]), None, [])
        self.assertIn("WebKitLegacy", text)
        self.assertIn("not WKWebView", text)

    def test_a_wkwebview_crash_names_no_legacy_engine(self):
        text = report(write_ips(self.folder, [MAIN]), None, [])
        self.assertNotIn("WebKitLegacy", text)

    def test_an_unknown_build_is_dated_against_main(self):
        # With no install record the build is unknown; the newest commit on main before the
        # crash bounds what the build could contain, so a crash from before a rewrite shows it.
        repo = os.path.join(self.folder, "repo")
        os.makedirs(repo)
        git = ["git", "-C", repo, "-c", "user.name=t", "-c", "user.email=t@example.com"]
        subprocess.run(["git", "init", "-q", "-b", "main", repo], check=True)
        for subject, date in (("older", "2026-11-06T20:00:00+03:00"), ("newer", "2026-11-07T00:22:00+03:00")):
            env = dict(os.environ, GIT_AUTHOR_DATE=date, GIT_COMMITTER_DATE=date)
            subprocess.run(git + ["commit", "-q", "--allow-empty", "-m", subject], check=True, env=env)
        text = report(write_ips(self.folder, [MAIN]), None, [], repo=repo)
        self.assertIn("build unknown", text)
        self.assertIn("main before the crash:", text)
        self.assertIn("older", text)
        self.assertNotIn("newer", text)


if __name__ == "__main__":
    unittest.main()
