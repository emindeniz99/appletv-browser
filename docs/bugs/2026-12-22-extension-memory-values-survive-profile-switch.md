# What an extension kept in memory follows it into another profile

Status: fixed (547ff494)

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

## Fix

`ExtensionMemory` (BrowserCore) holds both kinds of value.
`ExtensionHost.endProfile()` empties it at a switch, with the listeners and
the `activeTab` grants, and `forget(_:)` does so for one extension when it
is deleted. What private tabs wrote ends with the last private tab
(`PrivateSession.end`), as everything else private does.

Two more of the class, fixed with it:

- A private tab's write to `storage.session` landed in the values normal
  tabs read. It goes to the private side now.
- A userscript's values and answered hosts from private tabs lasted until
  the profile was left. They end with the last private tab too.

An extension's background page is one for all its tabs, as in Chrome: what
it stores itself of a private tab's message ends with the profile, not with
the last private tab ([`privacy.md`](../privacy.md)).

Tests: `ExtensionMemoryTests`, and
`ProfileTests/testAnExtensionsSessionValuesStayInTheirProfile`, a switch
between two profiles with the same extension. Without the fix the second profile's copy found the first one's value.
