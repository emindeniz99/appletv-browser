# A phone command that waited runs in the browser a quick switch left

Status: fixed (45eff1ee)

Found by the review of 2026-12-23 (L2). In 0.9.0 and before.

A command from the phone closes the screen that is open on the TV first, and
runs when it has gone (`PhoneRemote.whenFree`). A profile switch that comes
right behind it does not wait for a screen that is closing already, so it can
begin and end before that.

## What went wrong

The check after the wait asked whether a switch runs. By then none did. The
command ran in the browser that had been left:

- New Tab, or an address to open in a new tab, made a tab in its empty list,
  and saving that list replaced the old profile's saved tabs with that one.
- The tab's web view was made on the store of the profile open now, in no
  window.

Seen in the simulator on `e4f5dc3a` (Release), with no flag to slow anything:
Tab History open, then an address for a new tab and a switch, sent together.
UIKit called the closing screen's completion after the window had its next
browser. The phone heard nothing. The old profile, opened again, had one tab,
the phone's page, and had lost its own. The web view on the wrong store is from
reading the code.

## Fix

- `TabManager.hasLeft`: once its profile is left, a tab manager saves nothing
  and opens nothing. A tab asked for is closed from the start.
- A closed tab makes no web view (`BrowserTab.makeWebViewIfNeeded`).
- `ProfileSwitch.isLeaving(browser)` is true while a browser is left and ever
  after. What waits for a screen to close asks it:

| What waited | Now |
| --- | --- |
| Phone: open, new tab, favourite, Home, Tab History | the notice "The TV is busy, try again" |
| Phone: a shared link, and the TV's yes to one | the same notice; the yes no longer opens it in the profile that came next |
| Phone: Play/Pause and seek in a page | the old tab's title is not sent to the next profile's phones |
| `appletvbrowser://` links, Top Shelf, Siri's addresses | open in the next profile, also when it is open already |
| Siri: New Private Tab, Go to Start Page | run in the next profile |
| A link in an extension's popup or options page | not opened: the extension is the old profile's |
| An install sheet a phone or an address asked for | not shown |
| The page menu's rows and other screens' own buttons | nothing: they act on the shown tab, and a left browser has none |

Test: `SwitchCommandTests/testAPageThatWaitedForAScreenReachesNoProfileAfterAQuickSwitch`.
