# Tab History showed a private tab's earlier pages to the phone

Status: fixed (a7faa1d)

Found while adding the phone's held Back, which opens Tab History. Over a
private tab the phone's screen list keeps only the browser's own controls,
those with an accessibility identifier, and Tab History's rows have one
(`tabHistory.page`). The texts the list hides named only each private
tab's current page: its title, address, host and site. A row for an
earlier page on another host (a search before the result, say) reached a
paired phone with its title and full address. It could be reached before
the phone command too, by opening Tab History with the Siri Remote while
a phone was connected.

Fixed in `a7faa1d`: `PrivateTabs.revealingTexts` adds every page of the
tab's navigation tree, and `PhoneScreen.privateTexts` uses it. The test
`PrivateHistoryTests` reproduced it first: with the old texts the earlier
search page's row was listed; with the fix only Close is. Not checked on
the TV.
