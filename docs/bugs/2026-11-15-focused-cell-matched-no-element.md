# A tap on a focused sidebar row found no focused element

Status: fixed (abbe7589)

Seen on `feat/remote-input-round2` (tvOS 27.2 simulator, under XCUITest):
with Tap to Click on, a tap (agent access's `key tap`) on the sidebar's
focused Settings row did nothing, and the screen capture answered
`nothing-focused`. The phone remote's Select goes through the same capture
(`PhoneScreen.select`), so it missed the row the same way.

Cause: the capture (`AgentInspector.capture`) tells which element has
focus by the focused item's frame. It takes the element that overlaps that
frame most, by at least a quarter (`AgentSnapshot.bestOverlap`). In a list
row the focused item is the cell, and the accessibility element is the
button inside it, which is only as large as its text: the Settings cell
was 600 x 66 and its button 161 x 35, about a seventh of the cell. No
element reached a quarter, so none was focused.

Fix: when no element overlaps enough, the one pressable element that lies
wholly inside the focused frame stands for it. With two or more inside, it
is still none, so a container around several buttons never picks one.
`AgentSnapshotTests.buttonInsideCell` checks both cases with the frames
from the sidebar. Not checked on the Apple TV, where the cell and button
sizes may differ.
