# Turning off Request Desktop Website still sends a Mac user agent

Status: fixed (97e6dbec)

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

Read, with the agents `engine.md` measured on tvOS 27.2. Confirmed by a
failing test: `SiteSwitches.toggled(requestDesktop: nil, fallback:
.desktop)` gave `.appleTV`.

## The fix (97e6dbec)

The owner's choice: with Default at Desktop, off now asks as an iPhone,
so the site serves its mobile page. With Default iPad or iPhone, off goes
back to Default; with Default Apple TV the switch starts off, and on is
Desktop. The "(default)" label fix is on main (`6730f90d`).

`SiteSwitchesTests` checks each default, and for every default and site
choice that turning the switch off never leaves a Mac string the user did
not choose as Default. That check fails on the old code. Not checked in
the simulator.
