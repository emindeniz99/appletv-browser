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

    def test_the_package_tests_pass(self):
        self.assertEqual(test_continuations.main(), 0)


if __name__ == "__main__":
    unittest.main()
