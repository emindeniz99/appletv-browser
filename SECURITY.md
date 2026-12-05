# Security

## Reporting a problem

Report it privately, through GitHub's private vulnerability reporting:
<https://github.com/emindeniz99/appletv-browser/security/advisories/new>.
Only the maintainers read it. Do not open a public issue for a security
problem. In the app, Settings > About > Send Feedback > Report a Security
Problem shows the same address as a QR code.

Say what an attacker can do, the steps or a page that shows it, and the
app's version and build (Settings > About).

## In scope

- The app: the tvOS browser and its Top Shelf extension.
- The phone remote's panel and loader (`Packages/BrowserCore/PhonePanel`,
  `Packages/BrowserCore/Loader`).
- The build and install scripts in `scripts/`.

Third-party code the app uses (WebKit, the block lists, PDF.js and the others in
[`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md)) is in scope where our
use of it is the problem; a bug in the code itself belongs to its project.

## What to expect

An acknowledgement of the report. There is no fixed timeline for a fix and
no bounty. A fix gets its own file in `docs/bugs/`.
