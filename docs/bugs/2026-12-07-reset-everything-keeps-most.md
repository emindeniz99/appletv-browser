# Reset Everything keeps the settings and most of the profile

Status: open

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

Read only.

## Fix

The owner chooses: rename the button (for example "Clear History and
Website Data") and say in the alert what stays, or make it reset the
profile's settings and lists as its name says.
