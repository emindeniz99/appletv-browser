"""Tests for refusal-checks.py: an e2e check that proves "nothing happened" by waiting a fixed time
passes when the thing happens after it looked, so the lint must catch the two shapes such checks
took before docs/bugs/2026-11-21-e2e-refusal-checks-pass-under-load.md, and leave alone the ways
that prove a refusal: the TV's answer, a barrier, and a wait that says it is one (fixedWait)."""

import importlib.util
import pathlib
import tempfile
import unittest

spec = importlib.util.spec_from_file_location("refusal_checks", pathlib.Path(__file__).with_name("refusal-checks.py"))
refusal_checks = importlib.util.module_from_spec(spec)
spec.loader.exec_module(refusal_checks)


def checkout(files: dict[str, str]) -> pathlib.Path:
    root = pathlib.Path(tempfile.mkdtemp())
    for name, text in files.items():
        (root / name).parent.mkdir(parents=True, exist_ok=True)
        (root / name).write_text(text)
    return root


def found(text: str, name: str = "scripts/remote/e2e.mts") -> list[str]:
    root = checkout({name: text})
    return refusal_checks.findings(root, refusal_checks.scripts(root))


class RefusalChecksTests(unittest.TestCase):
    def test_this_repository_passes(self):
        self.assertEqual(refusal_checks.findings(refusal_checks.ROOT, refusal_checks.scripts(refusal_checks.ROOT)), [])

    def test_the_old_replay_check_is_a_finding(self):
        # e2e.mts before the fix: an accepted replay that acted after the second passed.
        text = (
            "phone.sendRaw(replayed!);\n"
            "await sleep(1000);\n"
            "check('a replayed message is refused', phone.state?.page?.title === 'A 1', phone.state?.page?.title);\n"
        )
        self.assertEqual(len(found(text)), 1)

    def test_a_promise_timer_wait_is_a_finding_too(self):
        text = (
            "  await new Promise((done) => setTimeout(done, 1000));\n"
            "\n"
            "  // the name is read on the watcher\n"
            "  check('an edit asks for its PIN and changes nothing yet',\n"
            "    asked !== null && nameOf() === original, `${nameOf()}`);\n"
        )
        self.assertEqual(len(found(text, "scripts/remote/e2e-profiles.mts")), 1)

    def test_an_answer_that_must_not_come_is_a_finding(self):
        # e2e.mts before the fix: 1.5 s, and 1 s, of no answer counted as a refusal.
        text = (
            "const early = enrolling.next((m) => m.t === 'state' || m.t === 'bundle', 1500);\n"
            "enrolling.send({ t: 'bundle' });\n"
            "check(\"before it enrols, the code's socket gets neither the panel nor the state\", (await early) === null);\n"
            "const unanswered = phone.next((m) => m.t === 'ui', 1000);\n"
            "check('without agent access, ui and press are refused',\n"
            "  (await unanswered) === null);\n"
        )
        self.assertEqual(len(found(text)), 2)

    def test_proven_refusals_and_declared_waits_pass(self):
        text = (
            # The TV's answer.
            "check('a press on a stale list is refused', !!(await stale));\n"
            # A barrier: the check looks once a later message's effect is there.
            "state = await phone.until((s) => clicked(s)?.where === 'B', 8000);\n"
            "check('a replayed message is refused', clicked(state)?.count === before + 1);\n"
            # A wait that says it is one.
            "const waited = await fixedWait(1500, 'a second connection');\n"
            "check('nothing reached the TV', tabs === before, waited);\n"
            # A poll for something that must happen is not a fixed wait.
            "for (let i = 0; i < 30 && phone.closed === null; i++) await sleep(100);\n"
            "check('a wrong key closes the socket', phone.closed === 1008);\n"
            # A positive answer compared with null the other way.
            "check('the code is told it was used', (await told) !== null);\n"
        )
        self.assertEqual(found(text), [])

    def test_only_the_e2e_scripts_are_read(self):
        text = "await sleep(1000);\ncheck('x', true);\n"
        self.assertEqual(found(text, "scripts/remote/e2e-panel.test.mts"), [])
        self.assertEqual(found(text, "scripts/remote/wb.mts"), [])


if __name__ == "__main__":
    unittest.main()
