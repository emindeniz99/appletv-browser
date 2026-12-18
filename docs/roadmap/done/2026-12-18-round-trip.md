# The path and round trip in This phone (C43)

- This phone's Connection row shows "Home network · 7 ms" or "Protected
  connection · 7 ms", with no address or host.
- The time comes from the keepalive: the panel adds a probe number `p`,
  and the TV sends it straight back from the server's queue. No new
  endpoint or message type; an older TV ignores `p` and the row shows the
  path alone.
- The probe goes out when the socket opens, when This phone opens and
  every 15 s.

The approaches compared are in
[`c43-path-round-trip-panel.md`](../candidates/c43-path-round-trip-panel.md).

Checks: `RemoteServerTests` (`keepAliveRoundTrip`, `keepAliveEchoValues`),
e2e-secure's "the round trip in This phone" over the secure transport and
"the round trip over the WebSocket", both in the quick tier, and device
checklist item 109d.

Commit: `b31f08d1`.
