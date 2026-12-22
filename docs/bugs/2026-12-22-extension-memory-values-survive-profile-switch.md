# What an extension kept in memory follows it into another profile

Status: open

Found on 2026-12-22 by the review of everything since `00282b28`
([audit](../audits/2026-12-22-review-since-1203.md), L2), low. Line
numbers are main `70ccaf23`.

## What happens

Two profiles have the same extension. In the first, the extension stores
something from a private tab, or in `storage.session`. After a switch, the
same extension in the second profile reads both: the session values
everywhere, the private ones from a private tab when it is on there. They
stay until the app ends, also after the last private tab closes and after
the extension is deleted and installed again.

An ad blocker or a password helper may keep hosts or page data there, so
one person's private browsing can reach another person's profile.

## Cause

`ExtensionHost.sessionValues` and `privateValues`
(`Browser/Extensions/ExtensionHost.swift:243-245`) are kept for the whole
run and keyed by the extension's id, which comes from its address and is
the same in every profile. `ProfileContext.activate` stops the background
pages and calls `ExtensionRules.reset()` and `UserscriptHost.endProfile()`.
The second clears the same kind of values for userscripts. Nothing does it
for extensions. `ExtensionLibrary.remove` does not clear them either.

`ExtensionAPIState.listeners` and `activeTabGrants` are kept the same way.
They hold event names and tab numbers, no page data.

## Suggested fix (small)

An `ExtensionHost.endProfile()` beside the userscripts' one, which clears
all four, and the same for one id when an extension is deleted. Whether the
private values should also go when the last private tab closes is a choice:
[`privacy.md`](../privacy.md) says "for the run" today.

## To confirm in the app

Read from the code, not run. A UI test with the fixture extension in two
profiles: write `storage.session` in one, switch, read it in the other.
