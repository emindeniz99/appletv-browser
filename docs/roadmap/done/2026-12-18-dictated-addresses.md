# Dictated addresses in the address field (C8)

Rank 12 of the 2026-12-17 candidate ranking. Dictation writes an address
as it heard it, and the search screen searched for the words.

- Go to and Return take the address dictation meant
  (`SearchSuggestions.submission`, `SpokenInput.typedAddress`): "example
  dot com", "example nokta com" and the other languages' dots Siri's
  addresses already used, a spelled-out "w w w", the Voice Control tokens
  tvOS dictation sometimes leaves (`w\letter`, `\dot`; the forms from a
  tvOSBrowser fork, [`SOURCES.md`](../../SOURCES.md)), a full stop after an
  address, Turkish "İ". The field is never rewritten.
- Only text that came in as dictation, or reads as spoken, changes, and
  only into an address. Dictation is a change that puts in two characters
  or more at once (`SpokenInput.isDictatedChange`); it also lowers
  capitals and runs up to three words before the first dot together. A
  typed "hacker news.com" stays a search; a keyword search keeps its text.
- Siri's addresses (`SpokenInput.address`) use the same rules, so "Hacker
  News dot com" said to Siri opens `hackernews.com` too.

The options compared are in
[`c08-dictation-clean-up-addresses.md`](../candidates/c08-dictation-clean-up-addresses.md).

Checks: `SpokenInputTests` (English and Turkish spoken forms, searches that
stay searches dictated or typed, the dictation guess), `SearchRowsTests`
(the Go to row, Return, a typed search, a keyword),
`SearchScreenTests.testASpokenAddressGetsGoToTheCleanedAddress` (types the
test server's address in spoken form, gets its Go to row, and Return opens
it). What tvOS 27 dictation writes in the field is device checklist item
110.

Commit: `6bceea9f`.
