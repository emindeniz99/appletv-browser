# A phone of another profile read in the log what was played on YouTube

Status: fixed (18fe8e1f)

Found while [private tabs' lines](2026-12-23-log-names-a-private-tabs-video.md)
were fixed. In the releases since the log can be read on the phone.

The diagnostics log is one for the device. A line with an address carries the
place of the profile that wrote it, and a phone of another profile sees
"(another profile)" in the address's place
([Diagnostics on the phone](../remote.md#diagnostics-on-the-phone)). A line
such as `SponsorBlock: skipped sponsor from 61 s to 95 s` has no address, so it
got no tag and every phone read it. Only YouTube has these segments and their
database is public, so the times often name the video. "Opening the youtube
app" told the site in the same way.

`DiagnosticsReader.tellsSite` knows these lines. They carry the tag now, and
for a phone that may not see them the whole message is "(another profile)", or
"(address hidden)" for a line from before the tag while a profile has a PIN.
The profile's own phone reads them as before.

A new kind of line that tells a site without an address has to be added to
`tellsSite`. `mise run lint:private-log` stops at such a line and asks about
private tabs, which is the moment to think of this too.

Test: `DiagnosticsReaderTests/linesThatTellTheSiteAreHidden`.
