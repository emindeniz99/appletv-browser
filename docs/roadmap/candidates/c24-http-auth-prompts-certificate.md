# C24: HTTP auth prompts and a certificate-error page

Area: Blocking, privacy, stability. Row C24 of the candidates table in
[`research/2026-11-08-comparison.md`](../../research/2026-11-08-comparison.md#candidates).

The sign-in prompts and the error page were fixed as a bug on 2026-11-08
([`2026-11-08-http-sign-in-errors.md`](../../bugs/2026-11-08-http-sign-in-errors.md)).

Done on 2026-12-18: Visit This Website Anyway, behind Show Details, for
one host, port and certificate until the app quits, the profile changes
or website data is cleared; never in a private tab, under HTTPS-Only or
for an HSTS host
([`2026-12-18-certificate-visit-anyway.md`](../done/2026-12-18-certificate-visit-anyway.md)).
Ranked sixth on 2026-12-17
([`research/2026-12-17-candidate-ranking.md`](../../research/2026-12-17-candidate-ranking.md#top-10)).

## How other browsers word and gate it

Read on 2026-12-18 from the browsers' help pages, bug trackers and
source comments (links below). None of them was run for this note.

| | Safari | Chrome | Firefox |
| --- | --- | --- | --- |
| Error page | "This Connection Is Not Private" | "Your connection is not private" | "Warning: Potential Security Risk Ahead" |
| First step | Show Details (Go Back is the main button) | Advanced (Back to safety is the main button) | Advanced… (Go Back is the main button) |
| Second step | A "visit this website" link in the details, then a confirmation with Visit Website | "Proceed to *host* (unsafe)" link | Accept the Risk and Continue |
| How long | Reports differ by release and platform | Remembered for a week by default in Chromium's source comments | Kept permanently in a normal window, temporary in a private one (Firefox 68) |
| HSTS hosts | Not found in Apple's documents | No proceed link; a typed phrase (`thisisunsafe`) is the hidden way past | No Accept button |

Three gates appear across them:

- **Two steps** (all three): the way through sits behind a second
  control, and the main button goes back.
- **Show Details** (Safari) or **Advanced** (Chrome, Firefox) as that
  second control: the explanation comes before the choice.
- **Typing a phrase** (Chrome's hidden bypass): it slows a habitual
  click and asks for no understanding.

## What fits a TV remote

- **Two alerts, Go Back focused on both.** Show Details on the error
  screen, then Visit This Website Anyway on a screen that says what it
  means and how far it reaches. Safari's three steps (details, link,
  confirmation) come down to two because the details screen is itself
  the confirmation. A stray Select, the remote's most common press, goes
  back each time.
- **No phrase to type.** On the TV keyboard a phrase costs a minute of
  pressing letters and teaches nothing; it is also how Chrome gets past
  HSTS, which this app refuses outright.
- **Safari's words.** "This Connection Is Not Secure" (the app's screen
  since 2026-11-08), Show Details and Visit This Website Anyway: Apple
  TV users know Apple's wording, and the translations follow Safari's.
- **Session only, like Firefox's private windows, never a week or
  forever.** A home device's certificate does not change, so a second
  confirmation after a relaunch costs two presses; a forgotten
  permanent exception would trust whoever answers at that address later.
- **Refused where the others refuse**: HSTS hosts (Chrome and Firefox),
  and private tabs, where Firefox keeps exceptions temporary and this
  app goes further and offers none.

## Sources

- Safari: [OSXDaily, "How to Fix Safari 'This Connection Is Not Private'
  Warnings"](https://osxdaily.com/2021/03/17/fix-safari-connection-not-private-warning-iphone-ipad-mac/),
  [MacReports](https://macreports.com/safari-this-connection-is-not-private-warning/).
- Chrome: [`chrome_ssl_host_state_delegate.cc`](https://chromium.googlesource.com/chromium/src/+/7a66b24/chrome/browser/ssl/chrome_ssl_host_state_delegate.cc)
  (one week by default), [Google Research, "A Week to Remember: The
  Impact of Browser Warning Storage
  Policies"](https://research.google/pubs/pub45374/) (eight browsers,
  four storage policies).
- Firefox: [Bugzilla 1540637](https://bugzilla.mozilla.org/show_bug.cgi?id=1540637)
  (no permanent exceptions in private windows, Firefox 68),
  [Bugzilla 1597600](https://bugzilla.mozilla.org/show_bug.cgi?id=1597600)
  (normal and private overrides kept apart).
