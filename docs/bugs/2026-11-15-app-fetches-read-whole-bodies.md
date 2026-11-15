# The app's own fetches read whole bodies before their size caps

Status: fixed (79d3a194)

Found on 2026-11-15 by the publishing scan before the repository goes
public (finding M2). Every request the app makes outside WebKit called
`URLSession.data(for:)` (or `download(for:)` for block lists), which reads
the whole body before returning, and only then compared its size with the
cap: the site icon fetched after every normal page load (512 KB cap), the
Now Playing image (4 MB), subtitles (no cap at all), the playlist sniff
(whose server may ignore `Range` and send the whole video), search
suggestions, the update check, block lists, installs, a userscript's
`GM_xmlhttpRequest` and an extension's `fetch`. No session set
`timeoutIntervalForResource`, so the request's timeout (the longest
silence) was the only limit, and a server sending a byte a second held a
request for as long as it liked.

Cause: each feature fetched on its own and checked the size afterwards.

Fix: one helper, `CappedFetch` in BrowserCore, that every app-side fetch
goes through. It refuses a declared length over the cap before the body,
stops a body without one as soon as it passes the cap (reading the
network's chunks, not one byte at a time), keeps only the first bytes for
the sniff, and passes the caller's redirect rule through. Every session
sets `timeoutIntervalForResource` (docs/engine.md, The app's own
requests). `CappedFetchTests` check it against a stub server that counts
how much of its body it sent.
