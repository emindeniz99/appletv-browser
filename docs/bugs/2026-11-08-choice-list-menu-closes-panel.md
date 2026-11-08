# Menu in a choice list in This Site closed the whole panel

Status: fixed (b4a9f86)

Found while regrouping This Site: Menu in a choice row's list (Pointer
Mode, and the new quick row's Request As) closed This Site instead of
going back to it. Settings' lists went back as expected. The focus UI
test `testThisSiteListsAndPrivacyRows` reproduces it: with the fix taken
out, it fails at "Menu in Pointer Mode's list left This Site" on code
that was unchanged from main. Why This Site differs from Settings was not
found; both close on Menu with an `onExitCommand` around their navigation
stack (`PanelContainer` and `SettingsView`). Fixed in `b4a9f86`: the list
(`ChoiceList`) handles Menu itself and goes back. A page of its own for
This Site's Privacy & Security rows had the same problem even with its
own handler, so those rows unfold in place instead.
