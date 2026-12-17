# C61: the phone types into the TV's open search screen

Area: Phone remote. From the new-user walkthrough
([`research/2026-12-17-new-user-walkthrough.md`](../../research/2026-12-17-new-user-walkthrough.md),
finding 7); also seen in the first walkthrough on 2026-12-16, which noted
it without filing it.

Done on 2026-12-18 ([`2026-12-18-phone-types-into-search.md`](../done/2026-12-18-phone-types-into-search.md)).

**What tripped.** After pairing, the TV's search screen says "Type on
your phone with the phone remote." With that screen open, the phone's
Type tab shows its own address box ("Open", "Open in New Tab"), not the
TV's field, and no red dot marks Type. Typing there leaves the TV's field
empty until Open runs the search and the screen closes. A page field's
prompt does reach the phone ("The TV asks for …", Fill and Fill and Go),
so the two TV text screens behave differently.

**Options.**

- Treat the open search screen as a prompt: the phone's Type tab shows
  "The TV asks for a search or address", and what the phone types appears
  in the TV's field as it is typed.
- Keep the address box, and change the TV's hint to say what it does:
  "Or type it on your phone: Type > Open."

Effort S. Risk low.

## Approaches compared

| | A: the search screen as a prompt | B: change the TV's hint | C: mirror each keystroke |
| --- | --- | --- | --- |
| The TV's field shows the phone's text | on Fill | never | as it is typed |
| Same as a page field | yes: "The TV asks for …", red dot on Type, Fill and Fill and Go | no: two ways to type | no: a page field fills on Fill |
| Suggestions on the TV | for the filled text | none until Open | for every keystroke |
| New wire format | an optional `search` flag on the prompt | none | a message per keystroke, and the field written while edited |
| Risk | low | none | the field is written while it may be edited elsewhere: the iPhone's Apple TV keyboard lost text that way ([`2026-11-07-iphone-typing-loses-characters.md`](../../bugs/2026-11-07-iphone-typing-loses-characters.md)) |

Chosen: **A**. The phone's Type tab shows "The TV asks for a search or
website" while the TV's search screen is open; Fill puts the text in the
TV's field, where the TV's suggestions follow it, and Fill and Go searches
or opens it as Return on the TV would. B leaves the walkthrough's surprise
in place and only explains it. C would be closer to typing on the TV, but
writes the field on every keystroke, the pattern that bug fixed. Runner-up:
C, if Fill turns out too slow on the TV.
