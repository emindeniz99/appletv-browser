# Privacy

What WB sends on its own, what it keeps, and what a private tab changes.
Pages load in WebKit; everything below happens outside the page.

## Requests the app makes itself

Pages make their own requests through WebKit. Apart from those, the app
sends exactly these, all from ephemeral `URLSession`s with no cookie
storage, no URL cache and no credential storage
(`URLSessionConfiguration.browserEphemeral` in BrowserCore's
`CappedFetch.swift`; the userscript and extension session sets the same by
hand). Every body is read through `CappedFetch`, which refuses a declared
length over the request's cap before a byte of the body comes and stops a
body without one as soon as it passes the cap, and every session bounds the
whole request (`timeoutIntervalForResource`): 15 s for icons, 20 s for the
Now Playing image, subtitles and the native player's playlists, keys and
first bytes, 8 s for the playlist sniff, 10 s for
suggestions and the redirect probe, 30 s for the update check, 2 minutes
for installs, `GM_xmlhttpRequest` and an extension's `fetch`, 5 minutes for
block lists ([`engine.md`](engine.md#the-apps-own-requests)). A video
file the native player's loader streams to AVPlayer is the one body with no
cap, since it is the film; 30 s of silence ends it. A PDF link's
file is not among them: WebKit fetches it in the tab's own session
([`engine.md`](engine.md#pdfs)). None of them follows a redirect from https
to plain http, and a request with a rule on its addresses (block lists,
a userscript's files, an extension's `fetch`) holds every redirect to that
rule ([`engine.md`](engine.md#the-apps-own-requests)).

| Request | When | Goes to | Private tab |
| --- | --- | --- | --- |
| Search suggestions | Settings > Search > Search Suggestions is on (the default since 2026-12-05) and you typed two or more characters that are not an address, 220 ms after the last key; never to an engine that answered 429 or 403 in the last 10 minutes, and at most 30 requests a minute ([Search suggestions](#search-suggestions)) | The chosen engine only: `suggestqueries.google.com`, `duckduckgo.com/ac`, `www.bing.com/osjson.aspx`, `search.brave.com/api/suggest`, `ac.ecosia.org/autocomplete` or `search.yahoo.com/sugg/os`; Startpage has no endpoint, so nothing is sent | same, without cookies |
| Site icons | A tile, tab card, history row or Top Shelf tile needs an icon the cache lacks, or a normal tab finishes loading a site with no cached icon | The site itself: the icon the page declares (Apple touch icon first; it can sit on the site's CDN), then `/apple-touch-icon.png`, then `/favicon.ico` on the page's origin. Never over http for an https page | never fetched; icons already in the cache still show |
| A favourite's web app manifest and large icon | A normal tab finishes loading a page on the origin of a bookmark (once per site and launch), or the page is made a favourite | The page's own origin for the manifest its `<link rel="manifest">` names (a manifest elsewhere is not fetched), then the best icon in it or the page's Apple touch icon, which can sit on the site's CDN; never over http for an https page. At most 64 KB for the manifest, 512 KB for the icon. WebKit also fetches the manifest itself, with the page's cookies, whatever the app does | never |
| Block list catalogs | At launch or when the app returns to the front, at most every 7 days | `raw.githubusercontent.com` (uBlock Origin's `assets.json`) and `filters.adtidy.org` (AdGuard's Safari `filters.json`) | not per tab |
| Block lists | At launch, on return to the front and when you turn a list on or off: each list that is on and past its `! Expires:` interval, and its `!#include` files whenever its group is converted. The malware and phishing lists of Block Malware & Phishing Sites (on by default) ask for every 12 hours, uBlock's badware list every 5 days, and one of them with no `Expires` line is fetched daily | Each list's own server: `ublockorigin.github.io`, `easylist.to`, `pgl.yoyo.org`, `filters.adtidy.org` and `malware-filter.gitlab.io` for the defaults, plus the server of any list you turn on in Settings > General > Ad Blocking. Each list is downloaded whole: no address you open is sent, as it would be to a lookup service such as Safe Browsing | not per tab |
| A userscript and its `@require` and `@resource` files | You open a `.user.js` address (typed, clicked, or sent from the phone remote), choose a script in Settings > General > Userscripts > More Scripts, or install from an address there; and Check for Updates | The script's own server, and each `@require` and `@resource` file's (https only, or http on the script's own host for a local test server; their redirects too). AdGuard Extra comes from `userscripts.adtidy.org` | same; the sheet is the same |
| Update check | At launch and each return to the front, at most once every 5 minutes, while Settings > About > Check for Updates is on (on by default); and Check Now. Never before a time a 403 or 429 named | The address in `UPDATE_FEED_URL`: `api.github.com`, this repository's latest release, once the repository is public (empty until then, and the check is off); Debug builds ask the test server on the Mac. One `GET` with the app's user agent, `Accept`, `X-GitHub-Api-Version` and the last answer's ETag; no cookies, no token. Nothing is downloaded or installed | not per tab |
| Userscript update check | Once a day, 20 s after a launch, when the last check is a day old | Each installed script's `@updateURL` (else `@downloadURL`, else the address it came from); no cookies. Nothing is installed | not per tab |
| `GM_xmlhttpRequest` | A userscript you installed calls it | The hosts in the script's `@connect` and the sites its own patterns name, and any other host you allowed for that script when it asked; redirects only to the same; the tab's user agent. From a normal tab, the tab's cookies for that address unless the script asks for `anonymous` | same, but never with cookies; hosts allowed there are remembered until the last private tab closes |
| An extension | You open a `.crx` or `.xpi` address, or install a `.crx`, `.xpi` or `.zip` from Settings > General > Extensions | The extension's server | same |
| An extension's background `fetch` | An extension's background page fetches an http(s) address the hosts it holds cover: those its manifest requires, and optional ones only once you turned them on (Dark Reader: a page's cross-origin style sheets and images, and `darkreader.org/blog/posts.json` for its news) | That address, with the browser's user agent (the Request Websites As choice); no cookies. A redirect is followed only to an address the same hosts cover | not per tab |
| Now Playing image | The native player opens in a normal tab, once per page | The address in the page's `og:image` (or `twitter:image`) meta tag, often the site's CDN; no cookies, at most 4 MB. Without one, the site icon already cached is used and nothing is sent | never fetched; Now Playing shows only "Private Tab" |
| Skip Sponsored Segments (SponsorBlock) | Settings > General > Skip Sponsored Segments is on (the default) and a YouTube video plays: the native player opens a YouTube video page's video, or YouTube's own player starts it in its page or in an embed on another site; once per video per run, and after a failure not again for 5 minutes | `sponsor.ajay.app`, SponsorBlock's server: `GET /api/skipSegments/<prefix>` with the first 4 hex digits of the SHA-256 of the video's id, never the id; the categories and `skip` in the query; the app's user agent, no cookies, 8 s at most, 1 MB at most. The answer lists every video in that bucket, and the app keeps only this one's segments ([Skip Sponsored Segments](#skip-sponsored-segments)) | same; the answer is kept in memory only |
| Video in the native player | You choose Play Video, hold Play/Pause, or click a page's full-screen button | The video URL the page plays, or for a `blob:` video the stream the page loaded for it (see below), through AVPlayer. It carries the Referer a browser would send (strict-origin-when-cross-origin) from the document that loaded the video, which is the video's frame when it sits in one: that document's full address for its own origin, its origin alone (scheme, host, port) for any other origin, another site included, and nothing for http from an https page. The tab's cookies for that URL go only when the video, its frame and the page are one site, and not over http from an https page. The user agent is the page's own. Subtitle files follow the same rules from the video's frame. With Check Video Streams on (Settings > Advanced, the default), the browser fetches the video, every playlist, key and initialization section itself with the same headers, and a playlist may name only http(s) addresses; plain http in an https playlist is upgraded to https (refused when its host is an IP address), so nothing of an https stream goes over http; the stream's segments are fetched by AVPlayer with the same headers. When such a video fails and nothing else recovers it, the player tries once more without the check, by itself (since 2026-12-13; before, you pressed Play Without Checking): AVPlayer fetches everything as with the setting off, plain http from an https playlist included, with the same Referer and the cookies that are not Secure; it does not do this once the browser refused part of the stream. After an expired address the player may reload the page you are on, under the player, to take the video's new address from it. The video's first 1 KB is read once to tell a playlist from a file. With it off, AVPlayer fetches everything, and an address whose path names no media type is read once first (its first 1 KB, same headers), to tell an HLS playlist served as text from a file. Before playing, the browser asks for the video's first byte once, with the same headers, to see whether the address redirects to another host; no media request carries an `Origin`, and after a redirect to another host none carries the Referer or the first host's cookies (the subtitle and 1 KB requests on every hop) | same, with the private tab's in-memory cookies; nothing reaches disk |

Because the update check runs at every return to the front, GitHub can
see roughly when this Apple TV's browser is in use, as well as its IP
address and the app's version. That is the cost of checking at every
return rather than once a day, and the reason Check for Updates can be
turned off. The request names no page, tab, profile or phone, and private
tabs change nothing about it. What the app keeps of it (when it last
asked, the ETag, the latest release, the notice shown and the version
skipped) is a few hundred bytes in the device's suite (`updates.state`).
GitHub's handling of what it logs is in its
[privacy statement](https://docs.github.com/en/site-policy/privacy-policies/github-general-privacy-statement).

Block Malware & Phishing Sites (Settings > General > Ad Blocking, on by
default) works only from downloaded lists. Its URLhaus and phishing lists
come from GitLab Pages (`malware-filter.gitlab.io`) about every 12 hours
while the app is used, 2 MB at most, with the last copy's validators, so
GitLab sees the TV's IP address and roughly when the app runs, as GitHub
does for uBlock's lists. The request names no page, tab or profile.
Nothing asks a service about the addresses you open; that is why the app
has no Safe Browsing lookup
([comparison](research/2026-12-17-malware-phishing-lists.md#privacy)).

### Skip Sponsored Segments

Skip Sponsored Segments is on by default, as the owner prefers friendly
defaults, because the lookup does not name the video. The server gets four
hex digits of the video id's SHA-256, a bucket shared with about one video
in 65,536, and answers with every video in it; the app picks its own
video from the answer. What SponsorBlock still learns is the TV's IP
address, that this TV played a YouTube video at that time, and the
bucket. The request carries no cookie, page, tab or profile,
and private tabs send the same request, so the server cannot tell them
apart. The answer is kept in memory for the run. The diagnostics log gets a
line for each lookup, skip and undo of a normal tab's video, with the times
and never the video; a private tab and Guest write none, since the times
name the video
([bug](bugs/2026-12-23-log-names-a-private-tabs-video.md)). A
page without a YouTube video, and an embed that nobody plays, send
nothing. Turning the switch off stops the request; the data comes from
SponsorBlock's community under CC BY-NC-SA 4.0 (Settings credits it under
the switch).

In the page's own player (2026-12-22) the video's time is read and set in
the browser's own world, only in frames from YouTube, and the app makes the
request, not the page: no name, script or request of it is in the page's
world, and a site with an embed gets no message. YouTube's player sees its
video move, as after any seek. A site that loaded the embed with YouTube's
JavaScript API (`enablejsapi=1`) hears the player's time from YouTube, so
it can see that jump too; it cannot tell it from a viewer's seek except by
where it lands.

### Send Feedback

Settings > About > Send Feedback sends nothing, so it is not in the table.
It shows a GitHub address as a QR code (Share > QR Code's sheet), and Send
to Phone hands it to the paired phones as any sent page. The person reads
the form on GitHub and sends it with their own account, or does not.

- **Report a Problem** and **Suggest an Idea** open the repository's issue
  forms (`.github/ISSUE_TEMPLATE/bug.yml`, `idea.yml`). GitHub fills an
  issue form's field from the query parameter named by the field's id, so
  the address carries what Settings > About shows: the version, the build
  and its commit, the tvOS version and the app's language. Nothing names
  the person, the profile, a phone or the TV.
- **Include This Page's Address** (off each time the page opens) adds the
  page under Settings to those two as scheme, host and path, the
  diagnostics log's cut (`DiagnosticsLog.page`): never its query or
  fragment, which can hold a session token or a reset link, and an issue
  is public. The person can paste the whole address into the form. It is offered only for
  a web page in a normal tab, never in a private tab or Guest, and the
  address is built without it there whatever the switch says
  (`FeedbackLink`). Issues are public; the address shows in the form before
  it is sent.
- **Report a Security Problem** opens GitHub's private vulnerability
  reporting (`/security/advisories/new`), which only the maintainers read,
  as [`SECURITY.md`](../SECURITY.md) says. It carries nothing and never
  opens an issue.
- The repository is the update check's (`UPDATE_FEED_URL`), so a build
  points both at the same one; a build with no feed has no Send Feedback.
- The address stays under 1,000 bytes: the page's address is left out
  first. GitHub answered a signed-out `issues/new` address of 6,800 bytes
  with its sign-in page, 7,000 with a 500 and 8,200 with "414 URI Too Long"
  (measured 2026-12-05); a QR code at level M holds 2,331 bytes.
- The diagnostics log gets "Send Feedback opened", never an address or a
  choice. The forms say how to attach the log (the phone's Library >
  Diagnostics > Save as File) and to read it first: it names the hosts and
  paths of pages opened in normal tabs, and of the video streams they
  loaded, cut further (`DiagnosticsLog.stream`).

Each suggestion and icon request opts out of cookies, so a site cannot tie
it to your signed-in session. The start page's Suggested Sites and a new
profile's eight starter favourites fetch their icons when the start page
first shows, before you open any of them: the owner put a friendly first
page before fewer requests (2026-12-06). A private tab, Guest's included,
fetches none. The block list servers see the TV's IP
address, the time, the app's own user agent (its name, version and the
tvOS version, such as `WebBrowser/0.1.0 (tvOS 27.2)`; [`engine.md`](engine.md#user-agent))
and, for a list the TV already has, its ETag
or Last-Modified date. They get no cookies and nothing about the pages you
visit. The suggestion endpoints all answer in the
OpenSearch format; Ecosia's answers come from Bing. Yahoo and Startpage
joined the engine list in step 5 (from Nebula); Google stays the default.

The blocking itself happens on the TV: a blocked load never leaves it, and
nothing reports what was blocked. No new hosts came with the lists' advanced
rules: the converter and its engine are linked into the app, and the two
AdGuard JavaScript libraries are bundled.

Answering cookie banners adds no host either. Autoconsent's script and
rules are bundled, run at document start in every frame in WebKit's client
world, and answer the consent pop-up the way a click on its Reject button
would: what the consent manager then sends is its own. A rule may run one
of autoconsent's fixed snippets in the page's world, to call the consent
manager's JavaScript API (`Didomi.setUserDisagreeToAll()` and the like) or
read its cookie. It runs in private tabs too, where the choice ends with
the tab. Settings > General > Answer Cookie Banners turns it off, and This Site in
the menu turns it off for one site. When it hides a pop-up, until it has
answered it or for good where it can only hide it, it puts nothing in the
page: the rules are WebKit user style sheets the page cannot list. A page
can still tell the setting is on by checking whether an element with a
consent manager's id is hidden ([`engine.md`](engine.md#cookie-banners)).

Tracking parameters (`utm_`, `fbclid`, `gclid` and the others in ClearURLs'
rules, which are bundled) come out of the addresses you open before they
load, so the site never receives them; a known redirector such as
Google's `/url?q=` is skipped for the page it leads to, so the redirector
never sees the click. This happens in private tabs too. This Site in the
menu keeps a site's parameters, for a page that breaks without them. While
blocking is on for the site, the block lists' `$removeparam` rules take out
more of them (`ttclid`, `gbraid`, `ysclid` and others;
[`engine.md`](engine.md#the-lists-removeparam-rules)). The rules are applied
on the TV and nothing is sent anywhere; the log may name a rule that ran too
long, never the address.

HTTPS first: a host typed without a scheme opens over https, and over http
only when https cannot connect; a toast says so. Links and addresses typed
with a scheme load as they are.

Now Playing: while a page's audio or video plays, Control Center, the
iPhone remote and anyone with the TV's Control Center see what WebKit
publishes for it: the document's title, or the page's own Media Session
metadata and artwork. For a private tab, and so for every Guest tab,
WebKit publishes an empty title and no Media Session title, artist or
artwork (its check for a non-persistent store; measured in the simulator
on 2026-12-03 with a page that sets them). The native player shows the
tab's title, the site and the page's image ("Private Tab" alone in a
private tab). Nothing about it is stored
([`engine.md`](engine.md#page-media)). When the tab closes, its profile
locks or another profile opens, WebKit and AVKit take their item down
within a second (measured the same day; `ClosedPagesTests` checks the
switch and the lock).

**Hide What's Playing from Other Devices** (Settings > Privacy, per
profile, on by default for a profile with a PIN; owner, 2026-11-08: "while
I'm in a PIN profile, nobody in the house should see that I'm playing
something"). While it is on, Now Playing gets the app's name and nothing
of the page:

- Page media: the profile's web views have no Media Session API, so a
  page's title, artist and artwork never reach WebKit's player, and every
  `<audio>` and `<video>` gets the app's name as its `title` attribute
  (a client-world script, in every frame), which WebKit publishes before
  the document's title or the source's site.
- The native player: tvOS has no switch to keep AVKit out of Now Playing
  (`updatesNowPlayingInfoCenter` is iOS-only), so its item's only
  metadata is the app's name, with no site or image, and the page's
  `og:image` is not fetched.
- The app's own Now Playing trial (`-WBAppNowPlaying`) publishes nothing.
- The phone remote: a session to a profile with a PIN gets nothing until
  that phone types the PIN ([`remote.md`](remote.md#profiles)); an
  unlocked phone sees what plays, as it sees the tabs.

Measured in the simulator from `mediaremoted`'s log
(`scripts/sim/now-playing.py`, [`testing.md`](testing.md#now-playing)):
with it off, the test page's Media Session title ("Secret Song") and the
native player's page title reach Now Playing; with it on, both publish
"Web Browser" only.

What still shows: that the app is playing something, its playback state,
elapsed time and length, and the app's name; anyone with the TV's Control
Center or an iPhone's remote can still pause, play and seek it. A media
element the script cannot reach before it plays (a frame WebKit gives no
user scripts) falls back to the page's title; a page can also see and
change the `title` attribute, which the script then sets again. Not yet
checked on the Apple TV or on a household iPhone.

The advanced rules do put code into pages. For each page the app injects
the scriptlets its lists name for that site (code from AdGuard's scriptlet
library, with the list supplying only arguments; `trusted-` scriptlets,
which click buttons, set cookies and change page code for you, only from
uBlock Origin's own lists, AdGuard's fully trusted ones, My Filters typed
on the TV, and a list added by address once you answered Allow to the TV's
question about it, which asks once per list and keeps the answer with the
list. A rule is judged by the scriptlet it calls once the converter has
read it, in whichever syntax it is written:
[`engine.md`](engine.md#trusted-rules-from-a-list-added-by-address)), and CSS.
The CSS is a WebKit user style sheet, which the page can neither read nor
remove; before 2026-11-21 it was a style element, from which a site could
read which of the lists' cosmetic rules it gets, and so roughly which lists
are on (docs/bugs/2026-11-16-page-sees-advanced-css.md). Extended CSS still
shows as inline styles on the elements it matches.
The `trusted-` rules a paired phone adds to My Filters, saved from the phone
or in a backup restored from it, wait for the same question on the TV and run
only after Allow; Don't Allow removes them from My Filters, and a backup
never carries one that waits
([`remote.md`](remote.md#my-filters-on-the-phone)).
Some scriptlets wrap the page's own `fetch` or `XMLHttpRequest` to cut ads
out of the responses, or set the page's own cookies and storage as the rule
says; none sends anything elsewhere (`google-ima3-dai` and `cxense`, which
would, are left out, and a test fails on the next one). Raw JavaScript rules from the lists are never run. Private tabs get
the same scripts: they record nothing. The guard that finds an advanced
rule which breaks a page judges it by measuring the page, and the page
controls that measure, so it never turns a rule off by itself: the TV asks,
and only Turn Off on This Site turns it off for that site
([`engine.md`](engine.md#the-advanced-rule-guard)). A page can still make
itself look broken to get a yes; Keep Blocking holds focus first, and a
site answered with it is not asked again until the app quits. WebKit's own defaults, such as its fraudulent-website warning, stay as
WebKit ships them; we have not measured what they send on tvOS.

### Search suggestions

Search suggestions are on by default, in normal and private tabs (owner,
2026-12-05): what you type goes to the chosen engine anyway when you
search, and the suggestions only send it sooner. A profile that turned
them off keeps them off; the setting is a registered default, so a stored
`false` wins. Each request goes to the default engine only, carries no
cookies, and waits for two characters and 220 ms without a key. An engine
that answers 429 or 403 is not asked again for 10 minutes, and no more than
30 requests go in a minute (`SuggestionThrottle`, the idea from TV Bro,
[tracked sources](research/2026-12-04-tracked-sources.md) item 6). The
diagnostics log gets one line when a back-off starts, with the engine's
host and the status, never what was typed. Guest gets them too: its
Settings has no switch for them.

Other browsers differ on private windows. Firefox has a separate switch,
"Show search suggestions in Private Windows", off by default. Chrome's
Incognito windows ask the default engine as normal windows do. Safari has
its own Private Browsing search engine choice; whether it asks that engine
while you type in a private window was not checked here. These are
reported, not measured. We follow Chrome: the private tab's search sends
the same words to the same engine a moment later, and private tabs still
keep nothing on the TV.

## Userscripts and extensions

Nothing a third party wrote runs unless you installed it. Opening a
userscript (`.user.js`) or an extension (`.crx`, `.xpi`) address shows an
install sheet with what it runs on, what it may use, the hosts it may reach,
its size and SHA-256; nothing in it has run, and only Install keeps it.
Built-in scripts are off until you turn them on. Updates never install by
themselves: a daily check only reads each script's version, and Check for
Updates shows the sheet for the new one.

The phone remote's Add-ons page ([`remote.md`](remote.md#add-ons-on-the-phone))
installs only through the same sheet on the TV: an address, a file from
the phone, a new script and every edit of a script's code open it, and
only the TV's remote answers it. A paired phone never approves code: the
sheet's buttons are the TV's alone (`tvOnly.`), so no phone lists or
presses them, and while the sheet is up every phone's commands answer
`busy`. Before 2026-11-15 a phone could press Install from its list of the
TV's buttons, and an edit that kept a script's permissions was saved with
no sheet ([bug](bugs/2026-11-15-phone-approves-own-addons.md)). The phone
gets the
add-ons' names, versions, the host or file name they came from, and the
site rules saved for normal tabs; never the hosts a script was allowed to
reach, what add-ons store, or a private tab's site or the rules it keeps
in memory.

A restore from a backup or a copy from another profile brings
userscripts and extensions back with their code, and none of it runs
until the TV says yes (owner, 2026-11-12). Each one the restore wrote is
kept switched off and waiting; when the profile opens, the TV lists them,
each with what it runs on, and only Install switches them on as the
backup had them. Don't Install removes them with what they store; Back
leaves them waiting until the profile opens again. It is the install
sheet's kind of question, the TV's alone: no paired phone lists or presses
its buttons (`tvOnly.restoredAddOns.*`), and phones' commands answer
`busy` while it is up. While one waits its switch cannot be turned on,
from the TV or the phone. Built-in scripts are
the app's own code, so a restore takes their switches as before. An
add-on whose code the file did not carry comes back held and Needs
Reinstalling: its code may be fetched again from the record's address, but
the file chose that address and the digests, so the code waits for the
same question once it is here. That holds for every way a record arrives:
a backup from the phone, a copy between profiles, and iCloud
([`storage.md`](storage.md#backup)).

- Private tabs run no userscript or extension until you turn it on for that
  script or extension. What one stores from a private tab stays in memory
  until the last private tab closes, `storage.session` included, and only
  its scripts in private tabs hear of it (`storage.onChanged`, a userscript's
  value listeners;
  [bug](bugs/2026-12-23-extension-hears-what-a-private-tab-stored.md)). An
  extension's background page is one for all its tabs: what it keeps of a
  message from a private tab is its own, as in Chrome.
- What an extension keeps in memory (`storage.session`) ends with the app,
  a switch to another profile, or the extension's deletion. It never
  reaches another profile that has the same extension
  ([bug](bugs/2026-12-22-extension-memory-values-survive-profile-switch.md)).
- A userscript with `@grant none` runs among the page's scripts with no way
  to reach the app. One whose GM functions only touch its own values, the
  DOM and the browser's UI runs there too, with `unsafeWindow` or
  `@inject-into page` or neither; its functions post to a handler named at
  random for each script and main-frame navigation, and answers come
  through a hook that ignores any call without the script's secret. The
  handler's name, the hook and the secret are never on the page's `window`,
  and the hook and the secret never pass through the page's code, so no
  site finds them. Before 2026-11-21 the hook was on `window`, under a name
  that stayed the same on every site until the app restarted
  ([bug](bugs/2026-11-16-userscript-hook-name-links-sites.md)); until
  2026-12-04 a page that replaced a built-in the script's address check
  calls reached the script's source through `caller`, and with it the hook
  and the secret, the same on every site in a launch
  ([bug](bugs/2026-12-03-userscript-wrapper-source-through-caller.md)). A
  script that goes in when the page has loaded (the default) comes after
  the page's own scripts, so the page can still take that handler itself,
  and so can a page in a frame it prepared before the frame's first
  document, whatever the script's run-at: WebKit gives that first empty
  document no user scripts and keeps its window for the frame's page, so
  the script finds the page's built-ins there. The page then reads the
  handler's name, which is that one load's own: until 2026-12-04 it held a
  token made once per launch and the script's install id, which outlasts
  launches ([bug](bugs/2026-12-03-prepared-frame-reads-launch-names.md)).
  With the handler it can write that script's values, add its menu
  commands and notices, read its tab objects, and open a tab, and nothing
  else, since the app checks every message against what the script was
  granted.
- A page can still tell that a userscript runs among its scripts: by what
  the script does to the page (its styles and elements, a window it
  stops), by `window.unsafeWindow` for a script that grants `unsafeWindow`
  and `window.onurlchange` for one that grants that, and by the
  `__PB<number>__` the built-in pop-up blocker puts on `window` itself. That
  says which kind of script runs, the same on every site, as any browser's
  add-ons do. It does not say that two visits came from the same launch.
- `GM_openInTab` is one of those functions. A page that takes it can open
  what its own `window.open` opens: one tab right after you click into the
  page or run one of the script's commands, never from a timer or a load,
  never on a site whose Pop-ups you set to Block, and only http or https.
  It can open that tab in the background (`active: false`), where it does
  not load until you show it, and a toast says "Opened in New Tab". It
  cannot open a tab without a click, even where Pop-ups is Allow.
- `GM_openInTab` was not page-safe before 2026-11-16, so a script installed
  earlier that grants only it and functions of the first bullet (values,
  styles) ran in its own world, and its install sheet said "Its own space".
  It now runs among the page's scripts, and you are not asked again
  (accepted by the coordinator, security review of 2026-11-16). On the
  sites its `@match` and `@include` patterns name, a page that takes its
  handler (from a script that goes in at document end, or in a frame the
  page prepared, above) can then read and change that script's stored
  values and open tabs under
  the rule above: after a click, never where Pop-ups is Block, only http
  and https. It can also add the script's menu commands and notices and
  read its tab objects, if the script grants those. It cannot send a
  request or read a cookie: the script has no such grant, and the app
  checks every message against its grants.
- A script that may send requests or read cookies does not run among the
  page's scripts, whatever it asks for (`unsafeWindow`, `@inject-into
  page`), unless you turn that on for it (below): it runs in a WebKit
  content world of its own, as every extension's content scripts do, which
  shares the page's DOM but not its JavaScript, and its handler, hook and
  secret exist only in that world. A page that could reach such a handler
  could send requests with your cookies and read the site's `HttpOnly`
  cookies ([`engine.md`](engine.md#userscripts)).
- There `unsafeWindow` reads the page's own variables through a helper the
  browser puts in the page's world at document start. The helper holds no
  handler, hook or secret; the script's world asks it for a name and gets
  back text, a copy of the value's data. A hostile page can take or replace
  the helper, answer anything, or not answer: all it can do is lie about
  its own variables, which it could do by setting them. It never receives
  the script's handler, hook or secret, nor any object of the script's
  world, so it cannot post as the script or run code there. Through the
  helper the script cannot call the page's functions or change the page's
  prototypes; what it writes to `unsafeWindow` stays in its own world. The
  helper's event name changes at every main-frame navigation, so a page
  cannot detect it by a fixed name, and one that read it in a frame it
  prepared has a name for that load only. Tested with a page that replaced the built-ins and the helper
  first (`UserscriptWorldTests`), and in WebKit on the test server's
  `/userscripts/unsafe`, a page that wraps every built-in a bridge would
  pass through and finds no handler, hook or secret name.
- **Run Among the Page's Scripts**, off by default, puts one such script in
  the page's world, where some need to be to work (RU AdList, h5player's
  hooks, AdsBypasser's settings page). It is offered only for a script that
  asks for the page's world. With it on, every site the script runs on can
  take its handler and use its grants as its own; the switch's warning
  lists what that is for the script: requests that carry your cookies to
  the hosts it may reach (each named, or any website for `@connect *`, and
  the page's own site for `@connect self`), asking you in the script's name
  to let it reach others, reading the site's cookies with `HttpOnly` ones,
  and opening tabs. Only the TV sets it: its controls are `tvOnly.`, so a
  paired phone neither lists nor presses them, and no phone command
  changes it. It is kept in the script's record, apart from its code, so no
  version of the code turns it on. An update or a phone edit keeps it only
  when it changes none of where the script runs, what it is granted and the
  hosts it may reach; a look-alike from another source starts with it off.
  A restored backup, a copy from another profile and iCloud bring every
  script back with it off, whatever the file or the other TV had
  ([`storage.md`](storage.md#userscripts-and-extensions)).
- A userscript's requests carry the normal tab's cookies for the site they
  go to, as Tampermonkey's do, unless the script asks for `anonymous`; from a
  private tab they never do. A site outside its `@connect` list and its own
  patterns is reached only after you allow it for that script. `@connect
  self` is the site of the frame the request came from, as WebKit reports
  it, never what the request says. A script that replaces an installed one
  only by having its name, from another address or file, starts without
  the sites you allowed the old one and switched off in private tabs; the
  install sheet says so. The install sheet opens with Cancel in focus.
- The browser's own handlers (`__wbVideo`, the page-change, cookie banner,
  stream and media handlers) are never added to a userscript's or an
  extension's world, and its own isolated scripts (the click and the sign-in
  form's origin binding, the fill scripts) stay in WebKit's default client
  world, which no userscript or extension is given. A script whose world
  this WebKit cannot make does not run; it never falls back to another world.
- An extension holds the permissions and hosts its manifest requires, as
  the install sheet lists them. Optional ones are off, and listed so on the
  sheet, until you turn each on in Settings > General > Extensions > the
  extension (Optional Access); an extension that asks for one gets no, and
  a toast says where to turn it on. A script it registers while running
  runs only on the hosts it holds.
- An extension that is off in private tabs cannot find, read, reload or
  navigate a private tab, nor send to one. A tab's address and title reach
  an extension only with the `tabs` permission, a host it holds or a
  content script for that page, or after you pressed its button there, and
  a tab's address also with the `webNavigation` permission. The install
  sheet lists both permissions.
- An extension's background page is a hidden web view on `wbext://<id>/`
  with a non-persistent data store; its main frame stays on the
  extension's own pages. Its cross-origin requests go through the app only
  within the hosts it holds, every redirect included, without cookies.
  Tabs can load only what an extension lists as web-accessible, and get
  the same "not found" for anything else whether or not the extension is
  installed, so a page cannot list your extensions.
- An extension's popup and options page open only from Settings >
  Extensions (or its own `openOptionsPage`), in a panel with a web view of
  their own, a non-persistent data store and the background's API. Nothing
  about a site is logged for them; a link to a website leaves the panel and
  opens in a tab.
- An extension's network rules (`declarativeNetRequest`) apply in the tabs
  it runs in: a private tab only when the extension is on in private tabs.
  They are compiled and matched on the TV, like the block lists, and never
  report which rule matched. Redirect and header rules are not supported.
- Ports between a page's content scripts and the extension's background or
  pages close when the page goes, so nothing of a closed page stays
  reachable through them.
- An extension's CSS (`insertCSS`, a content script's `css`) is a WebKit
  user style sheet, in no element of the page: the page cannot read the
  rules, so it cannot tell from them which extensions you have, nor remove
  them. It can tell that one of its own elements is styled, by testing it,
  as in any browser. Inserted CSS ends with the page it went into. Before
  2026-11-21 the page could read and drop both
  (docs/bugs/2026-11-16-extension-css-in-adopted-sheets.md; how it works:
  [`engine.md`](engine.md#extensions-css)).
- AdGuard Popup Blocker, when on, sends one `GET` of the page you are on (with
  `no-cache` headers) when its lists change, and its notice's settings button
  opens AdGuard's options page in a tab.

### What a page can see of hidden elements

Checked on 2026-11-16 after uBlock Origin's advisory
[GHSA-cmqw-9r2w-6wv2](https://github.com/gorhill/uBlock/security/advisories/GHSA-cmqw-9r2w-6wv2),
where a page drove the extension's element picker and got a rule of its
own choosing kept ([`engine.md`](engine.md#what-a-page-can-do-to-the-picker)
has every step and what holds here).

- A page cannot tell that Hide an Element exists until it is used on that
  page: the picker's scripts are not in the page until then, they run in
  WebKit's client world, and they have no message handler and no name in
  the page's world.
- While the picker is up, the page can see its red outline, a `div`
  added under `html`.
- The hidden elements and the site's CSS are WebKit user style sheets, in
  no element of the page: the page cannot read the selectors or the CSS,
  nor remove them, and its own `!important` does not show a hidden element
  again. It can tell that one of its elements is hidden, by testing it, as
  with any blocker. Before 2026-11-16 they were a `style` element the page
  could read and remove
  (docs/bugs/2026-11-16-page-sees-site-rules-style.md).
- A page cannot choose what the rule says beyond one plain selector for
  its own site, cannot have a rule kept for another site, and cannot put
  anything into My Filters.
- A site's own CSS never loads an address. CSS that names `url(`,
  `image-set(`, `image(`, `src(` or `@import`, in any case and through
  CSS escapes, is refused when it is saved in Settings or from the phone,
  and a stored sheet with one (kept before 2026-12-04, or from a backup or
  iCloud) is left out of the page. Before, every visit to the site asked
  that address, private tabs too, with the page's address as the Referer,
  and a paired phone could write it
  (docs/bugs/2026-12-03-site-css-loads-addresses.md).

### What a page can see of Reader

Checked on 2026-11-21 with the test server's `/reader-attack`
(docs/bugs/2026-11-16-reader-open-shadow-root.md).

- Reader draws the article in the page's own DOM, in a closed shadow root
  that only the browser's client world holds. The page cannot reach the
  root: not as `shadowRoot`, not through a custom element of its own, not
  by wrapping `attachShadow`. So it cannot read Reader's style sheet, which
  holds the profile's accent colour, the text size and Larger Text, and it
  cannot change the article or what Read Aloud reads. Until 2026-11-21 the
  root was open, and a page could do all of that.
- What it can still learn: that Reader is open (a `div` appears under
  `html` and its own page is hidden), the theme, from the root's background
  colour, and roughly the text size, from the article's height.
- What it can still do: draw its own content over the view, or restyle
  `html` under it, since the view sits in its DOM. Only a view of Reader's
  own, outside the page's DOM, would stop that. A link followed from Reader
  is a click in the page, which the page sees and can cancel, as with any of
  its links.

## What stays on the TV

| What | Where | Cleared by |
| --- | --- | --- |
| Cookies, cache, local storage, IndexedDB of normal tabs | The profile's persistent store: cookies in `Library/Cookies/<id>.binarycookies`, site storage in `Caches/Profiles/<id>/WebKit/WebsiteData`, the HTTP cache in `Caches/Profiles/<id>/WebKit/NetworkCache` ([`storage.md`](storage.md)) | Clear Cookies & Website Data (and Clear History & Website Data through it); the caches alone by Clear Cache, which keeps cookies and site storage; deleting the profile for good (Recently Deleted: after 30 days, or Delete Now); tvOS may empty Caches |
| The hosts that sent HSTS, HTTP/3 hints, tracking prevention's and Private Click Measurement's records of normal tabs | The profile's store, in `Caches/Profiles/<id>/WebKit` (until 2026-11-12 in WebKit's default folders, shared by every profile: [`bugs/2026-11-12-profiles-share-webkit-folders.md`](bugs/2026-11-12-profiles-share-webkit-folders.md)) | Clear Cookies & Website Data (and Clear History & Website Data through it), and Clear Site Data for one site, through WebKit's private data types (`PrivateWebsiteDataTypes`); a tvOS whose WebKit lacks one keeps it and the log says so in a `storage` line. Also deleting the profile for good (Recently Deleted: after 30 days, or Delete Now); tvOS may empty Caches |
| Sites with ad blocking turned off (the blocked count in the menu's header) | `UserDefaults`, at most 200 sites | Clear History and Clear History & Website Data |
| This Site's choices made in a private tab (zoom, Request As, Dark Pages, the reading choices, Pointer Mode, Autoplay, Pop-ups, JavaScript, Strict Security, Referrer, the three switches, hidden elements), and the menu's Dark and Pause Blocking there | memory only (`PrivateSession`) | closing the last private tab, Reset This Site in a private tab, quitting the app. Never written to disk or the log |
| Text in Pictures' reading of the page on screen: the lines Vision read off a snapshot and their boxes, in any tab ([research](research/2026-11-16-vision-smart-focus.md)) | memory only (`VisionText.Reading`); the snapshot itself only while Vision reads it | a scroll, a zoom, another page or tab, leaving smart focus, 10 seconds. Never written to disk or the log, never sent; agent access's `vision` request refuses a private tab |
| Sites with Answer Cookie Banners or Remove Tracking Parameters turned off (This Site in the menu's header) | `UserDefaults`, at most 100 sites each | Clear History and Clear History & Website Data |
| This Site's other choices per site (Request As, Dark Pages, Minimum Font Size, Text Size, Bolder Text, Hide Sticky Bars, Pointer Mode, Autoplay, Pop-ups, JavaScript, Strict Security, Referrer, When You Switch Tabs, Full-Screen Player, When You Start a Video, Let Clicks Through, Automatic Redirects, Use Reader Automatically); the menu's Dark button writes here too | `UserDefaults`, at most 200 sites, 8 KB | Reset This Site, Remove in Settings > General > Website Settings, Clear History and Clear History & Website Data |
| Which block lists are on, and the ETag, version and last fetch of each list fetched on the TV | `UserDefaults`, at most 8 KB | turning a list back to its default |
| Compiled block lists, refreshed catalogs (and later the lists themselves) | `Caches/ContentRuleLists`, `Caches/Blocklists` | tvOS may empty Caches; the app compiles again from its bundled lists |
| The PDF reader's compiled rule list (it blocks the network for the reader's page; it names no site) | `Caches/PDFViewerRules` | tvOS may empty Caches; the next reader compiles it again |
| A copy of the persistent cookies of normal tabs, one per profile | the Keychain, this device only, at most 256 KB for the default profile and 128 KB for each other one ([`storage.md`](storage.md#keychain-copy-of-the-cookies)) | Clear Cookies & Website Data and Clear History & Website Data (the active profile's copy); deleting the profile for good (Recently Deleted: after 30 days, or Delete Now); deleting the app (the next install's first launch deletes every profile's copy before anything is restored) |
| A profile's PIN, as a salted PBKDF2 hash, with the count and time of wrong PINs | the Keychain, this device only ([`storage.md`](storage.md#the-pin-verifier)) | Remove PIN; deleting the profile for good (Recently Deleted: after 30 days, or Delete Now); deleting the app (the next install's first launch) |
| A log of engine, page and video failures and launches; pages and captured streams as scheme, host and path, private tabs as "(private tab)" | `Caches/Diagnostics`, at most 256 KB ([`storage.md`](storage.md#diagnostics-log)) | Clear Log in Settings > Advanced; tvOS may empty Caches |
| Site icons | `Caches/Favicons`, one PNG per site, hashed file names, at most 200; one folder for every profile | Clear Cookies & Website Data and Clear History & Website Data take them all. Clear History and Clear History On Exit keep only the icons of sites a favourite or bookmark of any profile names: a file name is the SHA-256 of a site, which anyone can compute from a list of sites ([`bugs/2026-12-17-site-icons-outlive-clear-history.md`](bugs/2026-12-17-site-icons-outlive-clear-history.md)) |
| A PDF link's file, while its reader is up | a normal tab's in `tmp/PDFs/`, under a random name; a private tab's in memory only, its file removed once the download is checked ([`engine.md`](engine.md#pdfs)) | the reader closing, the tab going elsewhere or closing (a switch closes every tab: measured gone within a second, a download on its way included); every launch empties `tmp/PDFs/` |
| What pages and WebKit's own drawing compiled for the GPU (WebGL programs, with their source) | WebKit's GPU process, in its memory and in `Library/Caches/com.apple.WebKit.GPU`, one for every profile, Guest and private tab | each profile switch, once the old profile's pages have closed and the process has ended (at most 5 s later); each launch; tvOS may empty Caches. Within a profile, normal and private tabs share it while the process lives |
| Favourites' large icons, and the site's colour and short name from its manifest | the icons in `Caches/FavoriteIcons` (one PNG per distinct icon, named by its hash); the colour, the name and the icon's file name in the bookmark | removing the bookmark (its icon file goes at the next save); tvOS may empty Caches |
| Bookmarks, settings, per-site zoom, the selected tab and the 20 opened most recently (address and title) | the profile's keep suite in `UserDefaults`, each list in its share ([`storage.md`](storage.md#the-keep-suites-shares)) | Per-site zoom: Clear History and Clear History & Website Data, which keep bookmarks |
| Save for Later: each page's address and title, when it was saved and when it was read, at most 500 | the profile's keep suite beside the bookmarks ([`storage.md`](storage.md#save-for-later)); in a backup's Bookmarks & Favorites and in iCloud with the bookmarks | Delete in Save for Later (the TV's list, the start page's shelf, the phone's Library), Remove from Save for Later in Share; deleting the profile for good. Clear History and Clear History & Website Data keep it, as they keep bookmarks; Guest keeps none |
| History (at most 5,000 pages; the page visited longest ago goes first) and every saved normal tab | the profile's churn and hot suites in `UserDefaults`, which tvOS keeps ([`storage.md`](storage.md#history-hot-and-cold)) | History: Remove History Items (pages last visited longer ago than its choice, one year by default), Clear History (Settings or the History panel), Clear History & Website Data, and Clear History On Exit. Saved tabs: closing them |
| Recent Searches: the newest 5 searches made from a normal tab's search screen (words sent to a search engine, never an address), with when each was made | the store, beside history ([`storage.md`](storage.md#the-churn-suite)); a backup's History section; never iCloud | Remove History Items (searches made longer ago than its choice), Clear History, Clear History & Website Data, Clear History On Exit, removing the history since a time, and Clear Recent Searches on the search screen. Private tabs and Guest: never written |
| From Your Phone: the newest 6 pages a phone sent that opened in a normal tab (address and title), with when each opened | the store, beside history ([`storage.md`](storage.md#the-churn-suite)); never in a backup or iCloud | Whatever takes the page out of history: Remove History Items, Clear History, Clear History & Website Data, Clear History On Exit, deleting the page, its site or the history since a time. Remove from Start Page and Remove All take it off the shelf alone. Private tabs and Guest: never written |
| Each normal tab's Back and Forward list (WebKit's `interactionState`: the addresses, titles and form state of the pages behind and ahead) and its session storage, at most 64 KB each | the store, with the tab ([`storage.md`](storage.md#tab-history)); past the session's 120 KB share the lists of the tabs opened longest ago are not written | The list: Clear History, Clear History & Website Data, Clear History On Exit, closing the tab. Session storage: Clear Cookies & Website Data and any Clear Site Data in a normal tab. Private tabs: never written |
| Each normal tab's latest picture (All Tabs, the sidebar) and Tab History's page snapshots, JPEGs of the page as it looked | the profile's Caches, `Caches/Profiles/<id>/TabSnapshots`, 50 MB at most, not encrypted, also for a profile with a PIN (owner, 2026-11-15); a profile opened behind its locked picker reads none until its PIN or pattern ([`storage.md`](storage.md#tab-history)) | closing the tab, Clear History, Clear History & Website Data, Clear History On Exit, deleting the profile for good; tvOS may empty Caches. Private tabs and Guest: memory only, never written |
| Where the native player stopped in each video of normal tabs, the newest 500, with the page's address and title and the video's length (the start page's Continue Watching row) | the store | Remove History Items (positions last saved longer ago than its choice), Clear History, Clear History & Website Data and Clear History On Exit; watching a video to the end |
| The subtitle delay chosen in the native player for each video of normal tabs, the newest 500, under the same key as the position (the page's address, and the video's site and path without its query) | the store | Remove History Items (delays last saved longer ago than its choice), Clear History, Clear History & Website Data and Clear History On Exit; Reset in the player's Subtitle Delay menu. Private tabs: memory only, until the last private tab closes |
| What the native player learned: the subtitle and audio languages chosen last, and the speed for all sites or for each of the newest 60 sites (Remember Speed) | the profile's keep suite in `UserDefaults` | Clear History and Clear History & Website Data; Clear Site Data for one site's speed. Private tabs: never written |
| A subtitle file sent from the phone for a video of normal tabs (its name and cues), the newest 20 and 8 MB in all, under the same key as the position | the churn suite; only the newest that fit its 48 KB share are written, the rest last the run | Remove History Items (files last saved longer ago than its choice), Clear History, Clear History & Website Data, Clear History On Exit and the Library's history deletes; Remove on the phone. Never in a backup, never named in the log. Private tabs and Guest: memory only, until the last private tab closes; over a private tab the phone is not told the file's name |
| What the page's audio and video are doing (play state, time, rate, per element) | memory, per tab | the next page in that tab, closing the tab. Never written to disk or the log |
| The stream addresses the page loaded (`.m3u8`, `.mpd`, `.mp4`, `.m4v`, `.mov` from `fetch` and `XMLHttpRequest`, and the `src` of `<video>` elements), with the kind, the host of the frame that loaded them (as WebKit reports it) and the time, the newest 50 per tab | memory, per tab | the next page in that tab (a committed navigation), closing the tab, quitting the app. Never written to disk or the log, private tabs included |
| Each subframe's place in the page's frame tree (its index in each parent, `1.0`) with WebKit's handle for that frame, so a click can go into a frame from another origin | memory, per tab | the next page in that tab, closing the tab. Never written to disk or the log |
| Installed userscripts and extensions, and the switches for the built-in ones | records in `UserDefaults`, code in `Library/Caches/Profiles/<id>/AddOns` with a copy in the profile's add-on suites in `UserDefaults` ([`storage.md`](storage.md#add-on-code)) | deleting the script or extension in Settings; an add-on too large for the copy's share (Only in Cache) asks to be installed again after tvOS empties Caches |
| What userscripts and extensions stored | the store, 256 KB each at most | deleting the script or extension |
| Per-site CSS and hidden elements (site and selector) | `UserDefaults`, at most 3 KB | deleting the rule in Settings > General > Userscripts |
| Recently Closed (normal tabs only) | memory, for this session | Clear History, Clear History & Website Data, Clear History On Exit, quitting the app |
| The block lists' advanced rules you turned off on a site when the TV asked, as the site and a digest of the rule ([`engine.md`](engine.md#the-advanced-rule-guard)) | `UserDefaults`, at most 40; a private tab's answers in memory until the last private tab closes. The sites answered Keep Blocking: memory only, until the app quits | Reset This Site, Clear History and Clear History & Website Data |
| Top Shelf favourites and Continue Watching, with their pictures (the active profile's first 12 favourites: title, address; its newest 10 unfinished videos of normal tabs: the page's title and address, length and how much was watched; for each, a tile drawn from its site, or the page's snapshot from an open normal tab's history, never a private tab's) | the App Group (`group.<bundle id>`), shown on the Home Screen to anyone; never for Guest or a profile with a PIN | removing the favourite; for a video, watching it to the end, Remove from Continue Watching, Remove History Items, Clear History, Clear History & Website Data and Clear History On Exit; switching to Guest or a PIN profile, or setting a PIN on the open profile, clears it all |

The frame probe (`-WBFrameProbe YES`, a developer launch argument; nothing
in the app turns it on) adds lines to the same log for every frame of a
page: the frame's host, the origin (scheme and host) of the frames, media,
scripts and requests it loads, error messages and the clicks its player
receives. Addresses leave the page as scheme and host, and the app cuts any
address left in a message (an error's text) to the same before writing it,
so the paths and query strings where players keep their tokens never reach
the log. At most 400 lines per page. A private tab gets no probe unless
`-WBTestPrivate` is given too ([`testing.md`](testing.md#diagnosing-a-site)).

Settings > Privacy > Remove History Items (owner, 2026-12-05) offers
Safari's choices on the Mac: After One Day, One Week, Two Weeks, One Month
(31 days), One Year (the default, for new and existing profiles) and
Manually. A page whose last visit is older than the choice leaves history,
hot and cold, and Frequently Visited is counted again from what is left; a
video whose position was last saved before it leaves Continue Watching and
the Top Shelf, and a subtitle delay or a subtitle file from the phone last
saved before it goes too. The age is counted from the start of the current hour, so a
page goes within the hour after it passes the limit. It runs when a profile
opens, at once when the choice changes, and at every save of history or of
the video lists, so a restored backup's older pages go with its first save.
Manually keeps everything but the 5,000-page cap, which holds under every
choice. Bookmarks, favourites and Save for Later are kept. The
choice is the profile's, in its keep suite, and travels with its backup
and its iCloud copy ([`storage.md`](storage.md#remove-history-items)).

Settings > Privacy > Clear History On Exit (off by default) clears the
history, the video positions behind Continue Watching, the subtitle delays,
Recently Closed and the site icons of sites no favourite or bookmark names
whenever the app goes to the background or is quit. It keeps cookies and
website data, the open tabs (On Launch can still bring them back) and the
per-site lists (zoom, This Site's choices, blocking, banners, tracking
parameters) that Clear
History also takes. tvOS can end a background app without warning, so the
clearing runs on the way to the background, not only on quit. In the
simulator (2026-11-07): with it on, a page visited before leaving was gone
from the start page and Continue Watching was empty on the next launch.

Settings > Privacy > HTTPS-Only (off by default): every page opens over
https or not at all; a site without https shows an alert with Open over HTTP
Once. With it off, http links and redirects are still tried over https
first and fall back to http by themselves
([`engine.md`](engine.md#https-first)). Local hosts (localhost, IP
addresses, `.local` names) keep http either way.

Visit This Website Anyway, behind Show Details on the screen for a
certificate WebKit refused, opens a page whose certificate failed, such
as a router's or a NAS's own
([`engine.md`](engine.md#visit-this-website-anyway)). Its limits:

- It covers one host and port, and only the certificate the server
  showed then (its SHA-256). Another host, another port or a changed
  certificate asks again.
- It lives in memory. It ends when the app quits, at a profile switch,
  and with Clear Cookies & Website Data or Clear History & Website Data.
  Ending it also ends WebKit's network process, so no connection the
  exception opened stays in use; private tabs lose their sign-ins then
  too. Nothing about it is stored; the log names the host and port of a
  normal tab's exception, as it names the pages a normal tab opens.
- Never in a private tab: a private tab neither offers it nor uses an
  exception granted in a normal one.
- Never with HTTPS-Only on, which also stops exceptions granted before.
- Never for a host on the HSTS preload list or one whose site sent
  Strict-Transport-Security to the profile, and never when this tvOS
  lacks either check.
- While a host and port have an exception, the toolbar, the pointer's
  pill and the autofill prompt call its pages Not Secure.

Settings > Privacy > Global Privacy Control (on by default, tvOS 27 and
later; the row is absent on tvOS 26, whose WebKit lacks it): every
navigation's requests carry `Sec-GPC: 1` and pages read
`navigator.globalPrivacyControl` as true
(`WKWebpagePreferences.globalPrivacyControlEnabled`, set in the navigation
delegate). It asks sites not to sell or share the user's data, and some
laws (California's CCPA, Colorado's privacy act) make that request binding.
It is on by default because a browser that blocks trackers by default
should also say so where the law listens; it costs one header and leaves
no trace the user would not want. Safari turns it on in private browsing
only; this app has no reason to send less in a normal tab. The flag is
the same for every site, so it adds no identifying bit beyond saying the
browser supports it. In the simulator (2026-11-07) the test server saw
`gpc=1` on `/find?gpc=1` and a page probe read
`navigator.globalPrivacyControl` as true.

Deleting the app removes its container, `UserDefaults` included. Keychain
items can outlive it (the simulator kept the cookie copy through a delete),
so the first launch after an install deletes every profile's cookie copy
and every PIN before the cookie restore runs, and only then sets
`install.marker` in `UserDefaults`. A reinstall starts signed out, with
no PIN. Besides the cookie copies and the PINs, only the phone remote's
pairing goes to the Keychain ([Phone remote](#phone-remote)), and the
reinstall leaves that alone.

Clear Cookies & Website Data also resets the ephemeral sessions and deletes
what older Webby builds left: the shared session's cookies and cache, its
`HSTS.plist` host list, and Webby's `BrowserCache` folder.

The hosts that sent HSTS, the HTTP/3 hints (`Alt-Svc`) a site sent,
tracking prevention's records (each site's last user interaction and the
third parties it loaded, `ResourceLoadStatistics/observations.db`) and
Private Click Measurement's (an ad clicked on one site and the site it led
to, `ResourceLoadStatistics/pcm.db`) are not among WebKit's public data
types, yet each tells which sites were visited. Clear Cookies & Website
Data and Clear Site Data add WebKit's private names for them,
`_WKWebsiteDataTypeHSTSCache`, `_WKWebsiteDataTypeAlternativeServices`,
`_WKWebsiteDataTypeResourceLoadStatistics` and
`_WKWebsiteDataTypePrivateClickMeasurements` (`PrivateWebsiteDataTypes` in
BrowserCore). Each is used only when WebKit exports its constant
(`dlsym`) and, when WebKit answers the private
`_allWebsiteDataTypesIncludingPrivate`, lists it. A type that fails
either check is left out, and the first clear of the run writes one
`storage` line naming it and the tvOS version, so the clear still runs
and nothing crashes. Clear Site Data takes them for the one site:
WebKit lists HSTS hosts, HTTP/3 hints and tracking prevention's records
as records by site, like cookies, except an HSTS host on WebKit's preload
list, which no record lists (measured 2026-11-12), so only Clear Cookies &
Website Data removes that one's entry. Tracking prevention's records go
with the site's other data because they name it as visited. The cost is
small: tracking prevention forgets that you used the site, which matters
only where another site embeds it, and its cookies are gone anyway.
Private Click Measurement's go with the site for the same reason: Clear
Site Data removes each ad click whose source or destination is the site,
and leaves the clicks between other sites. Clearing empties the tables
of `observations.db` and `pcm.db` and leaves the files, which WebKit keeps
open (measured in the tvOS 27.2 simulator, 2026-11-12). Clear Cache leaves
all four, since they are not there to load pages faster. Deleting a profile for good removes its whole WebKit folder,
these with it.

## Profiles and Guest

Deleting a profile keeps its data on this Apple TV for 30 days under
Settings > Profiles > Recently Deleted (owner, 2026-11-14), sign-ins
included, so a deletion can be undone. Delete Now there removes it at
once. A profile with a PIN keeps its PIN while it waits, and Restore
asks for it, so a locked profile cannot come back without it. Other
Apple TVs that sync delete their copy at once and keep nothing
([`storage.md`](storage.md#recently-deleted)).

A paired phone is not a profile's owner: while the active profile has a
PIN, each phone session starts locked and gets nothing of the profile (no
page, tabs, titles or favorites) until the PIN is typed on that phone,
which unlocks that session, and the TV too when the TV waits for the same
PIN, but no other session; switching profiles, Lock After and the TV's
sleep lock every session again ([`remote.md`](remote.md#profiles)).
A phone that knows the PIN could already type it on the TV's pad, so this
gives a phone nothing it did not have. The reverse does not hold: a PIN
typed at the TV unlocks the TV, never a phone. A phone that asked the TV
to switch to a profile with a PIN keeps its session unlocked only when it
typed every digit of the right PIN itself
([bug](bugs/2026-11-15-tv-pin-unlocks-asking-phone.md)), and a command a
phone sent before its session locked does not run after the lock
([bug](bugs/2026-11-15-command-runs-after-session-locked.md)).

Siri works only in an open, unlocked profile. A Siri command given while
the picker is up waits behind it and runs once the PIN opened the profile,
as an `appletvbrowser://open` link does; it never closes the locked picker.
Siri hears the names of no favourite of a locked profile, nor of a profile
with a PIN that is not open
([bug](bugs/2026-11-15-siri-past-profile-lock.md)).

Each profile's sign-ins, site storage, history, bookmarks, tabs, settings,
per-site choices, block list choices, userscripts and extensions are its
own ([`storage.md`](storage.md#profiles)): every profile's WebKit store has
its own cookie file, since a store without one shares WebKit's default
cookies with every other store (measured, research note), and every other
folder of the store lies in the profile's own folder, which the app checks
before it makes the store ([`engine.md`](engine.md#website-data)). A UI test
(`ProfileTests.testProfilesKeepSiteDataApart`) writes a cookie,
localStorage and IndexedDB in one profile and checks that another profile
and the default one see none of it, and that the first sees all of it after
a kill and relaunch.

- Switching profiles closes every tab, private ones included, drops the
  private store and empties Recently Closed and `PrivateSession`: private
  tabs never carry from one person to another. Every page goes silent
  before the switch saves anything, and WebKit closes the pages as the tabs
  close, so the next person hears nothing of them. Until 2026-12-01 a page
  played on after the switch, a private one included
  ([bug](bugs/2026-12-01-profile-switch-old-audio.md)).
- The switch then ends WebKit's processes and removes the GPU process's
  shader cache, which every profile shares, so the next person's pages
  cannot time what the previous person's pages compiled. Before
  2026-12-03 a WebGL program Guest compiled was over 30 times faster for the
  next profile, and its source stayed on disk until tvOS emptied Caches
  (the same bug, "What is left"). Now Playing holds nothing of the old
  pages once the switch is done.
- The diagnostics log names a profile by its place in the list ("Switched
  to profile 3", "Profile 2 locked after 1830 s away"), never by its name.
- A profile with a PIN is covered in the app switcher whatever is on screen
  (`PrivacyCover`), and its pages stay behind the picker until the right
  PIN after Lock After.
- A video in Picture in Picture ends when its profile locks again or
  another profile opens; its position is saved for a normal tab, as when the
  player closes, and it does not go back to its page. A profile that locks
  also suspends every page's media until the right PIN, the tabs playing
  behind included, and stops Read Aloud. While the app is away the small window plays on over other
  apps; the lock is checked when the app comes back.
- **Guest** writes nothing: its settings are the app's defaults in memory,
  its store is in memory, and every tab is private, with the non-persistent
  data store private tabs use. It has no favourites, no history, no
  userscripts or extensions of its own, and pairs no phone. Leaving Guest,
  or the app ending, drops all of it; a launch never opens Guest again by
  itself. `ProfileTests.testGuestLeavesNothing` checks that a site's data
  from one Guest session is gone in the next and never reaches the default
  profile. While Guest is open, two things of it are on disk: a PDF while
  it downloads (`tmp/PDFs/`, read into memory once checked) and what
  WebKit's GPU process compiles for its pages (above). Leaving Guest
  removes both, and `ClosedPagesTests.testGuestLeavesNothingBehindAfterASwitch`
  lists every file of the app's container Guest's session wrote and fails
  on any but the device's and the next profile's.

## Profile PINs

A PIN is a lock, not encryption (owner, 2026-11-08). It keeps one member
of the household out of another's profile. It does not protect the data
from someone with the device and a Mac: the profile's sites, history and
settings are stored as they are without a PIN
([`design/profiles.md`](design/profiles.md#room-for-encryption-later)).

- Four digits, typed on the app's own pad, not the system's text entry,
  so nothing offers to remember or dictate them. The pad shows dots, never
  the digits; VoiceOver hears "2 of 4 digits entered".
- The digits are never logged, written to disk or sent anywhere. The
  Keychain keeps a random 16-byte salt and a PBKDF2-SHA256 hash with
  100,000 rounds, this device only, so it never reaches iCloud or a
  backup ([`storage.md`](storage.md#the-pin-verifier)). Four digits are
  still only 10,000 guesses for someone who can read that item.
- The count of wrong PINs is in the Keychain item too, so killing the app
  does not reset it. After 5 wrong PINs the pad waits 30 seconds, then
  twice as long after each further one, up to 15 minutes. The wait runs on
  the device's own clock, so setting the clock does not end it; a restart
  of the Apple TV, or a clock set by more than a minute, starts it again in
  full.
- A forgotten PIN has no reset: deleting the profile, with its data, is
  the way past it.
- A pattern (2026-11-15) is kept, counted and forgotten the same way: the
  Keychain keeps a salted hash of its steps, never the steps. The screen
  shows dots only, so someone watching it learns nothing; someone watching
  the thumb on the remote can. A 4-step pattern has 256 choices, so it is
  easier to guess than a PIN ([`design/profiles.md`](design/profiles.md#the-pattern)).
- A launch within Lock After of the last unlock opens the profile without
  its PIN, as a return from the background does; after the Apple TV
  restarted or slept it always asks, and a return from the background
  after a sleep asks too, whatever Lock After and Ask at Launch say
  (2026-11-15). The time of that unlock is in the
  PIN's Keychain item ([`storage.md`](storage.md#the-pin-verifier)).
- A profile the app opens by itself, the default one after the open
  profile was deleted or the open one again after a restore, opens behind
  the locked picker when it has a PIN nobody typed (`ProfileOpening`):
  knowing one profile's PIN is no way into another.
- From a phone, every edit, delete or copy of a profile with a PIN first
  needs that profile's PIN, typed on the phone's own pad and checked on the
  TV with the same attempt count and waits; it lets that one phone session
  change that profile for five minutes. A phone sets, changes or removes no
  PIN; that and Ask at Launch and Lock After stay on the TV
  ([`remote.md`](remote.md#profiles-on-the-phone)). The four digits stay in
  the panel's memory until the fourth, go to the TV once over the
  encrypted session, and are forgotten.

## Allowed websites

Settings > Privacy > Allowed Websites Only fences a profile to a list of
sites, private tabs included ([`engine.md`](engine.md#allowed-websites)).
It is a household control, as a PIN is a household lock:

- A refused address never reaches the network. The diagnostics log says
  that a page was refused, with the address as `DiagnosticsLog.page`
  writes it: scheme, host and path, never the query, and nothing in a
  private tab.
- While the switch is on, turning it off or changing the list asks for
  the owner profile's PIN, and for the profile's own only while the owner
  has none. The footer names whose PIN it asks for. Without a PIN on
  either, anyone at the TV can change it.
- The switch and the list stay on this Apple TV. iCloud, a backup file and
  a copy between profiles leave them out, so the same profile on another
  Apple TV opens every website until the fence is set up there too. A
  restore or a copy cannot take the fence down either. Until 2026-12-22
  this page said the list was synced
  ([bug](bugs/2026-12-22-allowed-websites-not-synced-as-documented.md)).
- It fences one profile's pages, and the profile can be left:
  - **Guest** has its own settings and no PIN, and the picker always
    offers it.
  - **Add Profile**, in the picker, in Settings and on a paired phone,
    makes a profile without the fence and asks for no PIN.
  - **Another profile without a PIN** opens from the picker.
  - **Play Stream Address** on a paired phone plays any address in the
    native player: it opens no page, so nothing checks the list.
  - What a userscript or an extension fetches is not checked, only the
    pages the tabs open.

## Third-party requests

This Site > Third-Party Requests keeps a site's pages from loading
anything from other sites, except hosts the user allows
([`engine.md`](engine.md#third-party-requests)). It is off unless a site
is set. The compiled lists name allowed hosts, never the site that chose
them (a list is named after a digest of its rules), live in Caches for
one run, and a private tab's list goes with the last private tab. The
hosts a page's list blocked are kept in memory with the tab for the
Hosts row (the last 50 addresses, cleared at each new page), and never
written.

## iCloud

With Settings > iCloud > Sync with iCloud on (the default), each
profile's settings, bookmarks, website settings, block list choices, My
Filters and add-on records go to the iCloud key-value store of the Apple
TV user the app runs as, so the person's other Apple TVs get them
([`storage.md`](storage.md#icloud)). That is the user's own account, and
the copy leaves the TV only through Apple's iCloud service; the app talks
to no server of its own for it.

- Save for Later goes with the bookmarks, in a key of its own: the pages'
  addresses and titles, and when each was saved and read.
- Never sent: the history list (the pages visited and when), open tabs,
  video positions, add-on code and what add-ons store, cookies and website
  data, PINs, paired phones, the diagnostics log, Guest, private tabs and
  Allowed Websites Only with its list.
- Site names are sent all the same: the website settings unit lists the
  sites the person changed something for, up to 200 per list for per-site
  zoom, This Site's choices and ad blocking turned off, and 100 each for
  cookie banners and tracking parameters
  ([`storage.md`](storage.md#icloud)). So the copy names some of the sites
  visited, without the pages, times or counts. Private tabs' choices stay
  in `PrivateSession` and are never in it.
- A profile with a PIN sends nothing, and setting a PIN removes what it
  sent: its PIN stays on this TV, so on another TV the profile would
  arrive unlocked.
- Apple's header says the store keeps values unencrypted on the device's
  disk. Whether iCloud keeps them end-to-end encrypted is not stated for
  the key-value store; treat them like the backup file, readable by
  someone with the account.
- Add-on records from iCloud are code installs: nothing runs until the TV
  says Install, as for a restore.
- Off stops the copy and leaves what is in iCloud; Remove from iCloud
  deletes it, after asking.

## Block All Cookies

Settings > Privacy > Block All Cookies (off by default) sets WebKit's
cookie policy to disallow (`setCookiePolicy:`) on the persistent store
and the private one, and on each store when it is made, so it holds from
the first page after a launch. WebKit's policy is per store, so it covers
every site and private tabs alike; there is no per-site version (This
Site's Referrer and Strict Security are per site). Measured in the
simulator with `/cookie-probe`: with it on, neither the response's
`Set-Cookie` nor the page's `document.cookie` write was kept, on a host
with no cookies. Cookies saved before it was turned on were still sent
(`localhost`'s sign-in cookie reached the server), so it stops new
cookies, not old ones: Clear Cookies & Website Data removes those. Sign-ins
and consent choices stop working while it is on.

WebKit keeps the policy itself, with the cookie file, across launches: a
build of origin/main without this switch, installed over one with it on,
still refused every new cookie in the simulator, and only turning the
switch off again (which sets allow) brought them back. So turn it off
before going back to an older build. Whether Clear Cookies & Website Data
resets it was not checked.

## Referrer and Strict Security

This Site > Referrer sets the `Referer` of the site's pages and of
everything they load: Origin Only sends the site's origin, None an empty
header. The page's own `document.referrer` is unchanged, and a link to
another site follows that site's choice ([`engine.md`](engine.md#this-site)).
Without a choice WebKit's policy already sends only the origin across
origins. Strict Security runs the site's pages in WebKit's lockdown mode,
without WebAssembly, WebGL, web audio, gamepads, speech or `FileReader`.
Private tabs follow both choices and can change them for private tabs only
(see Private tabs).

## The PDF reader

A PDF link's file is downloaded by WebKit in the tab's own session (the
site's cookies, and a private tab's private store) into `tmp/PDFs/`, which
every launch empties; the file goes when the reader closes or the tab moves
on, and a private tab's is read into memory and removed as soon as the
download is checked. PDF.js draws it in a web view of the reader's own
([`engine.md`](engine.md#pdfs)):

- PDF.js is part of the app, from `Vendor/pdfjs/bun.lock`: no request
  fetches it, at run time or on first use.
- The reader's page loads only from the app's `wbpdf:` scheme: its own
  files, PDF.js and the downloaded file. Its Content-Security-Policy and a
  content rule list block every `http`, `https`, `ws`, `wss` and `ftp`
  address, from the page and from PDF.js's worker, so a document cannot
  make the TV request anything. The site is never asked for the file a
  second time.
- Each reader's web view has a store of its own in memory, in normal and
  private tabs alike: nothing the page does is written to disk, and it
  shares nothing with the tabs.
- Where the reader stood in each document is in memory only
  (`PDFPlaces`): normal tabs' for the app's run, private tabs' until the
  last private tab closes.
- The diagnostics log gets PDF.js's error for a file it could not open,
  never a private tab's address.

## Private tabs

Tab History's tree (`NavigationTree`) of a private tab lives in memory only:
it is never written to the store or the log and goes with the tab
([`storage.md`](storage.md#tab-history)). So do its page snapshots
(`PageSnapshots`): they stay in memory, never on disk, and go with the tab
(`TabHistoryTests.testPrivateTabLeavesNoSnapshotOnDisk` checks the app's
Caches in the simulator).

Open one with Private Tab in the menu or on the start page, or New Tab on the
Private side of All Tabs. A link a private tab opens in a new tab stays
private, and so does New Tab pressed in a private tab, as Safari's + does in
private browsing: one rule, `NewTabSide`, picks the side for every way a tab
opens. A page from outside (Top Shelf, Siri, the phone) opens on the side of
the tab on screen. Only picking the normal side, Reopen Closed Tab and an
extension open a normal tab from a private one. Until 2026-12-08 New Tab in a
private tab opened a normal tab
([bug](bugs/2026-12-08-new-tab-from-private-opens-normal.md)).

A purple Private pill marks the tab in the status capsule (which
turns purple) and the menu header until the toolbar replaces them (stage 6);
its start page is on the grey private backdrop under "Private Browsing"
(stage 3 of the redesign).

In All Tabs (design stage 4) private tabs are not marked tab by tab: they live
on their own side of the "N Tabs | Private N" switch, which opens on the side
of the current tab, on the private surface, with no badge on a card and no tint
on its picture. Showing them apart writes nothing: the screen groups one tab
order (`TabOrder`), the saved session still skips every private tab
(`PrivateTabs`), and a test holds the normal side to that order. A private
card has no Add Bookmark in its held menu, and the phone's list leaves a private
card out, its action rows with it. The search screen of a private tab is on the same surface, says
"Private", shows no Recent and sends nothing to the engine. Tab History marks a
private tab with the hand symbol and "Private · not saved", not a purple pill.

Closing the tab on screen never moves you to the other side while your
side has a tab (`TabAfterClose`). The next tab on the same side shows,
else the side's most recently used tab, else the one before it. Only when
the side is empty does the other side show: its most recently used tab,
else its first. With no tab left, a new normal tab opens. Close All Tabs on
the normal side opens a new normal tab and never shows a private one. Close
All Tabs on the private side shows the most recently used normal tab, or a
new normal tab: closing every private tab is leaving private browsing,
which leaks nothing. Before
2026-12-08, closing a private tab showed whichever tab took its place in
the list, so with private tabs open you could land in a normal tab and
send the next pages into history
([bug](bugs/2026-12-07-close-tab-switches-side.md)).

- A PDF a private tab opens is on disk only while it downloads: once the
  download is checked, it lives in memory and its file in `tmp/PDFs/` is
  gone, before the reader opens ([`engine.md`](engine.md#pdfs)).
- What a private tab's pages compile for the GPU (a WebGL program, with its
  source) goes into WebKit's GPU process and its shader cache, which the
  profile's normal tabs share while the process lives, in memory and in
  `Library/Caches/com.apple.WebKit.GPU`. A normal tab's page can time
  whether a program was compiled before. WebKit keeps no cache per store;
  leaving the profile and the next launch remove it
  ([Profiles and Guest](#profiles-and-guest)). A known limit
  ([`ROADMAP.md`](ROADMAP.md#known-limits)).
- All private tabs share one non-persistent WebKit store, so a sign-in
  carries between them. When the last private tab closes, the app drops the
  store and the next private tab starts empty. If WebKit cannot give a
  non-persistent store, the tab shows a message and loads nothing.
- A private tab writes no history, site icon or video
  position (so it never shows in Continue Watching), never enters Recently
  Closed, and is left out of the saved session, Back and Forward list and
  session storage included. Its start page shows
  Favorites only: no Continue Watching, Frequently Visited or Recently Closed. A video in a private tab never resumes from a position a normal
  tab saved. A subtitle delay chosen there stays in memory
  (`PrivateSession.subtitleDelays`) and goes with the last private tab.
- A private tab that gives up its web view (idle for five minutes, past
  the four live ones, or a memory warning) keeps its Back and Forward list
  in the tab's memory for its next web view, never on disk, and loses its
  session storage ([`engine.md`](engine.md#idle-tabs)).
- Its video can go into Picture in Picture and saves nothing there either:
  no position, no checkpoint, "Private Tab" in Now Playing. Closing the
  private tab closes the small window, so the video never outlives the tab
  it came from or the private session
  ([`engine.md`](engine.md#picture-in-picture)).
- Its searches are never kept in Recent Searches, and its search screen
  shows none.
- It sends suggestions as a normal tab does (owner, 2026-12-05; [Search
  suggestions](#search-suggestions)), but fetches no icons or manifests; a
  favourite made from a private tab gets its large icon at the site's next
  visit in a normal tab.
- It starts from the sites' saved choices in This Site and can change any
  of them, as Safari's private windows can (owner, 2026-11-08): zoom,
  Request As, Dark Pages (the menu's Dark button too), the reading
  choices, Pointer Mode, Autoplay, Pop-ups, JavaScript, Strict Security,
  Referrer, the three switches (Pause Blocking in the menu too) and hidden
  elements. A change stays in memory, applies to private tabs only, wins
  over the saved choice there and never reaches normal tabs, Website
  Settings, `UserDefaults`, the store or the log. Reset This Site in a
  private tab forgets those changes for the site; all of them go when the
  last private tab closes or the app quits. No row is left dimmed: none
  is applied through a persisted WebKit object or a process-wide switch
  ([`engine.md`](engine.md#this-site)). Clear Site Data in a private tab
  clears only the private store; in a normal tab only the persistent one, and the
  Keychain copy of the cookies is written again so it forgets the site.
- When the app stops being active (the app switcher, the TV's Home
  button) with private content on screen, a black window covers every
  window of the app, so the system's snapshot of the app shows none of it.
  Private content is a private tab on screen, the native player or
  Picture in Picture playing a private tab's video, and any screen over
  the page (the menu's tab thumbnails, All Tabs) while a private tab is
  open (`PrivacyCover`). The cover goes when the app is active again.
- Top Shelf links never open in a private tab, and nothing a private tab
  played reaches the shelf's Continue Watching: the player keeps no
  position for a private tab.
- Set Current Page as Home Page (Settings > Search, and Set as Home Page on
  the phone's This Site sheet) is dimmed over a private tab's page: the address
  would be saved in the settings (`HomePage` in BrowserCore). The footer
  says why.
- Clear Cookies & Website Data leaves the private store alone: it lives in
  memory and ends with the last private tab.

Bookmarking a page from a private tab is your explicit choice: the bookmark
behaves like any other, Top Shelf included. Save for Later from a private
tab's Share is the same choice and keeps the page like any other saved
page. All Tabs' and the sidebar's held menus offer neither for a private
tab, and a private tab's start page shows no Save for Later shelf, as it
shows no Frequently Visited.

A page a phone sends over a private tab opens in a private tab and is never
listed on From Your Phone, and a private tab's start page does not show that
shelf.

QR Code in the menu works in a private tab too (decided 2026-11-07). The code holds
only the address already on screen, it is drawn on the TV and nothing is
sent or kept; the panel carries the Private pill. Hiding it would not hide
the address, which the menu shows anyway. The start page and addresses that
are not http(s) have no code, and an address longer than a QR code holds
(2,331 bytes at correction level M) gets a toast instead.

The old global Private Browsing setting is gone. A TV that had it on opens
its first tab as a private one after the update, once.

## Sign-in prompts and AutoFill

WebKit draws the page's fields and never gives them focus on tvOS, so
WebKit's own AutoFill does not run. When you click a text field, WB asks
for the value in its own prompt and writes it into the page. The prompt
shows the page's host under the title, with a lock, or a yellow "Not
Secure" warning on http.

That host is the page's own `location.origin`, read by the click script
in the page you clicked. It is not the tab's address: while a load is
pending, WebKit already reports the next page's address although the old
page is still on screen, so a page could otherwise start a slow load to
your bank and get a prompt titled with the bank's name. The values are
written only if the page is still on that origin when you answer
(`PageFill` in BrowserCore). The click, fill, select and Send Enter
scripts run in WebKit's client world, so the page cannot change what they
read or report. Fields inside a frame are not reached: the click lands on
the frame element, so a frame never names a prompt.

Sign-in fields use the `username`, `password`, `newPassword` and
`oneTimeCode` content types, so tvOS can offer a login from your iPhone or
the TV's saved passwords. They also answer UIKit's private
`_autofillContext` with the page's origin under `_WebViewURL`, the keys
WebKit uses on iOS. The tvOS 27.2 runtime reads that context from
`-[UIKBAutofillController autofillContextForInputDelegate:]`; the
simulator logged the call for both fields. Only the origin goes there,
never the path or query.

Limits:

- No public tvOS API names a website for a native field. Associated
  domains cover only the app's own domains, and the web-browser passkey
  APIs are marked unavailable on tvOS.
- Whether the TV filters saved logins by that origin needs a test on the
  Apple TV with an iCloud Keychain account. The simulator has no saved
  logins.
- If a tvOS release stops reading the context, the fields keep their
  content types and AutoFill falls back to logins not matched to the site.

## The page on screen while a load waits

As soon as a load starts, WebKit reports the next page's address, and the
old page stays on screen until the new one arrives. A page can start a load
that never answers. So whatever the page on screen asks for is decided
for that page, never for the address being loaded, and a choice that lets
it do more must hold for both (`ShownPage` in BrowserCore):

- the sign-in prompt's host ([above](#sign-in-prompts-and-autofill)),
  Hide an Element's site, and an extension's scripts and CSS;
- the block list rule question: the page reports its own address, and the
  TV asks only while that page is on screen and no load of another site
  waits;
- This Site > Pop-ups, and a userscript's tabs: Allow holds only when
  both sites allow;
- This Site > Autoplay: media may start by itself only when both sites
  allow it;
- Keep Playing when you switch tabs, by the same rule;
- the native player's request for the page's video: the cookies go only
  when both pages are the video's site, and the Referer, the remembered
  position and player choices, and the site Now Playing names are the
  page on screen's;
- Blocking on This Site: WebKit judges each request by the page that makes
  it, so a page cannot lift blocking from its own requests by starting a
  load of a site where you turned it off;
- JavaScript and the per-load choices (Referrer) of the frames the page on
  screen adds;
- what an extension learns of the tab: the page on screen's address and
  title, each only where it may see that page, and the address being
  loaded as `pendingUrl` only where it may see that one;
- Use Reader Automatically, read again a moment after the page loaded.

Until 2026-12-04 these read the address being loaded
(docs/bugs/2026-12-03-rule-guard-names-pending-site.md,
docs/bugs/2026-12-04-pending-load-reaches-old-page.md).
`mise run lint:pending-page` fails on a new read of a site's choice for
that address, of the engine's page being loaded, or of an extension's
view checked against it, unless `scripts/lint/pending-page.allow` says
why it is right there. Since 2026-12-22 it fails on every read of a web
view's address outside the tab and the engine: a page's window was named
for the address asked for, over what its opener wrote there
(docs/bugs/2026-12-22-window-names-uncommitted-address.md).

## What a page sees of Find on Page

Find on Page, and the count the search screen's Find on This Page shows,
look for your words in WebKit's client world. It shares the page's DOM but
none of its JavaScript, so the page cannot read the words by replacing the
string methods the search calls
(docs/bugs/2026-11-16-page-reads-typed-address.md). Since 2026-11-21 the
search also leaves nothing in the page
(docs/bugs/2026-11-16-find-on-page-shows-query.md):

- The matches are ranges kept in the client world. WebKit shows them with
  its find overlay, a layer over the page that dims it and leaves the
  matches clear: not an element, a selection or a custom highlight
  (`CSS.highlights`), all of which the page's scripts can read. The ring
  on the current match is a view of the browser over the page.
- No style and no padding go into the page while the bar is open.
- **Left:** a step scrolls the page, and its own scrolling boxes, to the
  match, and the page can read where it was scrolled to, as with Find in
  any browser. A page built for it, with each word it guesses at a place
  of its own, can tell from that which of them was searched for.

Before, each match was a `mark` element holding the words, which the page
could read. `/find-watch` ([`test-pages.md`](test-pages.md), row 12f) and
`PageIsolationTests.testThePageCannotSeeWhatFindOnPageLooksFor` check it in
the simulator.

## What a page can tell about the browser

A page reads the user agent, which names Safari, as from any browser. What
the browser's own scripts leave among the page's scripts can say more:

- **Nothing of its start script, since 2026-11-21.** It ran in the page's
  world of every main frame and left `window.__wbInstalled`,
  `window.__wbSend`, a `window.open` of its own, a style with
  `.__wb-focus`, and the handler `__wbBridge`, which it looked up where a
  page could watch the name go by. They were the same for every user and
  launch, so they linked no visits, but any page could tell that it ran in
  this browser
  ([bug](bugs/2026-11-21-bootstrap-names-identify-browser.md)). New windows
  are now WebKit's own, and the notices that the page changed come from
  WebKit's client world, which shares the page's DOM but none of its
  JavaScript.
- **Nothing of the video bridge's names, since 2026-12-01.** It ran in
  the page's world of every frame and left `window.__wbVideo`, the handler
  `__wbVideo` (and so `window.webkit`, which WebKit gives a page's world
  only when an app adds a handler there), `__wbNative` on a video while the
  native player showed it, its own Picture in Picture methods, and
  `__wbMediaSession.*` events on `window`. The bridge now runs in a world of
  the browser's; WebKit's own setting refuses Picture in Picture; and the
  shim left in the page's world tells the bridge with an event of a type
  made at random at each main-frame navigation, which the bridge's world
  stops before any listener of the page's
  ([bug](bugs/2026-11-21-video-bridge-names-identify-browser.md)). Since
  2026-12-06 the bridge also walks the page's shadow roots and listens
  there for a video's start
  ([bug](bugs/2026-12-06-play-video-misses-internet-archive-player.md));
  the walk, the listeners and their timers are the bridge world's, and
  nothing is added to the page's world or its DOM. A page's own listener
  cannot list them; what it could time is a click taking a little longer
  while the bridge walks the page.
- **Nothing that links two loads, and no press, from a frame the page
  prepared, since 2026-12-04.** A page can add a frame whose `src` is
  still loading and reach its window first: WebKit gives that first empty
  document no user scripts and keeps the window for the frame's page, so
  the shim and a page-world userscript there take the page's built-ins.
  The page then reads the names they use. Until 2026-12-04 those were made
  once per launch, the same in every tab, private tab and profile, so two
  sites compared them; and the page could send the media session chain's
  tell itself, which the app took for a press of Play/Pause (two raised
  the toolbar, one let a site whose Autoplay is Block play). Every such
  name is now made for one main-frame navigation (`PageWorldNames`), and a
  press reaches the app only through the browser's own media session
  handlers, which WebKit calls; a page's own handlers wait in its world
  until the browser's ask for them
  ([bug](bugs/2026-12-03-prepared-frame-reads-launch-names.md)).
- **What still tells it: the video shim's eight functions**, which have to
  stay among the page's scripts to catch the page's own calls: the
  `webkitEnterFullscreen` and `webkitEnterFullScreen` methods and the
  `webkitSupportsFullscreen` and `webkitDisplayingFullscreen` getters of
  `HTMLVideoElement`, `requestFullscreen`, `webkitRequestFullscreen` and
  `webkitRequestFullScreen` of `Element`, and
  `MediaSession.prototype.setActionHandler`. Their names, lengths and
  attributes answer as WebKit's do. Since 2026-12-18 each is a proxy
  (`PageFunctions.replaceBuiltIn`): `Function.prototype.toString` gives
  JavaScriptCore's text for any proxy, not the browser's source, and an
  error thrown through one shows an unnamed native frame where it named a
  `user-script:` frame. A page that looks can still tell these functions
  are not WebKit's, and that set marks a browser that catches full-screen
  calls; it reads no name or code of this one. They are the same for every
  user and launch, so they link no visits
  ([bug](bugs/2026-11-21-video-bridge-names-identify-browser.md)).
- **Nothing of the error status check, since it came on 2026-12-05.** A
  main-frame answer with a status of 400 or more is looked at once or twice
  after its load, to see whether it shows anything
  ([`engine.md`](engine.md#the-error-screen)). The look runs in WebKit's
  default client world: it reads the page's text, boxes and computed styles
  and changes nothing, and none of its names reach the page's world. A page
  that measures its own timing could see one style and layout pass it did
  not ask for; nothing else tells it the look ran. The diagnostics log gets
  the status and the address, and only "(private tab)" for a private tab.
- **How it treats a page's windows, as any pop-up blocker's can be
  told.** Since 2026-12-05 a click on a link lets the page open a window
  only to that link's address, the page's own tab is kept from leaving for
  another site right after a window, and a link the page cancelled while
  asking for a window elsewhere is opened by the browser
  ([`engine.md`](engine.md#pop-ups-and-tab-unders)). A page that tries this
  sees the result, as it would with other browsers' blockers. Where the
  click landed is read in the browser's own world, so the page sees no
  lookup, and the decision lives in the tab's memory only.
- Add-ons a page can see: [Userscripts and extensions](#userscripts-and-extensions).

`/browser-names` ([`test-pages.md`](test-pages.md), row 12h),
`PageIsolationTests.testThePageFindsNoNameOfTheBrowsersStartScript` and
`testTheNativePlayerLeavesNoTraceOnThePagesVideo` check it in the
simulator; the first fails on any name, handler or replaced function
beyond those eight, whatever it is called.

## How we checked

On the `WebBrowser-Testbed` simulator (tvOS 27.2) with a logging HTTP
server on the Mac and `CFNETWORK_DIAGNOSTICS=3` for the app's own
requests:

- Typing "weather" sent nothing with suggestions off, nothing in a private
  tab with them on, and six requests to the chosen engine only, without
  cookies, with them on (before 2026-12-05, when private tabs began to send
  them too).
- A normal tab fetched the page's declared icon from the page's server
  with no cookie; a private tab fetched nothing.
- A private tab did not see a normal tab's cookie, a second private tab saw
  the first one's, and after both closed a new one saw none.
- After Clear Cookies & Website Data, a reloaded page sent no cookie and
  the app fetched the site's icon again.
- The native player sent the page as Referer and the tab's cookies with a
  video on the page's own host, and neither with a video on 127.0.0.1 from
  a localhost page (before 2026-11-07; another site now gets the page's
  origin as Referer, still no cookie, see `/hotlink` in
  [`engine.md`](engine.md)). In a private tab it sent the private store's cookie;
  after quitting the app no file in the simulator contained that cookie,
  and a cookie a video response set during native playback reached neither
  WebKit's cookie file nor the app's own cookie storage.

## Phone remote

Off by default. While it is on and the app is in front, the TV runs a
small web server on the local network (on a port the TV drew once from
20000 to 44999 and keeps, over TCP, and over UDP for the secure transport
when the build has a public loader), and a phone that scanned the pairing code in the menu's Phone
Remote can drive the browser ([`remote.md`](remote.md)). It stops when the
app leaves the front. The TV sends nothing anywhere: it only answers phones
that connect to it, and everything after the loader page is encrypted. With
This Network set to Shared, the phone loads the loader from its public
host, which then sees the phone's address and that it opened the page, as
for any web page; the fragment with the TV's address and the secret never
leaves the phone.

What a paired phone is told:

- the page on screen (title and address), unless it is a private tab's;
- the normal tabs (title and address); private tabs are left out
  entirely, not just their pages;
- the favorites;
- when that phone asks for an export, every bookmark of the active
  profile, as a file sent to it alone; never in Guest, which keeps none,
  and never to a session locked to a profile's PIN
  ([`remote.md`](remote.md#bookmarks-on-the-phone));
- that the TV is asking for text, with the field's label (no label in a
  private tab), and whether it hides what is typed. Never what a field
  holds;
- what plays: the title (not in a private tab), position, length, rate;
- for This Site on the phone, the page's zoom and This Site's choices for its site.
  Over a private tab: no site name, and no value for a choice This Site
  dims there;
- on a screen without the pointer (the menu, the start page, a panel, the
  tab grid, the search screen, an alert), the labels of its buttons,
  switches and lists, with the switches' and choices' values. That covers
  what those screens show: Settings, history and bookmarks while their
  panels are open, the start page's favorites and Continue Watching. Never
  a field's value, never a private tab's title, address or site on any
  screen, and while a private tab is on screen only the browser's own
  controls (those with an accessibility identifier);
- when that phone backs up the active profile, the sections it chose, as
  a file sent to it alone ([Backups](#backups)); never in Guest and never
  to a locked session;
- when that phone opens Library > Diagnostics, the TV's diagnostics log,
  to it alone, with every address it may not see replaced: other
  profiles' pages, every address in Guest, and the addresses of lines
  older than the profile tags while any profile has a PIN
  ([`remote.md`](remote.md#diagnostics-on-the-phone)); never to a locked
  session;
- when the owner presses Send to Phone in the TV's menu, the page on
  screen or the link under the pointer, to every phone that may see the
  active profile, also from a private tab: that is the owner's own
  choice. The phone keeps the last 10 in its page's storage, never a
  private tab's, and the TV's log says only that something was sent
  ([`remote.md`](remote.md#send-to-phone));
- when that phone asks to copy one profile into another, per section what
  each of the two holds (counts only), and only after the PIN of each that
  has one;
- the active profile and the profiles to switch to, by name and picture
  (Guest by the TV's word for it), never which ones have a PIN; while the
  TV shows its PIN pad, whose PIN it asks for and how many digits are
  typed, never the digits. While a profile is locked behind its PIN,
  nothing of its pages, tabs or favorites.

What it can do: move the pointer, click, scroll, type into the TV's open
prompt, open an address or search, switch, open and close normal tabs,
open favorites, add the page on screen as a favorite, rename, move and
delete favorites, import a bookmark file into the active profile (it
sees a preview of the counts first, and nothing changes until it says
Add), restore a backup into the active profile (the same: a preview, then
one confirmation), play, pause, skip and seek, press Back, Menu, Home and
Select, change the page's zoom and This Site's choices, and press any
control on a screen without the pointer, Settings' included, as the Siri
Remote can, except the TV's own questions: Allow a new phone?, Open a
link from…?, Allow Trusted Rules?, Install Restored Add-ons? and the
install sheets, which only the Siri Remote answers. It drives whichever profile is active and can switch
profiles, typing a PIN on the TV's pad when one is asked for, with the
same attempt count and waits. It can add, rename, repicture, delete and
copy profiles, after the PIN of each profile with one; never in Guest. It cannot read a page, cookies, or what a
field holds, and cannot select or close a private tab. Its Back never
leaves the app. It can write a site's CSS, which applies to that site's
pages in every tab, private ones too, and stays after the phone is
removed. That CSS cannot load an address
([What a page can see of hidden elements](#what-a-page-can-see-of-hidden-elements)).

To list a screen's controls the app runs its accessibility runtime while
the phone remote is on ([`remote.md`](remote.md#the-accessibility-runtime));
it reads only the app's own views and sends nothing anywhere but to a
connected phone.

What stays on the TV: each paired phone's own credential, in the
Keychain on this device only (the code's secret is one-time and only in
memory: [`remote.md`](remote.md#the-one-time-code)), and the list Settings >
Phone Remote shows, in `UserDefaults`: for each phone its name (what the
phone suggests from its user agent, "iPhone · Safari", or what the user
types on the phone or the TV), its system and browser version from the
user agent, whether it is the Home Screen copy, the private IPv4 address
it was last seen at on the home network, when it was paired and last
seen, and whether it last used the secure transport or the home network.
No other identifier (no MAC address, no model) is known or kept. Removing a phone
there disconnects only that phone; Forget All Phones disconnects every
phone and replaces both codes, the QR code and the one to type. The diagnostics log records the server
starting and stopping, a phone paired (with the transport) or removed,
with the number paired, and refused requests (the reason only, no name, address or
secret), and for a bookmark file only counts (links read, added, already
there, without room), never an address or title from it. The file itself
stays in memory until it is added or dropped. On the phone, the loader keeps its credential in the
`localStorage` of the page's origin, never in the page's address: for Add
to Home Screen the address holds only a one-time transfer secret for ten
minutes at most ([`remote.md`](remote.md#add-to-home-screen)). A phone
that pairs with the typed code is named in the TV's "Allow a new phone?"
question with the same short name.

None of this list holds for agent access, a developer launch mode for test
scripts ([`remote.md`](remote.md#agent-access)): a launch with
`-WBAgentAccess YES` and a one-launch test secret also answers that test
phone with the labels and values of everything on screen, private tabs
included, and can press any control. A normal launch, and any phone paired
through the code, never can.

### Backups

A backup ([`storage.md`](storage.md#backup)) is a JSON file on the phone,
**not encrypted**: anyone who gets the file reads the profile's bookmarks,
settings, per-site choices and add-ons, and, when they were chosen, its
open tabs, history and what it watched. The panel says so on the Back Up
sheet, and says that the file holds the history while History is on. It
holds no cookie, site data, PIN, paired phone or credential (a test reads
the bytes of a backup of a profile that has all of them). The TV keeps
the file it made only while it sends it, and a file to restore in memory
only, until it is restored or cancelled, the phone sends another, or the
profile changes; after ten minutes it can no longer be restored.

A known limit, decided on 2026-11-10: the panel reaches the phone over
plain HTTP at Home, where the page has no `crypto.subtle`, so the phone
cannot encrypt. What would close it: a passphrase typed on the phone and
sent to the TV, which derives a key from it (PBKDF2, as for the PIN, with
far more rounds) and encrypts the file itself before it leaves (and
decrypts an upload), so the file is never in the clear outside the TV. Not
built yet.
