# axe 2.3.0 to 2.4.1 refuse key presses in an Apple TV simulator

Status: fixed here by our own key tool, `scripts/sim/press.sh`

Found on 2027-01-01, when a full check failed `e2e` and `e2e-secure` (24 of
174 checks) on code whose quick phone checks had passed an hour before.

## What happened

An update of the Mac's Homebrew tools that morning had brought axe 2.4.1:

```text
$ axe key 79 --udid <sim-udid>
Error: AXe cannot send input to this simulator: its device type has no profile AXe can read. Use a device type that ships with Xcode. No input was sent.
```

The phone suites and the pool's key check press the Siri Remote's keys with
`axe key`. The quick suites the merge gate runs press none, so the gate
stayed green. axe's changelog says that `axe key` and `axe button` stopped
working on Apple TV simulators in 2.3.0; the fix (its pull request 120) is
merged but in no release yet.

The pool's claim had seen it: both simulators of the run were handed out
with "still does not take key presses after a reboot". The check read only
whether the screen changed and threw away axe's exit status and message, so
it blamed the simulator and rebooted it for nothing.

## Fix

- `scripts/sim/press.sh` builds `scripts/sim/press.m`, which sends Xcode's
  own keyboard message through SimulatorKit. It needs Xcode only, so an
  update of another tool cannot break the presses. A press takes 0.3 s.
- The phone suites, the pool's check, `now-playing.py` and `menu-flash.py`
  use it. Each now fails with the tool's reason when a press cannot be sent.
- The pool's check names a press that could not be sent and does not reboot
  the simulator for it.

`axe` stays for one thing: taps on the iPhone simulator in
`scripts/screenshots/run.mts`.

## Checked

tvOS 27.2 simulator, Xcode 27.2: 8 of 8 Down presses moved the focus in
Settings; Select, Menu and a hold of 1.2 s arrive. A try of axe 2.4.1 in
between does not stop later presses (twice, 4 of 4 arrived after it).

The simulator of the failed run took no presses from our tool either until
it was rebooted, with no error. That is the older fault
([`2026-11-15-sim-stops-taking-key-presses.md`](2026-11-15-sim-stops-taking-key-presses.md)),
whose cause is still unknown; the pool's check still finds it.
