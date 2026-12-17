"""Tests for test-continuations.py: the waits that held a run past its time limit fail, their fixes pass."""

import importlib.util
import pathlib
import unittest

spec = importlib.util.spec_from_file_location(
    "test_continuations", pathlib.Path(__file__).with_name("test-continuations.py"))
test_continuations = importlib.util.module_from_spec(spec)
spec.loader.exec_module(test_continuations)

# DeadlineTests' gate and the redirect guard's waits before 2026-12-17, and a wait in a handler's
# onCancel rather than its operation.
MISSED = """
Task {
    await withCheckedContinuation { continuation in
        stored = continuation
    }
}
let refused = await withCheckedContinuation { continuation in
    guardian.answer { continuation.resume(returning: $0 == nil) }
}
await withTaskCancellationHandler {
    await work()
} onCancel: {
    Task { await withCheckedContinuation { waiting.append($0) } }
}
let value = try await withUnsafeThrowingContinuation { $0.resume(returning: 1) }
"""

# ProfileLeaveTests' and DeadlineTests' stand-ins since 2026-12-17, the labelled form, and opt-outs.
FIXED = """
await withTaskCancellationHandler {
    await withCheckedContinuation { waiting.append($0) }
} onCancel: {
    Task { @MainActor in self.answer() }
}
await withTaskCancellationHandler {
    if stuck {
        await withCheckedContinuation { continuation in
            let resumeNow = isOpen.withLock { open in
                return open
            }
        }
    }
} onCancel: {
    open()
}
await withTaskCancellationHandler(
    operation: {
        await withCheckedContinuation { waiting.append($0) }
    },
    onCancel: { open() })
await withTaskCancellationHandler { await withCheckedContinuation { waiting.append($0) } } onCancel: { open() }
// withCheckedContinuation in a comment is not a wait.
let text = "withCheckedContinuation { }"
// continuation-ok: resumed before it returns, by the call on the next line
await withCheckedContinuation { $0.resume() }
await withCheckedContinuation { $0.resume() }  // continuation-ok: resumed at once
"""


class TestContinuationsTests(unittest.TestCase):
    def test_waits_that_cancellation_cannot_end_fail(self):
        self.assertEqual(test_continuations.findings(MISSED), [3, 7, 13, 15])

    def test_waits_in_a_cancellation_handler_and_opt_outs_pass(self):
        self.assertEqual(test_continuations.findings(FIXED), [])

    def test_a_closed_handler_does_not_cover_what_follows(self):
        text = "await withTaskCancellationHandler {\n    await a()\n} onCancel: {\n}\nawait withCheckedContinuation { _ in }"
        self.assertEqual(test_continuations.findings(text), [5])

    def test_an_opt_out_needs_a_reason(self):
        self.assertEqual(test_continuations.findings("await withCheckedContinuation { _ in }  // continuation-ok:"), [1])

    def test_a_limit_past_the_time_limit_fails(self):
        # DeadlineTests and ProfileLeaveTests before 2026-12-17's second fix: a day's limit inside a
        # suite of 10 minutes and one of 1 minute.
        text = (
            "@Suite(.timeLimit(.minutes(10))) struct DeadlineTests {\n"
            "    #expect(await Deadline.wait(for: task, atMost: .seconds(86_400)))\n"
            "    limit: { $0.waits ? .seconds(600) : nil }\n"
            "    #expect(await Deadline.wait(for: task, atMost: .milliseconds(3_600_000)))\n"
            "}")
        self.assertEqual(test_continuations.long_limits(text), [2, 3, 4])

    def test_a_limit_below_the_time_limit_and_opt_outs_pass(self):
        text = (
            "@Suite(.timeLimit(.minutes(10))) struct DeadlineTests {\n"
            "    #expect(await Deadline.wait(for: task, atMost: .seconds(300)))\n"
            "    let finished = await Deadline.wait(for: task, atMost: .milliseconds(200))\n"
            "    // .seconds(86_400) in a comment is not a limit.\n"
            "    let text = \".seconds(7_200)\"\n"
            "    // time-limit-ok: a stored value, never waited for\n"
            "    let age = Duration.seconds(3_600)\n"
            "}")
        self.assertEqual(test_continuations.long_limits(text), [])

    def test_a_file_without_a_time_limit_is_not_judged(self):
        self.assertEqual(test_continuations.long_limits("#expect(suspended.total > .seconds(467))"), [])

    def test_a_test_s_own_shorter_limit_counts(self):
        text = (
            "@Suite(.timeLimit(.minutes(10))) struct A {\n"
            "    @Test(.timeLimit(.minutes(1))) func b() async {\n"
            "        _ = await Deadline.wait(for: task, atMost: .seconds(120))\n"
            "    }\n"
            "}")
        self.assertEqual(test_continuations.long_limits(text), [3])

    def test_the_package_tests_pass(self):
        self.assertEqual(test_continuations.main(), 0)


if __name__ == "__main__":
    unittest.main()
