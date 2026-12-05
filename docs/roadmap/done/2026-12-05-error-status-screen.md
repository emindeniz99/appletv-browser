# An error status with nothing to show gets the error screen

A main-frame answer with an HTTP error status and an empty body left the tab
blank, and nothing said what had happened. Now a main-frame answer with a
status of 400 or more whose page shows nothing gets the app's error screen:
"The Server Answered with an Error", the status and its name ("Error 503:
Service Unavailable"), a sentence, the address, and Reload and Edit Address.
A site's own error page, anything that shows, stays as it is (agreed with
the owner on 2026-12-05). The idea is mrowser's (`879ddb7`, `5ea3c69`,
`8fb7c84`, MIT; [`SOURCES.md`](../../SOURCES.md)).

- **Main frame only, 400 and up.** The status comes from WebKit's
  navigation response; a frame's 404, a 204 and an empty 200 stay as they
  are.
- **`Content-Length: 0`** gets the screen at the load's end. Any other error
  answer is looked at twice, 1 s and 2 s after the load's end, in WebKit's
  client world, and gets the screen only when both looks found nothing.
- **The status name** comes from our catalog, in all twelve languages, for
  fifteen statuses; any other shows its number alone ("Error 418").
- Back goes to the page before the error answer; a new load, the start page
  or a page that showed meanwhile ends the looks. Details:
  [`engine.md`](../../engine.md#the-error-screen).

## How to tell that a page shows nothing

Compared on what each catches, the two traps (a page a script fills just
after load, a page that draws only into a canvas), what the page can notice,
and what it needs from WebKit. Measured only for the pick, on the test
pages below.

| Way | Catches | Misses or gets wrong | Notes |
| --- | --- | --- | --- |
| The body's text after load (`innerText`) | text, JSON and plain-text bodies | covers a page of images, video or canvas alone | mrowser's first version |
| Text, or certain elements present (mrowser's `5ea3c69`) | the above, plus media, frames, form fields | counts a hidden image or a 0 × 0 tracking canvas as content; misses a CSS background picture | the runner-up |
| **Text, or a drawn element with a box, or a background image (picked)** | the above; a hidden element does not count, a CSS picture does | a page drawn only with coloured boxes or `::before` text reads empty | one script per look, only on error answers |
| `Content-Length: 0` alone | an empty body, with no script at all | white space, empty markup, chunked or compressed answers (an empty gzip body has a length) | kept as the fast path |
| WebKit's own: the "visually non-empty" rendering milestone (private `_webView:renderingProgressDidChange:`) | what WebKit itself counts as painted | its thresholds (characters, pixels) are WebKit's and undocumented; an empty page sends nothing, so "not yet" and "never" look the same; private API | not built |
| WebKit's own: page text without a script (private `_getContentsAsStringWithCompletionHandler:`) | text | everything that is not text | not built |
| A snapshot of the page, tested for one colour | anything drawn | a site's plain-coloured error page; costs a snapshot in memory on the TV | not built |

When to look:

| When | Result |
| --- | --- |
| At the load's end | covers the 300 ms page by mistake |
| One look after a short wait | right for the test pages; an app shell that fills after a second is covered |
| **Two looks, 1 s and 2 s after the load (picked)** | mrowser's numbers; the screen comes 2 s after the load for a body that is not declared empty |
| Watch the DOM in the client world for some seconds, then decide | catches late fills too, but needs a script that stays in the page and a way to take the screen back |

The runner-up is mrowser's check as it is (text, or the elements present),
which is simpler and fails the same way, toward leaving the page.

## Seen in the simulator

`/http-error` on the test server ([`test-pages.md`](../../test-pages.md), row 12n), tvOS 27.2 simulator:

| Page | Result |
| --- | --- |
| `empty` (503, no body) | the screen, "Error 503: Service Unavailable" |
| `blank` (500, white space) | the screen after the two looks, "Error 500: Internal Server Error" |
| `markup` (502, an empty `div`) | the screen after the two looks, "Error 502: Bad Gateway" |
| `empty&status=418` | the screen, "Error 418" |
| `own` (404, the site's page) | the site's page, no screen |
| `late` (500, filled by script 300 ms after load) | the filled page, no screen |
| `canvas` (500, a canvas only) | the canvas, no screen |
| `ok-empty` (200, no body) | a blank tab, as before |

The phone's screen list (read over the remote's channel as a phone gets
it) showed Reload and Edit Address under the screen's title, in a normal
and a private tab; pressing each from the phone reloaded the page (the
screen came back) and opened the search screen with the address. A private
tab's log line reads "Error status 503 with nothing to show on (private
tab)". In Japanese the screen read "エラー 429: リクエストが多すぎます".

## Tests

- `HTTPErrorPageTests` in BrowserCore (6): the status and frame that count,
  `Content-Length: 0` without looking, two looks before the screen, a page
  that shows is left, no answer never covers, the failure keeps its status.
- `HTTPErrorPageTests` UI tests (3): the pages above.

Commits:

- `b672c632` feat(engine): show the error screen for an error status with nothing to show
- the docs commit that adds this file: docs(engine): record the error status screen and how it tells an empty page
