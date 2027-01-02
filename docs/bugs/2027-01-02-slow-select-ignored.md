# A Select held for 0.4 s does nothing in Settings

Status: fixed (8569b502)

Found on 2027-01-02. In Settings > General a Select held for 0.4 s or longer
did nothing, on a choice row and on a row of the list it opens. Seen on the
Apple TV in a Release build too: the window got a Select of 0.49 s and the
list stayed open. Apple's own Settings takes presses of up to a second. A
person's press easily lasts 0.4 s, so the browser seemed to drop presses.

## Cause

Not ours, and not only SwiftUI's. A bare app with one control, and nothing of
the browser in it, showed the same
([the probe](../research/2027-01-02-slow-select-probe/Probe.swift), tvOS 27.2
simulator; "yes" means that the control acted once; 0.4 s lies at the edge, so
there it can go either way from run to run):

| Control | 0.1 s | 0.4 s | 0.6 s | 1.0 s | 2.0 s |
| --- | --- | --- | --- | --- | --- |
| SwiftUI `Form`: a button, a link, a switch | yes | no | no | no | no |
| SwiftUI `List`: a button, also beside a row with a menu | yes | edge | no | no | no |
| SwiftUI button outside a list, also beside a button with a menu | yes | yes | yes | yes | yes |
| The same with an empty `contextMenu` | yes | no | no | no | no |
| `UITableView`, `UIButton`, a `UIAlertController`'s button | yes | yes | yes | yes | no |
| `UITableView` whose delegate answers for menus, with none | yes | edge | no | no | no |
| SwiftUI `Form`, its table's menu interaction removed | yes | yes | yes | yes | no |
| SwiftUI `Form` and `List`, with the fix | yes | yes | yes | yes | no |

SwiftUI draws a `List` and a `Form` as a `UITableView` whose delegate answers
for held menus, also when no row has one. UIKit then adds a
`UIContextMenuInteraction` to the table. Its press recognizer (named
`com.apple.UIKit.keyPressClickDriverPrimary`) begins 0.4 s after Select went
down, asks for the row's menu, gets none and cancels itself. By beginning it
has already ended the table's own recognizer, which would have selected the
row. The plain `UITableView` with such a delegate shows that without SwiftUI,
and with the interaction removed SwiftUI's table takes presses of a second.
Apple's Settings does not lose them, so its lists seem to have no such
interaction.

A button outside a list has no table. It loses a slow press only when it has a
`contextMenu` with nothing in it; there the SwiftUI button itself gives up, and
keeping UIKit's recognizer out does not help.

## How far it reached

Select held on each kind of control in the app
([`holds.mts`](../research/2027-01-02-slow-select-probe/holds.mts), Debug
build, tvOS 27.2 simulator, one press each). The simulator's 0.4 s lies at the
edge, a little before or after the recognizer.

| Control | 0.1 s | 0.4 s | 0.6 s and 1.0 s, before | 0.4 to 1.0 s, now |
| --- | --- | --- | --- | --- |
| Settings: a page's row, a choice row, a choice, a switch, a button | acts | mostly nothing | nothing | acts |
| Website Settings: a row | acts | acts | nothing | acts |
| Sidebar: New Tab, Settings | acts | now and then | nothing | acts |
| Sidebar: a tab's row | acts | acts | its menu | acts or its menu at 0.4 s, then its menu |
| Toolbar, start page and All Tabs: a button without a menu | acts | acts | acts | acts |
| Toolbar's All Tabs, a start page tile, a tab's card | acts | acts, nothing or its menu | its menu | acts or its menu at 0.4 s, then its menu |
| Page menu: a row; search screen: a row | acts | acts | acts | acts |
| The app's questions and a page's alert | acts | acts | acts | acts |
| A page: a button, a link | acts | acts | the page's hold | the same |

## Fix

`SlowSelect`, one recognizer on the window, for every list of the app. When
Select goes down on a row, it asks the table for the row's menu, as the system
would 0.4 s later. With a menu it stays out. Without one it begins, and the
only recognizer it prevents is the menu's. So the table's own recognizer
selects the row when Select is let go:

- **No double action.** `SlowSelect` selects nothing itself.
- **Another screen comes up during the press:** the system drops the press, and
  nothing acts. In the simulator it drops the next press too, with the fix and
  without it.
- **The focus leaves the row during the press** (the row goes, the app moves the
  focus): the system selects the row that has the focus at the end. For a
  short press that stays as tvOS has it. For one of 0.4 s or more, which did
  nothing before, `SlowSelect` drops the selection.
- **A cancelled press** selects nothing.

The profile picker's cards had an empty menu while the picker is locked; they
have none now.

Compared, and turned down:

- **Remove the table's menu interaction.** It needs a way to find every table,
  and the sidebar has rows with menus beside rows without.
- **Answer `gestureRecognizerShouldBegin` for the table.** That is the system's
  own question, but the table is SwiftUI's class, so it needs a swizzle of
  `UITableView` in the whole app.
- **Select the row ourselves after a slow press** (`didSelectRowAt`, or the
  accessibility activation Tap to Click uses). Then the app has to know
  whether the system took the press too, or it acts twice.
- **Other views instead of `Form` and `List`.** They would act, and lose the
  system's look and focus in every screen.

`SlowSelect` names one private recognizer by its public `name`. If a later tvOS
renames it, slow presses are lost again and nothing else changes; the two
checks below notice.

## Left

Tab History's map has one button for all its pages, whose menu is empty while
a folded run of pages has the focus. By the table above a slow Select does not
unfold it then (not tried in the app).
Taking the menu off and on with the focus would make the button a new view and
lose the focus.

## Tests

- `HeldMenuTests/testASlowSelectIsAPressOnRowsWithoutAMenu`: Select held 0.6 s
  opens a Settings row's list and takes a choice, once. The other tests of
  the class hold that a card, a tile and a sidebar row keep their menus.
- `ProfileTests/testPINLocksAndUnlocks` holds Select 0.6 s on the locked picker.
- The focus that leaves the row and the screen that comes up during a press
  were tried in the probe only (`-kind focus-move`, `row-gone` and `cover`).
- `mise run tv-check`: "a slow Select on a row of a list is a press".
