# Possible: Safari may drop a phone's pairing after a week without a tap

Status: open

Possible, not observed: the owner has never lost a pairing this way.

WebKit announced in March 2020 (Safari 13.1, iOS 13.4) that Safari
deletes "all of a website's script-writable storage after seven days of
Safari use without user interaction on the site". That covers
`localStorage`, IndexedDB, sessionStorage and service worker
registrations, and cookies a page sets from script; cookies a server sets
are not capped. Only days Safari is used count, and WebKit's
tracking-prevention page defines interaction as "a user click, tap, or
keyboard entry", not scrolling. Home Screen web apps keep their own count,
and since iOS 14 WebKit exempts their first-party domain.

The loader keeps the phone's pairing in `localStorage` ([`remote.md`](../remote.md),
Pairing), so a phone that does not tap the remote's page for a week of
Safari use could lose it. It would then scan the code again and the TV
would list it twice. Open on TV's Shortcut keys live in the same storage
([`design/open-on-tv.md`](../design/open-on-tv.md)).

Not confirmed for iOS 27: how the days are counted now and how Home Screen
copies behave. Reports conflict: in WebKit bug 211775 a reporter saw
Safari keep `localStorage` past the cap while cookies went, and the bug
was closed as a duplicate with no statement on the storage.

Mitigations:

- Any tap on the remote's page counts, so regular use never triggers it.
- The Home Screen copy has its own count and the exemption.
- The TV could mark a phone not seen for weeks as stale in Settings, so
  the duplicate is easy to remove.

Sources: <https://webkit.org/blog/10218/full-third-party-cookie-blocking-and-more/>,
<https://webkit.org/blog/11338/cname-cloaking-and-bounce-tracking-defense/>,
<https://webkit.org/tracking-prevention/>,
<https://mjtsai.com/blog/2020/03/26/safari-13-1-third-party-cookie-blocking-and-7-day-script-writeable-storage/>,
<https://bugs.webkit.org/show_bug.cgi?id=211775>.
