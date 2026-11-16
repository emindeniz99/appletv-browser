"""Tests for devlock-run.py: a task or script that calls devlock directly fails on every machine
without it, so the lint must catch each way of writing that call and leave comments and the
wrapper alone."""

import importlib.util
import pathlib
import tempfile
import unittest

spec = importlib.util.spec_from_file_location("devlock_run", pathlib.Path(__file__).with_name("devlock-run.py"))
devlock_run = importlib.util.module_from_spec(spec)
spec.loader.exec_module(devlock_run)


def checkout(files: dict[str, str]) -> pathlib.Path:
    root = pathlib.Path(tempfile.mkdtemp())
    for name, text in files.items():
        (root / name).parent.mkdir(parents=True, exist_ok=True)
        (root / name).write_text(text)
    return root


class DevlockRunTests(unittest.TestCase):
    def test_this_repository_passes(self):
        self.assertEqual(devlock_run.findings(devlock_run.ROOT, devlock_run.repository_files(devlock_run.ROOT)), [])

    def test_each_way_of_calling_it_is_a_finding(self):
        # A task line, a script line (after exec and an env prefix), and a spawn from TypeScript
        # or Python: each one stops a contributor's run with "devlock: command not found".
        files = {
            "mise.toml": 'run = "devlock run native-tests \\"tests\\" 1200 -- swift test"\n',
            "scripts/a.sh": 'WB=1 exec devlock run merge-gate "gate" 3600 -- "$0"\n',
            "scripts/b.mts": "spawnSync('devlock', ['run', 'x', 'r', '60', '--', 'true']);\n",
            "scripts/c.py": 'subprocess.run(["devlock", "run", "x", "r", "60", "--", "true"])\n',
        }
        found = devlock_run.findings(checkout(files), list(files))
        self.assertEqual([line.split(":")[0] for line in found], list(files))

    def test_the_wrapper_comments_and_docs_may_name_it(self):
        files = {
            devlock_run.WRAPPER: 'exec devlock run "$name" "$reason" "$ttl" -- "$@"\n',
            "scripts/a.sh": '# takes the lock, like devlock run would\n"$root/scripts/lock.sh" run x "r" 60 -- true\n',
            "scripts/b.mts": "// devlock run, through scripts/lock.sh\n",
            "docs/testing.md": "devlock run native-tests is what the wrapper calls\n",
        }
        self.assertEqual(devlock_run.findings(checkout(files), list(files)), [])

    def test_other_devlock_commands_are_not_findings(self):
        # The pool and the owner's TV hold use acquire and release on purpose: a lock that
        # outlives one command, which only devlock can hold.
        files = {"scripts/a.py": 'devlock("acquire", "appletv", REASON, str(TTL), token=TOKEN)\n'}
        self.assertEqual(devlock_run.findings(checkout(files), list(files)), [])


if __name__ == "__main__":
    unittest.main()
