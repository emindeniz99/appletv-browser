# The log tells what a private tab played on YouTube

Status: fixed (46b54ed5)

Found by the review of 2026-12-23 (L4). The native player's lines are in the
releases since SponsorBlock came, the page player's in 0.9.0.

In a private tab or as Guest, a YouTube video with a sponsored part left lines
such as `SponsorBlock: skipped sponsor in the page from 125 s to 190 s`. Only
YouTube has them, so they name the site. SponsorBlock's database is public, so
the two times often name the video.

A line can name a site without an address in it. Every `Diagnostics.log` call
of the app was read for that (462 of them). These could:

| Line | What it told | In a private tab now |
| --- | --- | --- |
| SponsorBlock's, from the page's player, the native player and the lookup | YouTube, and the video | nothing |
| "A page asked for the YouTube app", "Opening the youtube app" | YouTube | "another app" |
| "Native player failed: …" with the system's text | the host, for a certificate error | the error's domain and code |
| "PDF from (private tab) (…, 1234567 bytes)" | the file, by its exact length | the length is left out |
| A userscript's or an extension's error, refused request, answer to "may it reach this host", or missing API | the add-on's name, so its site when it is made for one | "A userscript in a private tab", "An extension in a private tab" |
| An error in code an extension put into the tab | the page, when the error quotes it | that it failed |
| "A block list's $removeparam rule took too long" with the rule | the site, when the rule is for one | that a rule stopped |

A normal tab's lines are as they were. Left as they are: positions, stalls and
skips in the native player, which say that some video played; and an extension's
background page starting or stopping. That page is one for all tabs and starts for
normal ones too, but an extension for one site that is on in private tabs does
show there that one of its pages was opened.

## Fix

`Diagnostics.log(_:isPrivate:_:)` writes nothing for a private tab.
`DiagnosticsLog.addOn` and `DiagnosticsLog.failure` word the lines that stay.
`mise run lint:private-log` fails on a line that names SponsorBlock, YouTube, a
host, a scheme, a system error's text or an add-on in a tab without asking
whether the tab is private; `scripts/lint/private-log.allow` lists the others
with the reason.

Tests: `PlaybackHardening/testASponsorSkipInAPrivateTabIsNotInTheLog`,
`DiagnosticsLogTests`, `scripts/lint/test_private_log.py`.
