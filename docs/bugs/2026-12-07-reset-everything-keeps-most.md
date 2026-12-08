# Reset Everything keeps the settings and most of the profile

Status: fixed (31fe3137)

Found in the audit of what came from Webby
([`2026-12-07-webby-audit-ui.md`](../research/2026-12-07-webby-audit-ui.md), M7).
Webby's own guide listed it under its known issues.

## What happens

Settings > Privacy > Reset Everything asks "Reset Web Browser?" and says
"Clears cookies, caches, website data and history. Bookmarks are kept."
It clears website data, history, Continue Watching, per-site settings and
Recently Closed. It keeps every setting, the favourites and bookmarks,
Save for Later, the search engines, userscripts and extensions, block list
choices, other profiles and paired phones. Only the bookmarks are named.

## The cause

The alert runs `DataCleaner.clearWebsiteData` and
`BrowserViewController.clearHistory`, Webby's pair. `privacy.md` lists
what each item keeps, so the behaviour is deliberate; the name and the
alert are what mislead.

## Evidence

Read: the alert's action and the Privacy rows it runs, against
[`privacy.md`](../privacy.md#what-stays-on-the-tv).

## The fix (31fe3137)

The owner's choice: keep what it does and name it for that. The button is
Clear History & Website Data, beside Clear Cookies & Website Data and
Clear History, the two rows it runs. Its question:

> Clear History & Website Data?
>
> Signs you out of every site and removes what sites stored, your history
> and recent searches, Continue Watching, Recently Closed, Website
> Settings, and the languages and speeds the player remembered. Open tabs,
> bookmarks, Save for Later, settings, userscripts and extensions stay.
> Other profiles are not changed.

The status line says "History and website data cleared." The identifiers
are `settings.clearAll.destructive` and
`settings.clearAllConfirm.destructive`.

Checking privacy.md's table against the code found four gaps, now filled:
the cookies, the Keychain copy of the cookies and the site icons did not
name this button, though it clears them; the player's remembered
languages and per-site speeds had no row; and This Site's list lacked six
choices that Clear History removes. Seen in the simulator (tvOS 27.2,
English): the button and the question fit, the question on eight lines.
