# The phone types into the TV's open search screen (C61)

From the new-user walkthrough of 2026-12-17, finding 7: the TV's search
screen says to type on the phone, but the phone's Type tab showed its own
address box, and nothing reached the TV's field until Open closed the
screen.

- The open search screen goes to the phone as a prompt marked `search`,
  with no title and never the field's text, in private tabs too.
- Type shows "The TV asks for a search or website". Fill puts the text in
  the TV's field, where the suggestions follow it; Fill and Go searches or
  opens it as Return would.
- The field gets one write per Fill and none while it is edited, the rule
  from [`2026-11-07-iphone-typing-loses-characters.md`](../../bugs/2026-11-07-iphone-typing-loses-characters.md).

The approaches compared, and why the others lost, are in
[`c61-phone-types-into-tv-search.md`](../candidates/c61-phone-types-into-tv-search.md).

Checks: `RemoteStateTests.searchPrompt` (the state's prompt in normal
and private tabs), e2e.mts's "search screen" section (a search prompt,
Fill keeps the screen open with the text, Fill and Go opens the page) and
e2e-secure's "the search screen from the phone" (the panel's card and its
Go), both in the quick tier.

Commit: `04ea6ca1`.
