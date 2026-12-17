"""Tests for observer-tokens.py: the media center's and the browser's dropped tokens fail, held ones pass."""

import importlib.util
import pathlib
import tempfile
import unittest

spec = importlib.util.spec_from_file_location(
    "observer_tokens", pathlib.Path(__file__).with_name("observer-tokens.py")
)
observer_tokens = importlib.util.module_from_spec(spec)
spec.loader.exec_module(observer_tokens)

# PageMediaCenter.init and BrowserViewController.viewDidLoad on main at 037feb4a: one of each per
# profile switch, never removed.
MISSED = """
    init() {
        // Interruptions of the app's own session.
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { note in
            Diagnostics.log(.video, "Audio session interrupted")
        }
    }
        NotificationCenter.default.addObserver(forName: KeepDefaults.writeRefused, object: nil, queue: .main) {
            [weak self] note in
            MainActor.assumeIsolated { self?.keepWriteRefused() }
        }
        let center = NotificationCenter.default
        center.addObserver(forName: .addOnsDidChange, object: nil, queue: .main) { _ in prune() }
"""

HELD = """
        interruptions = NotificationObservation(AVAudioSession.interruptionNotification) { note in
            log(note)
        }
        refusalObserver = NotificationCenter.default.addObserver(
            forName: KeepDefaults.writeRefused, object: nil, queue: .main
        ) { _ in }
        let observer = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in }
        var observers = [
            NotificationCenter.default.addObserver(
                forName: UserDefaults.sizeLimitExceededNotification, object: nil, queue: .main
            ) { _ in }
        ]
            observers.append(
                NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in })
        return center.addObserver(forName: name, object: nil, queue: nil) { _ in }
        NotificationCenter.default.addObserver(
            self, selector: #selector(websiteDataDidClear), name: .websiteDataDidClear, object: nil)
        // NotificationCenter.default.addObserver(forName: .old, object: nil, queue: .main) { _ in }
        token = center.addObserver(forName: name, object: object, queue: queue, using: block)
"""


class ObserverTokensTests(unittest.TestCase):
    def test_the_dropped_tokens_of_main_fail(self):
        self.assertEqual(
            observer_tokens.findings(MISSED),
            [
                (4, "AVAudioSession.interruptionNotification"),
                (10, "KeepDefaults.writeRefused"),
                (15, ".addOnsDidChange"),
            ],
        )

    def test_held_assigned_listed_selector_and_commented_observers_pass(self):
        self.assertEqual(observer_tokens.findings(HELD), [])

    def test_the_app_passes(self):
        self.assertEqual(observer_tokens.main(), 0)

    def test_a_stale_or_reasonless_entry_is_a_finding(self):
        with tempfile.TemporaryDirectory() as folder:
            allow = pathlib.Path(folder) / "observer-tokens.allow"
            allow.write_text(
                observer_tokens.ALLOW.read_text()
                + "Browser/Gone.swift | .gone | a reason\nBrowser/App/PressLog.swift | .x\n"
            )
            problems = observer_tokens.check(observer_tokens.ROOT, allow)
        self.assertEqual(len(problems), 2, problems)
        self.assertIn("not `path | name | the reason`", problems[0])
        self.assertIn("matches nothing any more: Browser/Gone.swift", problems[1])


if __name__ == "__main__":
    unittest.main()
