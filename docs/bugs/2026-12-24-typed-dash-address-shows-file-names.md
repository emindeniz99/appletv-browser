# A typed DASH address shows a run of file names and no way to play

Status: fixed (c51b9695)

Found on 2026-12-23 in the [0.9.0 walkthrough](../research/2026-12-23-walkthrough-0.9.0.md), tvOS 27.2 simulator. An address that ends in
`.mpd`, typed in the search screen, opened as a white page with the names of
the film's files in one run of text. Neither the toolbar nor the page menu
offered Play Video. The phone's Play Stream Address played the same address.

**Cause.** WebKit gives an HLS address or an MP4 a page with a `<video>`, and
Play Video finds that. It has no player for DASH and shows the manifest, an
XML file, as the text between its tags.

**Fix.** When the page itself is a DASH manifest, by its type or its `.mpd`
ending and not an error or an HTML page (`PlaylistSniff.isDASHDocument`), the
tab counts its address among the page's streams. Play Video is then in the
toolbar and the page menu, and a held Play/Pause plays it, as over an HLS
address. What the browser cannot convert says why, as anywhere else. The text
stays behind the toolbar: the address was asked for, and a player that opens
by itself would be a second behaviour beside the HLS one.

`PlaylistSniffTests` has the rule;
`PlaybackHardening/testADashAddressOpenedByItselfOffersPlayVideo` opens a
manifest and plays it.
