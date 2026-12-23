# Words that can be a spoken address cannot be searched

Status: fixed (3c861e16)

Found on 2026-12-23 in the [0.9.0 walkthrough](../research/2026-12-23-walkthrough-0.9.0.md), tvOS 27.2 simulator. Typing "cooking with dot
art" in the search screen offered "Go to cookingwith.art" and nothing that
searched for the words. Return opened the address too.

**Cause.** The row for what you typed is either Go to or Search. A spoken
address (`SpokenInput.typedAddress`) takes the place of the words, and the
search went with it.

**Fix.** When such an address is made from several words, a search for the
words as typed follows it. Go to stays first and Return still opens it: that
is what dictation's leftovers are for. A plain address gets no search row, as
before, with a full stop after it too.

`SearchRowsTests` has both.
