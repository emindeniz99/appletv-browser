# The update UI tests fail in a Release build

Status: fixed (48a4831)

The milestone check of 2026-11-16 (main `603e148`, Release build, tvOS 27.2
simulator) failed three of `UpdateCheckTests`' four tests: "the launch
sent no request to the feed" and "no update notice". The pre-public
cleanup (`5f684c1`) made a Release build ask only an https feed, and the
tests point `-WBUpdateFeedURL` at the test server's mock, which is plain
http on `127.0.0.1`. Debug runs, where the tests were written, still ask
http, so nothing failed until the check built Release.

Fix: plain http to the device's own loopback is asked in every build
(`UpdateCheck.isLoopback`). https protects a feed from anyone on the
network, and a loopback address never leaves the device. A feed on any
other http address stays refused in Release, with package tests for the
look-alikes (`127.0.0.1.example.com`, `128.0.0.1`).
