# The menu's PAGE row ran off both screen edges

Status: fixed (cfecb74)

On the owner's TV the Play/Pause menu was cut off left and right. Pause
Blocking had been added to the PAGE row inside `if let blocking =
state.siteBlocking`, which made nine buttons (the menu's rule is eight at
most) and removed the button where it did not apply (the rule is to dim
it). Fixed in the commit that adds `testMenuRowsFitTheScreen`: Scroll Mode
moved to the GO row, Pause Blocking is always in PAGE and dimmed without a
site. The test opens the menu on a page and on the start page and checks
every row for at most eight buttons, all inside the screen; with the fix
taken out it fails at "menu.toggleMode on /find is cut off".
