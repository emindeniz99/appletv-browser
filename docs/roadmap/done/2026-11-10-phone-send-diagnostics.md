# Send to Phone, Diagnostics on the phone, and a port range per simulator

Asked for by the owner on 2026-11-10 (ROADMAP step 11, items 6 and 7:
"the phone does what the remote can't"); branch
`feat/phone-send-diagnostics`. Described in
[`remote.md`](../../remote.md#send-to-phone) (Send to Phone, Diagnostics
on the phone), [`storage.md`](../../storage.md#diagnostics-log),
[`privacy.md`](../../privacy.md#phone-remote) and
[`testing.md`](../../testing.md#the-simulator-pool).

**First, the test class behind a failed run.** Simulators share the
Mac's loopback, and every simulator's app listened on 47801 to 47803, so
an app left running in one pool simulator broke another agent's
`e2e-secure` in the other (2026-11-10). `-WBRemotePortBase <n>`
(`RemotePorts` in BrowserRemote) moves every port the remote opens, TCP
and the secure transport's UDP, to n to n + 2. Each pool simulator has a
fixed range (tv1 47811, tv2 47821, ios1 47831), written into its global
defaults at every claim, so any launch there uses it; the scripts pass
it too and look for the app only there (`scripts/sim/ports.mts`, a
UDID-derived range for other simulators). Without it the TV keeps 47801.

- **Send to Phone.** The menu's Library row has Send to Phone: the link
  under the pointer (or link mode's ring), else the page on screen, goes
  to every connected phone that may see the active profile, a private
  tab's too, since the owner pressed it; the log says that something was
  sent, never what. The phone shows "Sent from the TV" with Open on This
  Phone, Copy and Share where the browser has it, and keeps the last 10
  in its own storage, private tabs left out. This Site on the phone
  offers the TV's page the same way. Over plain HTTP, Copy falls back to
  `execCommand('copy')` and then to the address shown selected; Share
  shows only on the HTTPS public loader.
- **Diagnostics on the phone.** Library > Diagnostics: the TV's build,
  the unexpected ends (the crash marker's lines with their own build,
  process ends and memory warnings with the launch's), and the log
  newest first with search and a filter by kind; Save as File (a `.txt`
  through `FileReady`) and Clear Log after a question.
- **Privacy.** A log line that names an address now carries its
  profile's place (`[profile 2]`), and `DiagnosticsReader` in BrowserCore
  replaces what a phone may not see before the log leaves the TV:
  another profile's addresses become "(another profile)", untagged older
  lines are hidden while any profile has a PIN, and Guest sees no
  address. "Deleted profile N" lets the reader follow places as they
  move up.

Checked: BrowserCore `DiagnosticsReaderTests` (tags, redaction for
another profile, untagged lines with and without PINs, Guest, places
after a deletion, the kinds, the unexpected ends and their builds, the
address recognizer) and `MenuActionsTests`; BrowserRemote
`PhoneDiagnosticsRemoteTests` (the `diag` messages, the locks, `SentPage`'s
schemes), `RemotePortsTests`, `RemoteServerTests` (Send to Phone skips a
session locked to a PIN) and `PanelStringsTests`; the scripts'
`ports.test.mts` and `pool.test.mts`. In the tvOS 27.2 simulator,
`e2e-secure.mts` with the new `e2e-sendphone.mts` (14 checks) passed
172 of 172, after main's Add-ons and My Filters were merged in. Two pool
simulators ran the app at once, WB-Pool-tv1 on TCP and UDP 47811 and
WB-Pool-tv2 on 47821, and `e2e-secure` in tv2 passed while tv1's app kept
its ports. `e2e.mts` passed 93 of 93, and `mise run test` every package
suite (1,448 tests).

Only a real iPhone shows ([device checklist](../../device-checklist.md)
57 and 58): what Open on This Phone does from Safari and from the Home
Screen copy, whether `execCommand('copy')` reaches the clipboard over
HTTP, Share over HTTPS, and saving the log in Files.

Questioned: Clear Log from a Guest phone is refused (`guest-diagnostics`),
as Guest's Settings on the TV has no About; and a profile's place is not
stable across deletions, which the "Deleted profile N" line covers only
for deletions made after this change.

Commits: `814daff` (the port range), `1ca1662` (Send to Phone and
Diagnostics), `0b639b5` (the e2e check's file read), and the docs commit
after them.
