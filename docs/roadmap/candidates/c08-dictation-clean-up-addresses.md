# C8: dictation clean-up for addresses

Area: Input. Row C8 of the candidates table in
[`research/2026-11-08-comparison.md`](../../research/2026-11-08-comparison.md#candidates).

Done on 2026-12-18 as the first option below
([`2026-12-18-dictated-addresses.md`](../done/2026-12-18-dictated-addresses.md)).

**The problem.** Dictation in the address field writes an address as it
heard it: "example dot com", "w w w example dot com", "Hacker news.com",
"Example.com." with a full stop. All of these searched. `SpokenInput`
already turned Siri's spoken addresses into addresses.

**Options.**

1. Clean only for Go to and Return, never in the field, and only when the
   text came in as dictation or reads as spoken, and the result is an
   address. Taken: a typed search is never changed, and the field keeps
   its one-way flow from the keyboard (the iPhone keyboard lost
   characters when the app wrote the field while it was edited).
2. Rewrite the field after dictation. The person sees the address, but
   writing the field while the phone's keyboard edits it is the bug that
   made the field one-way.
3. Clean every text that would make an address. "hacker news.com" typed as
   a search would open a site.

**Telling dictation from keys.** UIKit tells a text view about dictation
(`insertDictationResult`), but the search field belongs to
`UISearchController`, and the phone's keyboard edits it through a remote
session. So a change that puts in two characters or more at once counts
as dictation: keys add one at a time, and the field turns autocorrection
off, on the phone's keyboard too. Whether tvOS 27 dictation arrives in one
change or several is checklist item 110.
