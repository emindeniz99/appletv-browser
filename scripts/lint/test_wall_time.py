"""Tests for wall-time.py: the bounds that failed on a starved runner must fail, their fixes pass."""

import importlib.util
import pathlib
import unittest

spec = importlib.util.spec_from_file_location("wall_time", pathlib.Path(__file__).with_name("wall-time.py"))
wall_time = importlib.util.module_from_spec(spec)
spec.loader.exec_module(wall_time)

# DeadlineTests before 2026-12-17, which failed on CI at 33.8 s, and the other bounds of that sweep.
MISSED = """
let start = ContinuousClock.now
let waited = ContinuousClock.now - start
#expect(waited < .seconds(30))
#expect(ContinuousClock.now - start < .seconds(30))
#expect(Date().timeIntervalSince(started) < 10)
#expect(now.awake > 0 && abs(now.awake - ProcessInfo.processInfo.systemUptime) < 1)
let made = clock.measure { data = encode() }
for duration in [made] { #expect(duration < .seconds(20), "\\(duration)") }
#expect(
    clock.measure { work() } < .seconds(1))
"""

FIXED = """
let finished = await Deadline.wait(for: task, atMost: .seconds(86_400))
#expect(finished)
let cost = try threadCPUTime { result = try rewrite(text) }
#expect(cost < .seconds(10), "\\(cost)")
#expect(StubServer.sent("/trickle") < 1000)
#expect(now.awake >= before - 0.001 && now.awake <= after + 0.001)
let giveUp = ContinuousClock.now + .seconds(60)
while !written(), ContinuousClock.now < giveUp { try await Task.sleep(for: .milliseconds(20)) }
#expect(suspended.total > .seconds(467) && suspended.total < .seconds(469))
let elapsed = [clock.measure { first = store.page() }]
print("pages: \\(elapsed)")
#expect(first.count == 51)
// #expect(ContinuousClock.now - start < .seconds(30)) was the bound that failed.
#expect(Date().timeIntervalSince(started) < 10)  // wall-time-ok: the schedule itself is timed
// wall-time-ok: a rotation is measured on the device's clock by design
#expect(ContinuousClock.now - start < .seconds(40))
"""


class WallTimeTests(unittest.TestCase):
    def test_the_bounds_that_a_starved_runner_broke_fail(self):
        self.assertEqual(wall_time.findings(MISSED), [4, 5, 6, 7, 9, 10])

    def test_signals_cpu_time_hang_budgets_and_opt_outs_pass(self):
        self.assertEqual(wall_time.findings(FIXED), [])

    def test_an_opt_out_needs_a_reason(self):
        self.assertEqual(wall_time.findings("#expect(ContinuousClock.now - s < .seconds(1))  // wall-time-ok:"), [1])

    def test_the_package_tests_pass(self):
        self.assertEqual(wall_time.main(), 0)


if __name__ == "__main__":
    unittest.main()
