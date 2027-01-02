# A block list's pop-up rules also block embedded frames

Status: fixed (e45092ef)

Found on 2027-01-02 by reading, from a report at AdGuard's converter
([issue 125](https://github.com/AdguardTeam/SafariConverterLib/issues/125)),
then shown in the simulator. In every release so far.

## What happened

A list's `$popup` rule is for a window a page opens. A frame from the same
address, inside a page, was blocked too. With `/popup-rules/popup$popup` in
My Filters, `/popup-rules` ([`test-pages.md`](../test-pages.md), 12o) showed
only its plain frame; now it also shows the frame under the `$popup` rule.

## Cause

`BlockerEntryFactory` in the vendored converter writes `$popup` as
`"resource-type": ["document"]` and nothing more. WebKit counts the page in
a frame as a document as well. Since Safari 15 a rule can say
`"load-context": ["top-frame"]`; the converter used that for `$subdocument`
only. A rule with `$popup,subdocument` came out the other way round: frames
only, never the window.

## How much it mattered

Measured on the lists of 2026-12-23 with
[`frames.py`](../research/2027-01-02-popup-rules/frames.py):

- 2,857 block rules of the ads group and 2 of the badware group are for
  windows alone and reached frames. Most come from EasyList.
- **None of 40 well-known embeds** (YouTube, Vimeo, Spotify, Google Maps,
  reCAPTCHA, hCaptcha, Turnstile, Disqus, Stripe, PayPal and others) was
  stopped on an ordinary site, before or after.
- Nearly all the hosts are ad servers, and 1,659 of the 2,606 whole hosts are
  blocked by another rule as well. The rules that could hurt are the ones
  without a host: a few dozen sites have `*$popup,third-party,domain=<site>`,
  which stopped **every** frame of another site there, a player or a captcha
  included, and some match only part of an address (`/ads/click?`).

So for most people the change is small. No site was reported or tried.

## Fix

A fourth local change to the converter
([README](../../Vendor/SafariConverterLib/README.md)): a rule with `$popup`
gets `"load-context": ["top-frame"]`, unless it also names `$document` or
`$subdocument` (`$frame`). The idea is upstream's open
[pull request 127](https://github.com/AdguardTeam/SafariConverterLib/pull/127).
Ours differs in one case: there `$frame,xhr,popup` would stop reaching frames,
which that rule asks for. Two rules in our lists are written so.

`SafariListConverter.outputFormat` has a new name, so groups converted before
are converted again. **The bundled lists are made by `mise run blocklists`,
which has to run once after this**, or an install starts with the old ones.

What changes beside the frames:

- **Exceptions follow.** `@@…$popup` now frees windows only, as the lists mean
  it. Frames of some ad hosts (`ads.tiktok.com`, `ads.google.com`) that such
  an exception let through are blocked now by the hosts' own rules.
- **Two kinds of rule now do nothing.** `$popup,third-party` and
  `$popup,domain=…` (117 rules) never stopped a window in WebKit, where a
  window's page is its own site, first-party to itself. Blocking frames was
  all they did
  ([`windows.swift`](../research/2027-01-02-popup-rules/windows.swift), on the
  Mac). The pop-up guard still judges such windows
  ([`engine.md`](../engine.md#pop-ups-and-tab-unders)).
- **Rule count and compile time:** the count is the same. The ads group
  compiled in 5.96 s against 5.82 s on the Mac, medians of five, less than
  the spread between runs; its compiled file grew by 0.2 %
  ([`compile.swift`](../research/2027-01-02-popup-rules/compile.swift)).

## Not changed

`$document` rules still reach frames: 676 in the ads group and 3,020 in the
badware group. uBlock Origin and AdGuard mean the page itself by it. For the
malware lists a blocked frame is no loss, and it is another decision.

## Tests

- `SafariListConverterTests` ("A $popup rule is for windows alone …"), twelve
  rules; six of them failed before.
- `PopupRuleTests` (UI, tvOS 27.2 simulator): the frame loads, the frames under
  `$subdocument` and a plain rule do not; the same address in a window is
  blocked, and a `$subdocument` address in a window opens. The first failed
  before with only the plain frame.

`load-context` is as old as Safari 15, so the tvOS 26 floor has it; there is no
tvOS 26 device or simulator here to run it on. Not run on an Apple TV.
