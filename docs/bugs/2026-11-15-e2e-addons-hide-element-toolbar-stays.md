# e2e-secure's Hide an Element check finds the toolbar still up

Status: fixed (66d3963)

Found on 2026-11-15 in a full `e2e-secure` run on `fix/all-tabs-far-current`
(tvOS 27.2 simulator, Debug). Three add-ons checks failed in a row: "an
element hidden on the TV is listed under its site on the phone" (after 76 s),
then "Delete, after its question, removes the script from the TV", then
"Library > My Filters opens with the rules in a box that neither corrects nor
capitalizes".

The check (`scripts/remote/e2e-addons.mts`) raises the toolbar, opens the page
menu, Website Settings, then Hide an Element, and moves the phone's pointer to
pick an element. After Hide an Element the panel closes onto the raised
toolbar, focus on the address, so there is no pointer: agent access answers
"No pointer on this screen" to a move, the picker never asks "Hide This
Element?", and the next checks start from the wrong screen.

The same state shows on the base build, `287b7be`, by agent access with the
same steps, so the branch did not cause it. Likely since design stage 6a or
6d moved Website Settings under the toolbar.

## Cause and fix

The app, not the test. Website Settings is reached through the toolbar's page
menu, and Hide an Element closed the panel and started the picker with the
toolbar still raised over the page. Over a raised toolbar the pointer is hidden
and focus stays in the toolbar, so the Siri Remote's moves went to the toolbar
as well, not only the phone's. The picker could be used only after Back or
Down lowered the toolbar.

Fixed in `66d3963`: `startElementPicker` lowers a toolbar raised over the page
the way a page chosen from a toolbar screen does (`pageChosen`), so the picker
starts with focus on the page and the pointer showing. Menu stops it as before,
and focus stays on the page. `FocusTransitions/testHideAnElementLowersTheToolbar`
failed with focus on the toolbar's Page Menu and passes now. A full
`e2e-secure` run then passed every add-ons check (the hidden element listed,
Unhide, Delete, My Filters), 187 of 188 checks, twice; the one failure, both
times, was a subtitles check the picker does not touch
([bug](2026-11-15-e2e-subtitles-remove-replay.md)).
