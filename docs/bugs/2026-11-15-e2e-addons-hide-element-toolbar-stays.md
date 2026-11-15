# e2e-secure's Hide an Element check finds the toolbar still up

Status: open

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

Next: decide whether Hide an Element should lower the toolbar and start the
picker on the page (the Siri Remote path has the same question), or the check
should press Menu first; then run the full e2e-secure.
