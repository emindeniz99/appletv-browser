# Possible: Safari may drop a phone's pairing after weeks without a tap

Status: fixed (76d3694f)

Possible, not observed: the owner has never lost a pairing this way. The
fix makes a phone that lost it scan once and stay listed once; the pairing
itself cannot outlive the storage (Mitigations, below).

## The problem

The loader keeps the phone's pairing in its origin's `localStorage`
([`remote.md`](../remote.md#pairing), Pairing step 3), and so does Open on
TV with its Shortcut keys
([`design/open-on-tv.md`](../design/open-on-tv.md)). Safari deletes a
site's script-written storage after a stretch of Safari use without a tap
on that site. A phone that lost it had to scan the code again, and the TV
then listed it twice: the old entry kept its credential, a place among the
eight, and a row in Settings.

## What Safari deletes, checked on 2026-12-18

WebKit's tracking-prevention page still says seven days: Safari "deletes
all cookies created in JavaScript and all other script-writeable storage
after 7 days of no user interaction". It lists IndexedDB, LocalStorage,
media keys, SessionStorage, and service worker registrations and cache.
A "user click, tap, or keyboard entry" counts as interaction; scrolling
does not. "The first-party domain of home screen web applications is
exempt."

WebKit's own source, read on its main branch on 2026-12-18, adds this:

- **What goes.** A site past its limit lands in
  `domainsToDeleteAllScriptWrittenStorageFor`
  (`ResourceLoadStatisticsStore::registrableDomainsToDeleteOrRestrictWebsiteDataFor`).
  `NetworkProcess::deleteAndRestrictWebsiteDataForRegistrableDomains`
  deletes the monitored types for it (`WebResourceLoadStatisticsStore::monitoredDataTypes`:
  DOM cache, IndexedDB, LocalStorage, media keys, session storage,
  service workers, file system) and only those cookies a script wrote:
  `ScriptWrittenCookiesOnly::Yes`, `IncludeHttpOnlyCookies::No`. WebKit
  marks a cookie as script-written since 251397@main (June 2022) when
  `JS_COOKIE_CHECKING` is on, and `PlatformEnableCocoa.h` turns it on for
  iOS. A cookie the TV sets in an HTTP response stays.
- **How long.** Days count as "operating dates", days with Safari use. The
  code has two windows: 7 operating days (`operatingDatesWindowShort`) and
  30 (`operatingDatesWindowLong`). Since February 2024 a site gets the
  7-day window only when a prevalent (tracking) domain sent the user to it
  with link decoration; any other site, the TV's page included, gets 30
  (`shouldRemoveAllButCookiesFor`, `DataRemovalFrequency`). The commit of
  2026-12-10 describes that as the current rule: a site without a tag "has
  its script-written data deleted after 30 operating days without user
  interaction". The same commit turns the general deletion off where the
  experimental `FilterLinkDecorationByDefaultEnabled` preference is on.
  iOS 27.2 shipped before that commit.
- **Which origin.** The loader's storage belongs to `http://<tv>.local:<port>`
  or `http://<tv-ip>:<port>`, and ITP tracks it under the registrable
  domain of that host: the `.local` name or the address itself. No rule
  skips plain HTTP, `.local` names or IP addresses. `localhost` is left out
  of classification as a tracker (2019), not out of this deletion. The
  exempt sites are app-bound domains, managed domains, domains an app
  configures as persisted, and the Home Screen web app's own domain
  (`domainsExemptFromWebsiteDataDeletion`).
- **`navigator.storage.persist()`** does not help: WebKit grants it only to
  an origin that is already exempt (2023), and WebKit's storage policy
  post names Home Screen use as one of its heuristics.

So on iOS 27 a phone that uses the remote at least once in about 30 days of
Safari use keeps its pairing; any tap in the panel resets the count. The
7-day figure applies if Apple's own Safari build sets the short window for
every site, which the public source does not show and nobody here
measured. The Home Screen copy of the page is exempt. Two other ways lose
the storage and the cookie together: Safari > Clear History and Website
Data, and eviction under storage pressure (least recently used origins
first, WebKit's storage policy of 2023).

Not measured on a phone: the real window on iOS 27.2, and whether Apple's
build matches the source. WebKit bug 211775 reports `localStorage`
surviving the cap while script-written cookies went; it was closed as a
duplicate without an answer on storage.

## Mitigations compared

| Option | What it covers | Cost and risk | Verdict |
| --- | --- | --- | --- |
| (a) The TV sets a cookie that gives a page with empty storage its pairing back | the pairing and a scan | On the TV's own page every request goes over plain HTTP, so the cookie travels in the clear. Whatever restores a pairing from it alone is a bearer credential an eavesdropper on the Wi-Fi reads, and Home's one promise is that an eavesdropper gets nothing. Cookies ignore the port, so every service on the TV's host name would receive it. The public loader on its own host never sees a cookie the TV sets, and WebTransport sends none. Shared stays off anyway. | Rejected: no safe form on HTTP |
| (b) Pairing the same phone again replaces its old entry | the double listing and the lost place | The TV needs to know it is the same phone without fingerprinting. A cookie the TV sets with a random value is the browser's own first-party identifier: it survives Safari's deletion, the user's own Clear Website Data removes it, and it opens nothing. A scan still authorises the pairing. | Chosen |
| (c) Settings marks a phone not seen for N weeks | a double listing that (b) misses | Settings already shows "Last seen" as a relative date ("3 weeks ago") on every row that is not connected, and Remove is one press away. A separate label adds strings in every language for the same fact. | Not built: the row already says it |
| (d) Keep the pairing where Safari does not delete it | the pairing | The Home Screen copy is exempt and already offered (This phone > Add to Home Screen). `persist()` does not exempt a Safari tab. | Already there |
| (e) The TV keeps a copy of the Shortcut keys and hands them back after (b) | the Shortcut after a lost storage | The page checks a key before it connects ([`open-on-tv.md`](../design/open-on-tv.md), Reading the fragment), so the check would have to move to the TV. Larger than this bug, for a loss that needs about 30 days of Safari use without the remote. | Left for later |

Chosen: (b), with the mark described below. (a) cannot be made safe on the
home network, and (b) solves the part that left a mess on the TV.

## The fix

The TV's page sets a cookie, `tvremote_browser`, on every `GET /`: 16
random bytes, `HttpOnly`, `Path=/`, `SameSite=Lax`, 400 days, host-only. A
load with a valid cookie gets the same value again, so a browser that uses
the remote keeps it. The browser sends it with the WebSocket's handshake;
the TV keeps a digest of it (SHA-256 under a label, 16 bytes) beside the
phone that enrolled or last connected with it (`BrowserMark`,
`RemoteKeys.marks`, `PairedPhone.mark`, key `m`).

When a session enrols with a code and carries a mark another paired phone
has, and that phone is not connected, the TV revokes the old credential,
drops the old entry and gives the new one the old name
(`RemoteServer.replaceable`, the `enrolled` event's `replacing`,
`PairedPhoneList.add(_:replacing:)`). A phone that is
connected is never replaced: it still holds its pairing, so the enrolment
is another tab of that browser or someone who copied the cookie. A phone
paired before this change gets its mark the next time it connects
(`phoneMarked`), so already paired phones are covered too.

Who can read the cookie: no script (`HttpOnly`), so neither the loader nor
the panel; any server on the TV's host name, on any port; and anyone
watching the home network, since the TV's page is plain HTTP. It grants
nothing alone. Someone who has it and a valid code can make their pairing
replace that phone's entry while the phone is away, and they could pair
with that code anyway. The secure transport carries no cookie, so on the
public page (Shared, off today) a lost storage still lists the phone
twice.

What stays lost: the pairing itself (one scan brings it back), and Open on
TV's Shortcut keys (Add Open on TV Shortcut again, then delete the old
Shortcut). A browser whose cookie went too (Clear History and Website Data,
another browser, Private Browsing) is a new phone, as before.

## Tests

- `RemoteServerTests`: the same browser pairing again replaces its old
  entry and the old credential gets 4401; another browser, no cookie, or a
  connected phone add a phone; a full TV still takes the same browser; a
  phone paired before marks learns its mark on connect; only `GET /` sets
  the cookie, with the attributes above.
- `RemoteKeysTests`: marks follow phones, one mark names one phone, the
  cookie parser and the digest; the eight longest records still fit with a
  mark.
- `PairedPhonesTests`: the replacement keeps the old name; the mark
  round-trips under `m`.
- `e2e-secure.mts` (`checkStorageLost`, quick tier too): the TV's own page
  pairs in a WKWebView, cannot read its cookie, has its `localStorage`
  cleared as Safari would clear it, scans the new code and pairs, and the
  TV's count of phones stays the same.

A real iPhone still has to show it: device checklist item 113.

## Sources

- <https://webkit.org/tracking-prevention/>
- <https://webkit.org/blog/10218/full-third-party-cookie-blocking-and-more/>
- <https://webkit.org/blog/14403/updates-to-storage-policy/>
- WebKit source at
  [`e5f3353`](https://github.com/WebKit/WebKit/tree/e5f335313225d01d505a223272d2cd326833b0ff):
  `Source/WebKit/NetworkProcess/Classifier/ResourceLoadStatisticsStore.cpp`,
  `Source/WebKit/NetworkProcess/Classifier/WebResourceLoadStatisticsStore.cpp`,
  `Source/WebKit/NetworkProcess/NetworkProcess.cpp`,
  `Source/WebKit/Shared/ResourceLoadStatisticsParameters.h`,
  `Source/WTF/wtf/PlatformEnableCocoa.h`
- WebKit commits: script-written cookies marked,
  [251397@main](https://github.com/WebKit/WebKit/commit/a2db53cd97dc8136ac5c2a22d4cd2b53d0d717d6)
  (2022-06-08); the 7 and 30 operating-day windows,
  [`4506123`](https://github.com/WebKit/WebKit/commit/45061230013728ec9c4900b01b12af26dc592b4b)
  (2024-02-09); `persist()` only for exempt origins,
  [`fb634d8`](https://github.com/WebKit/WebKit/commit/fb634d8ebf1e903515286602488a23367c6a1e61)
  (2023-05-18); `localhost` left out of classification,
  [`72915f7`](https://github.com/WebKit/WebKit/commit/72915f7e13028af059bc9a34056611431f8304a5)
  (2019-03-11); general deletion relaxed behind a preference,
  [`e5f3353`](https://github.com/WebKit/WebKit/commit/e5f335313225d01d505a223272d2cd326833b0ff)
  (2026-12-10).
- <https://mjtsai.com/blog/2020/03/26/safari-13-1-third-party-cookie-blocking-and-7-day-script-writeable-storage/>
- <https://bugs.webkit.org/show_bug.cgi?id=211775>
