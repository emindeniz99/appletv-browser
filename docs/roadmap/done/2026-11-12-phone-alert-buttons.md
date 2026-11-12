# The phone presses every alert's buttons

Branch `fix/phone-alert-buttons`, 2026-11-12. Fixes
[the phone's dead alert buttons](../../bugs/2026-11-10-phone-alert-buttons-do-nothing.md).

## What changed

Every alert and list to choose from in the app is now `TVDialog`
(`Browser/UI/TVDialog.swift`), drawn in SwiftUI and presented over the
screen the way the TV's own questions are. A phone lists its buttons and a
tap presses them, as for any other control
([`remote.md`](../../remote.md#the-screen-list)). Before, the phone listed
them and a tap did nothing.

The cause was wider than the bug said: SwiftUI's `.alert` and
`.confirmationDialog` present a `UIAlertController` on tvOS too (agent
access names it `PlatformAlertController`), so Settings' and the panels'
confirmations were dead from the phone as well, Delete Profile among them.
An alert's buttons are private UIKit views holding private actions;
`accessibilityActivate` returns false on them and nothing public runs one.

Converted, 25 in all, each phone-reachable except Can't Play This Video:

- UIKit: a page's `<select>` list, Hide This Element?, Web Engine
  Unavailable, Let *script* Reach *host*?, a page's `alert`, `confirm` and
  `prompt`, Search for "…" instead?, *host* has no secure connection, Sign
  In to *host*, This Connection Is Not Secure, an extension page's
  `<select>` list, and Can't Play This Video (over the native player, where
  the phone lists nothing; converted so the lint needs no exception).
- SwiftUI: Reset *app*?, Clear Cache?, Remove *phone*?, a paired phone's
  choices, Add a List by Address, The list was not added, Clear data for
  *site*?, Reset *site*?, Clear all browsing history?, Add Rule and Edit
  Rule, The rules are too long to keep, a search engine's choices, Delete
  *profile*?, and Remove from iCloud? (Settings > iCloud, which reached main
  while this branch was open and failed `lint:alerts` there).

Texts, roles and identifiers are the same, except that a text field is
listed on the phone by its placeholder (it was a blank row), and side by
side buttons keep one height when a title wraps. What tvOS's alert did on
the Siri Remote is kept, measured in the tvOS 27.2 simulator and written as
`DialogLayout` in BrowserCore with tests: two buttons side by side with
Cancel on the left, more stacked with Cancel last; focus on the preferred
button, else the first ordinary one, else Cancel (Delete and Cancel start
on Cancel; a page's `confirm` starts on OK); a text field first; Menu as
Cancel, and an alert with only OK ignores Menu. Each action runs after the
dialog has gone, as a UIKit handler did, so the 0.5 s waits before a
second question in Settings and Search Engines are gone. A dialog closed
from outside (a profile switch, Home from the phone) answers nothing, and a
page's dialog then still replies "dismissed" (`OnceReply`).

The phone's Back answers a dialog's Cancel, and closes one without Cancel.
A button whose title is the page's words (a `<select>`'s options) carries no
identifier, so a phone does not list it while a private tab is on screen.
The questions only the Siri Remote may answer ("Allow a new phone?",
"Allow Trusted Rules?") stay as they were: their own SwiftUI views with
`tvOnly.` identifiers.

Not phone-reachable and unchanged: context menus (opened only by a held
Select on the Siri Remote) and the native player's own menus.

## The class

`mise run lint:alerts` (`scripts/lint/alerts.py`, part of `mise run lint`)
fails on `UIAlertController`, `UIAlertAction` or SwiftUI's `.alert`,
`.confirmationDialog` and `.actionSheet` in `Browser/`. A use that must stay
goes into `scripts/lint/alerts.allow` with its reason; none does. On main
before this branch it reported every alert above.

The phone remote's end-to-end checks press Delete Profile (`e2e.mts`) and
Hide This Element? (`e2e-addons.mts`) from the phone's list (`ctl`) instead
of the Siri Remote's keys through `axe`.

## Checked

Tests, all in the tvOS 27.2 simulator: `DialogLayoutTests` (8),
`SettingsCatalogTests`, `test_alerts.py` (5) and the rest of
`mise run test:scripts`, every package test (`mise run test`, 1,607; the
two opt-in tests, `benchmark` and `writeGolden`, skipped as always), the UI
tests that found alerts by `app.alerts` (`ProfileTests`: 2,
`FocusTransitions`: `testPageDialog`, `testRemoveOnePairedPhone`,
`testThisSiteChoicesAndReset`, `PlayerAndSignIn`: 3, the sign-in ones with
the keyboard's Next), `mise run e2e` (93 of 93) and `mise run e2e-secure`
(186 of 186) after the merge with main. A first e2e run failed its profile
checks because `axe` arrows were being dropped in that simulator (Edit
Profile never opened), and e2e-secure then stopped at a phone that was not
paired; both passed in the same simulator erased and claimed again.

By hand, from the phone channel (`ctl` from the listed controls, `btn
back`): a page's `confirm` (OK, Cancel, Back), `alert` (OK, Back; the Siri
Remote's Menu ignored), `prompt` (OK with the field's text), a page's
`<select>` (an option chosen, then Back), Sign In (Sign In, Cancel), Search
for "…" instead? (Search), Clear all browsing history? (Clear, listed red),
a search engine's choices (Make Default, then Change Keyword…, whose sheet
opened at once). With the Siri Remote: the prompt's field opened the
keyboard, the typed text came back into the dialog, and OK returned it.

Not checked by hand: Settings' other dialogs (Reset, Clear Cache, Remove
*phone*, a paired phone's choices), This Site's, Ad Blocking's and My
Filters' (their rows were off screen for agent access, or need a paired
phone), Remove from iCloud? (its
row is dimmed without iCloud in the simulator), HTTPS-Only, Let *script*
Reach *host*?, Web Engine Unavailable, Can't Play This Video and an
extension page's list. They share the one `TVDialog` with the checked
ones; the UI tests above drive This Site's Reset and Remove *phone* with
the Siri Remote.

## Commits

- `4905264` docs(remote): describe the app's own dialogs, which the phone can press
- `ef8a0d6` fix(remote): draw alerts in SwiftUI so the phone can press their buttons
- `8eea286` test(remote): press Delete Profile and Hide from the phone in e2e
- `b55fb54` chore(lint): fail on a system alert, whose buttons a phone cannot press
- `4279759` fix(remote): name a dialog's fields on the phone, keep its buttons level
- `fd5c29a` fix(remote): ask Remove from iCloud? in a dialog the phone can press
