# Step 3, privacy

Step 3, privacy (details in [`privacy.md`](../../privacy.md)): search
suggestions off by default, sent only to the chosen engine from an
ephemeral session and never from a private tab (`95a1be2`); site icons from
the site itself with a small cache in Caches, none for private tabs
(`848c124`); private tabs per tab instead of the global setting, with a
Private pill and tint, no history, no saved session, and the store dropped
with the last private tab (`08ea8fa`); sign-in prompt that shows the page's
host and binds its fields to the page's origin for AutoFill (`73caa20`);
https for hosts that only start with "localhost" (`fd6f363`); Clear
Cookies & Website Data covering the icon cache, the app's sessions and
Webby's leftovers (`4a2877c`). Google stays the default engine.
