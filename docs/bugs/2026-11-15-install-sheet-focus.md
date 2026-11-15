# A page could open an install sheet with Install in focus

Status: fixed (56c2a93e)

Found by the publishing checks before the repository goes public, by
reading the code; the first part is reproduced by
`InstallSheetTests.testSelectOnANewSheetInstallsNothing`.

Seen: a page that loads a `.user.js` address (or a `.crx` or `.xpi` one)
opens the install sheet (`BrowserTab` cancels the load and asks for the
sheet), and focus landed on Install, the sheet's first button. One press of
Select meant for the page installed whatever it sent. The storage UI test
relied on exactly that.

Also: a script with the same name and namespace as an installed one, from
another address or a file, replaced it in place (`UserscriptLibrary.install`
keeps the id), so it kept the hosts the user had let the old one reach
(stored under the id) and its private-tab switch, and the sheet said only
"Replaces version …".

Fix: both install sheets give focus to Cancel (`defaultFocus`); the storage
test now moves up to Install. A script that replaces another by name and
namespace alone and comes from somewhere else
(`InstalledUserscript.isFromAnotherSource`: another address, a file, or
the phone's editor for one from an address; an update or an edit never
counts) is flagged on the sheet in the warning colour, with where the old
one came from. Installing it forgets the hosts answered for the old one,
stored and in memory, and turns it off in private tabs. Its stored values
stay, as the sheet says.
