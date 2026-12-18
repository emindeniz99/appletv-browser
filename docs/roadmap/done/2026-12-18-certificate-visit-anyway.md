# Visit This Website Anyway on a certificate error

Candidate C24
([`c24-http-auth-prompts-certificate.md`](../candidates/c24-http-auth-prompts-certificate.md)),
the half the 2026-11-08 fix left out, ranked sixth on 2026-12-17. The
candidate file compares Safari, Chrome and Firefox and says why two
alerts fit the remote.

- **What you see.** "This Connection Is Not Secure" now offers Show
  Details beside Go Back. Show Details opens "Visit This Website
  Anyway?": the certificate's subject, what someone posing as the host
  could do, and how far the exception reaches. Go Back has the focus on
  both screens. Visit This Website Anyway loads the page again.
- **One host, one port, one certificate.** The exception holds the
  SHA-256 of the certificate in WebKit's error, so a changed certificate
  asks again (`CertificateExceptions` in BrowserCore). The navigation
  delegate answers the server trust challenge with that trust only when
  host, port and certificate match.
- **For this run only.** The exceptions live in memory
  (`CertificateSession`) and end when the app quits, at a profile
  switch, and with Clear Cookies & Website Data and Clear History &
  Website Data.
- **The connection ends too.** The first try only forgot the exceptions, and
  a page of the host kept loading over the connection the exception had
  opened (`testClearHistoryAndWebsiteDataEndsTheException` caught it: four
  loads in the eight seconds after the clear). Ending them now also ends
  WebKit's network process (private
  `-[WKWebsiteDataStore _terminateNetworkProcess]`), and a WebKit without
  that call gets no Show Details. Private tabs lose their sign-ins at
  that moment, in a run that used the exception.
- **Never in a private tab** (no Show Details, and an exception from a
  normal tab does not apply there), **never under HTTPS-Only** (which
  also stops earlier exceptions), and **never for an HSTS host**: on the
  preload list by CFNetwork's private
  `_CFNetworkIsKnownHSTSHostWithSession`, or with an HSTS record in the
  profile's WebKit store. A tvOS without either check gets no Show
  Details.
- **Shown as not secure.** The toolbar, the pointer's pill and the
  autofill prompt mark every page of a host and port with an exception
  Not Secure.
- **Test server:** `/cert-visit` reports its host, scheme and a fetch of
  its own origin; `?next=` then moves to another address.
- Six new strings, in all twelve languages.

## Checked

- `mise run test:only -- CertificateExceptions`: 15 tests in 1 suite
  (offer and refusal for each limit, host, port and certificate scope,
  private tabs, HTTPS-Only after a grant, ending, the toolbar's test,
  fingerprints).
- `mise run ui:only -- --sim <udid> --build` with five `PlayerAndSignIn`
  tests on tvOS 27.2: `testCertificateErrorNamesTheHost` (Go Back focused,
  Show Details beside it, Select opens nothing),
  `testVisitAnywayOpensThePageUntilTheAppCloses` (the page and its own
  fetch over https, the toolbar Not Secure, a relaunch asks again),
  `testVisitAnywayCoversOnlyThatHost` (localhost on the same server and
  certificate asks again), `testPrivateTabOffersNoVisitAnyway` and
  `testClearHistoryAndWebsiteDataEndsTheException`.
- `mise run lint` and a Debug simulator build (`mise run build:sim`).

Not checked: the Apple TV (device checklist 99), the profile switch
with an exception in use (the package test covers the store, the switch
calls the same `CertificateSession.end`), and an HSTS host refused on
screen (no test host can be on the preload list).

Commits: e568c9fd and the commit that records it.
