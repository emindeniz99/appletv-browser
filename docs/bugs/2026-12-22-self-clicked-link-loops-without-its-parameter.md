# A page that clicks itself back to a tracking parameter loaded for ever

Status: fixed (4a7e93f9)

Found on 2026-12-22 while adding the lists' `$removeparam` rules, by reading
the code, and reproduced in the simulator on 2026-12-23. No site is known to
do it.

A clicked link loads again without its tracking parameters. The code took
only clicks, so that a redirect or a script that put a parameter back could
not make a loop. But a script can click a link too, and WebKit reports that
as a link activation, exactly as the user's click
([`engine.md`](../engine.md#automatic-redirects)). A page that finds its
parameter missing and clicks a link to itself with it got the cleaned
address back, found it missing again, and so on.

It did not need the new rules: any parameter in ClearURLs' rules does it.

## Fix

`CleanedClicks`, one per tab and in memory: a link that would open an
address a cleaned link opened in the last 10 seconds loads as it is written.
The address compared is the cleaned one, so a page that writes a new value
each time, or two pages that send the tab to each other, end too.

## The test

`RemoveParamTests/testAListsRuleCleansAClickedLinkAndCannotLoop` on test
page 61. With the guard taken out, the server saw `cleaned` again and again;
with it, `start`, `cleaned`, `kept` and nothing more.
