# A list turned on in Settings never took effect, and nothing said so

Status: fixed (da173e9)

The owner turned on Fanboy's Annoyances (catalog list `adguard-122`) on
the TV (main `aa29d66`). The log showed the fetch, `Block list adguard-122:
new text, 2131 KB in 0.4 s` at 11:58:13 UTC, and then nothing about block
lists while the app stayed in front and played video: no `Converted block
list group …` line, no new `Block lists ready`, and no error in Settings.

Cause: a minute earlier the owner had also turned on Web Annoyances
Ultralist (`adguard-201`), whose fetch the log showed as `fetch failed`.
Its address in AdGuard's catalog is a file of 33 lines with no rule in it,
only eight `!#include filters/<name>.txt` lines. The app took that for an
error page (`looksLikeFilterList` wanted at least one rule), and would have
refused the includes anyway (`FilterListText.includeURL` allowed no folder
in the name; uBlock Origin allows any file below the list's folder). Both
lists are annoyances, so they share a group. Converting the group fetched
the Ultralist again, found it "not a filter list", and returned nil with no
log line, so Fanboy's Annoyances, in the same group, never converted
either. The over-limit exit first suspected was not it: with Fanboy's
Annoyances the annoyances group is 31,769 rules.

Reproduced in a simulator (Release build of main, both lists turned on in
the choices): `Block list adguard-201: fetch failed in 0.6 s`, then only
the bundled annoyances group compiled, as on the TV. With Fanboy's
Annoyances alone the group converted in 1.1 s and compiled in 3.2 s.

Fixed in the commit that adds `BlocklistConversionTests`:

- a list of only `!#include` lines counts as a filter list, and an include
  may name a file in a folder below the list's (never `..`, an absolute
  path or a `%`);
- every way a conversion stops is a `ConversionFailure` that the log
  writes with the group, the step and the numbers, and Settings > Ad
  Blocking shows under the compiled lists; `convert` throws instead of
  returning nil, so a new exit cannot be silent;
- the log also names the groups a refresh converts and why, the start of
  each conversion, a fetch failure's reason, and the app leaving the front
  in the middle of a conversion.

Checked in the same simulator with the fix, in the state the TV was in
(Ultralist's fetch failed and backed off, Fanboy's Annoyances waiting):
`Block list groups to convert: annoyances (no JSON made from exactly its
lists; new text in adguard-122)`, `Converting block list group annoyances:
lists adguard-4, fanboy-cookiemonster, adguard-122, adguard-201,
ublock-unbreak; 6188 KB of filters`, converted to 34,864 rules in 1.4 s,
compiled in 4.0 s, `Block lists ready: 369607 rules`. With an HTML page
put in place of the Ultralist's cached text, the log said `Block list group
annoyances was not converted (reading the lists): adguard-201 is not a
filter list (42 bytes); it keeps its last good JSON` and Settings > Ad Blocking
showed the same line under the compiled lists. Not yet seen on the TV.

Still true after the fix: one list that cannot be read holds back its whole
group, the other new lists in it included. Settings and the log now say
which list and why.
