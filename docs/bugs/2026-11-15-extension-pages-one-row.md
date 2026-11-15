# Select on an extension's Options opened its Popup too

Status: fixed (aeca2f80)

Found while fixing
[`2026-11-15-add-profile-picture-not-taken.md`](2026-11-15-add-profile-picture-not-taken.md),
by looking for the same shape elsewhere. Settings > General > Extensions
and an extension's own page put its Options and Popup buttons side by side
in one Form row (`ExtensionPageButtons`). tvOS focuses such a row as one
cell, and Select on it runs every button in it.

**Reproduced** in the tvOS 27.2 simulator (`WB-Pool-tv2`, Debug) with the
test server's extras extension, which has both pages:
`ExtensionPagesTests/testOptionsAndPopupOpenOnePageEach` installs it,
opens Settings > General > Extensions and presses Select on the Options
row. It failed with "Select on Options opened Popup too".

**Fix** (`aeca2f80`): Options and Popup are each a system row of their
own, in the Extensions list and on the extension's page. The same test
passed: Select on Options opens only the options page, and on Popup only
the popup.

**Against the next one:** `lint:form-rows` (`106f7f30`,
`scripts/lint/form-rows.py`) fails on a stack or grid of several
system-style controls in a file with a Form or List. A search of the app
for that shape found these two rows and no others
([`testing.md`](../testing.md#rows-with-several-buttons)).
