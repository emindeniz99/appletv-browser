# The first secure-transport press failed on a freshly installed app

Status: closed

`scripts/remote/e2e-secure.mts`, check "a press in the panel reaches the
TV over the secure transport (Menu opens the menu)": the first press after
pairing, menu open before false, after false. It failed now and then, and
on every run of the add-ons branch after main gained the extension
compatibility round (`643bdc1`). The same press over the WebSocket later
in the run passed.

**Cause: the test, not the app.** Reproduced on main `2ba2da9` in the
tvOS 27.2 simulator: it failed on every run with a freshly installed app
and passed on every run with the app's data kept from a run before. A
temporary log line in `PhoneRemote.press` showed what was on screen when
the phone's Menu arrived:

```text
remote Phone paired over the secure transport (1 paired)
remote PROBE button menu presented UIHostingController<ControlsGuideView> screen 1
```

A profile's first launch opens the Remote Controls Guide over the browser
(`settings.showHints`, `BrowserViewController.viewDidAppear`). Over any
screen other than the menu, Play/Pause does nothing, from the Siri Remote
("Play/Pause tap: screen open, nothing") and from the phone alike, so the
phone's Menu could not open the menu until the guide was closed. The
script launches with `-WBProfile default`, and a simulator claimed from
the pool has the app installed fresh (`mise run sim -- claim` uninstalls
it), so every run on a fresh claim met the guide; a run on a simulator
whose default profile had seen it passed. That is the "now and then", and
the "every run" came from agents claiming fresh simulators, not from the
extension code: nothing in `643bdc1` touches the guide, the phone's
buttons or the secure session, and the failing press reached the TV
(the log line above) over the secure transport.

A phone user does not meet this: pairing needs the TV's menu (the code is
under Phone Remote), so the guide is closed by then. After a switch to a
new profile from the phone the guide does open on the TV; the phone lists
its controls and its Back closes it.

**Fix (in the test).** Before the first press, `e2e-secure.mts` waits for
the guide and closes it with the panel's Back, as a person would, in a
check of its own ("a fresh profile opens on the Remote Controls Guide, and
Back in the panel closes it"); with no guide (a profile that saw it
before) it prints so. `pressMenu` now prints the screen the phone listed
before each press, so a screen in the way names itself. Fresh install,
after the fix: 47/47 in the quick tier.

`e2e.mts` was not affected the same way: its first commands open pages,
and `PhoneRemote.whenFree` closes a screen over the browser first, so the
guide is gone before its Menu check
([`2026-11-08-e2e-failed-under-load.md`](2026-11-08-e2e-failed-under-load.md)
stays open).
