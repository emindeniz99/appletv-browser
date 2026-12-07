# Turning off Request Desktop Website still sends a Mac user agent

Status: open

Found in the audit of what came from Webby
([`2026-12-07-webby-audit-ui.md`](../research/2026-12-07-webby-audit-ui.md), M8).

## What happens

With Request Websites As at its default, Desktop, the page menu's Request
Desktop Website is on for every site. Turning it off gives the site the
Apple TV agent, WebKit's own string, which is a Mac string without
`Version/` and `Safari/` ([`engine.md`](../engine.md#user-agent)). The site
still serves its desktop page, or a warning about the browser, and the
menu offers no way to a mobile page.

## The cause

`SiteSwitches.toggled` turns the switch off to Default, and to Apple TV
when Default is Desktop. Webby's menu button had the opposite slip: it
said "Mobile Site" and sent an iPad agent.

## Evidence

Read, with the agents `engine.md` measured on tvOS 27.2.

## Fix

When Default is Desktop, turn the switch off to the iPhone agent; or name
the Apple TV choice for what it sends. Decide it together with the
"(default)" label fix on `fix/agent-default-label`.
