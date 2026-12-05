# Send Feedback through GitHub

The app has no server and sends nothing on its own, so a report goes
through GitHub, read and sent by the person with their own account
(owner, 2026-12-05: approved as proposed). Settings > About > Send
Feedback lists three choices:

- **Report a Problem** opens the bug form, `.github/ISSUE_TEMPLATE/bug.yml`
  (label `bug`).
- **Suggest an Idea** opens the idea form, `idea.yml` (label
  `enhancement`).
- **Report a Security Problem** opens GitHub's private vulnerability
  reporting (`/security/advisories/new`), never a public issue.
  `config.yml` offers the same on GitHub's own "New issue" page.

A choice shows its address as a QR code on Share > QR Code's screen, titled
with the choice, with Send to Phone beside Done when a phone is paired. The
two forms open with the version, the build and its commit, the tvOS version
and the app's language filled in. Include This Page's Address, off each
time the page opens and absent in a private tab, Guest and over the start
page, adds the page under Settings as scheme, host and path only: the
query and fragment, which can hold a session token or a reset link, never
go into a public issue (coordinator, 2026-12-05); the person can paste
the whole address into the form. Details:
[`privacy.md`](../../privacy.md#send-feedback).

`SECURITY.md` at the repository root says how to report privately, what
is in scope and what to expect; `config.yml`, the bug form and the app's
security choice all point at the same private reporting page.

## Where the row is

In About, not General: About is where the version and the update rows sit,
and a report names that version. The repository is the update check's
(`UPDATE_FEED_URL`, `UpdateCheck.repository(of:)`), so the two never point
at different repositories, and a build without a feed has no Send Feedback.
Debug builds point at the test server's `example/web-browser`, as their
update check does.

Guest has none, on purpose (coordinator, 2026-12-05): its Settings shows
only its session's choices and has no About page, so it keeps no Send
Feedback row.

## How the address is made

GitHub fills an issue form's field from the query parameter named by the
field's `id` ("Syntax for GitHub's form schema": the id "is the canonical
identifier for the field in URL query parameter prefills"). `FeedbackLink`
in BrowserCore builds it, percent-encoding every value but RFC 3986's
unreserved characters, so `&`, `=`, `#`, `+` and spaces cannot split the
query (GitHub reads `+` as a space). The field ids are `version`, `build`,
`tvos`, `language` and `page`; a test reads both forms and fails when one
lacks a field the app fills.

Example, over a made-up page:

```text
https://github.com/emindeniz99/appletv-browser/issues/new?template=bug.yml&version=0.3.0&build=42%20%28a1b2c3d4e5f6%29&tvos=27.2&language=en&page=https%3A%2F%2Fvideo.example%2Ffilms%2F42%2Fwatch
```

The limits:

| Limit | Value | Source |
| --- | --- | --- |
| GitHub, signed out (`issues/new` redirects to sign-in with the address in `return_to`) | 6,800 bytes answered with the sign-in page; 7,000 with a 500; 8,200 and up with 414 | measured 2026-12-05 with `curl` against this repository's `issues/new` |
| GitHub's documentation | "414 URI Too Long" past the server's limit, which it does not state | "Creating an issue", from a URL query |
| A QR code, level M, byte mode | 2,331 bytes (version 40) | `PageQRCode.maxBytes` |
| This app | 1,000 bytes; the page's address is left out first, each detail is cut at 80 characters | `FeedbackLink.maxBytes` |

At 1,000 bytes the code is version 26 at most, 4 points a module on the
560 point sheet. Without a page the address is about 150 bytes (version 8,
about 11 points a module).

## Alternatives

The owner had already seen and turned down three:

| Way | Why not |
| --- | --- |
| Email | a public address that collects spam, and the report leaves GitHub where the work is tracked |
| A form service | a third party reads every report |
| Our own server | there is none, and it would break "no server of ours" ([`privacy.md`](../../privacy.md)) |
| **GitHub's forms, pre-filled through the address (picked)** | the person sees everything before sending and sends it as themselves; nothing new on the TV's network |

How other apps without a server do it:

- VS Code's Help > Report Issue fills in the version and system and opens
  GitHub's new-issue page; when the text is too long for the address it
  puts it on the clipboard and asks the person to paste it
  (microsoft/vscode#127225 shows that step).
- LLDB's GitHub reporter (`GitHubReporter.cpp`) pre-fills `issues/new`
  through the address and cuts the body to a fixed size, because GitHub
  refuses long addresses.
- Many open-source apps link to their repository's new-issue page, with
  issue forms or templates, and to `security/advisories/new` (or a
  `SECURITY.md`) for security reports.
- Apple's own routes are not open to this app: Feedback Assistant is for
  Apple's software, and TestFlight feedback needs a TestFlight build; this
  app is built from source on a Mac.
- A TV app cannot open a browser, so a QR code is how tvOS apps hand an
  address to a phone (sign-in codes, Share > QR Code here).

The runner-up was a bare link to the forms with no fields filled: a
smaller code, but the person copies the version, build and tvOS from
Settings by hand, on a phone, while reading them off the TV.

## Seen in the simulator

tvOS 27.2 simulator, a Debug build over a normal tab's page: Send
Feedback's page lists the three choices, the footer and Include This
Page's Address (Off); Report a Problem opens the QR code screen titled
"Report a Problem" with the address under the code and Done. Send to
Phone was not seen: no phone was paired.

Not checked: the forms on GitHub itself, which shows them only once they
are on `main`; a phone's camera reading the code off a TV.

## Tests

- `FeedbackLinkTests` in BrowserCore (13): each form's address and
  fields, the security choice going to advisories and never issues,
  percent-encoding of spaces, `&`, `=`, `#`, `+` and non-Latin text, the
  page left out for a private tab, Guest and the switch off, the length
  cap dropping the page first, a token-bearing query and fragment left
  out of the page (the log's own cut), the repository taken from the update feed,
  and both forms carrying every field the app fills.
- `SendFeedbackTests` UI tests (2): the three choices, the switch off by
  default, the addresses with the switch off and on, the security
  address; no switch and no page over a private tab.
- `scripts/lint/issue-forms.test.mts` (6) and `mise run lint:issue-forms`:
  the forms against GitHub's documented rules.

Commits:

- `1e0619b7` docs(repo): add issue forms for problems, ideas and security reports
- `abf02564` chore(lint): check the issue forms against GitHub's rules
- `4df52fb0` feat(settings): send feedback through GitHub from Settings > About
- `73706ef1` docs(repo): add SECURITY.md for private security reports
- `3ac9db8b` docs(repo): ask for a page address without its query in the forms
- `b06e93e3` fix(settings): keep a page's query and fragment out of feedback
