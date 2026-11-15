# Swapping the first two or the last two tiles shows no slide

Status: fixed (dfbfbe78)

Seen by the owner on the TV on 2026-11-15: in Move on the start page's
Favorites, carrying a tile between places 1 and 2 (either way), or between
the last two, put it there without the slide every other step has.

Reproduced in the tvOS 27.2 simulator with `-WBTestMove favorites`, on a
video (`xcrun simctl io <udid> recordVideo`) cut into frames: on Right
from place 1 the two tiles cross-faded where they stood; on the next Right
the tiles slid past each other.

Cause: `OptionalAction`, which gives a tile its Move Left and Move Right
only where they apply, was written
`if isOn { content.accessibilityAction(…) } else { content }`. SwiftUI
treats the two branches as two different views. Move Left exists everywhere
but place 1 and Move Right everywhere but the last place, so a step between
places 1 and 2 changed both tiles' Move Left, and a step between the last
two their Move Right. The tiles were removed and inserted with a new
identity, which fades, instead of being moved, which slides. A step
anywhere else changed neither, so it slid.

Fix: the condition moved inside the actions
(`content.accessibilityActions { if isOn { Button(…) } }`), so the tile
is the same view whatever its place. The sidebar's Move Up and Move Down
and Tab History's Open in New Tab had the same shape and got the same
fix. Checked on video again: 1 to 2, 2 to 1, 9 to 10 and 10 to 9 slide.

A UI test cannot see it: XCUITest reads where an element ends up, not how
it got there. What guards it instead is `mise run lint:conditional-modifier`
(`scripts/lint/conditional-modifier.py`, with its tests), which refuses a
modifier under an `if` with the bare view in the `else` anywhere in the
app.
