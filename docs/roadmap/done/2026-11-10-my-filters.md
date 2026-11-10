# My Filters, and lists added by address

Asked for by the owner on 2026-11-10 (ROADMAP step 11, item 2); branch
`feat/my-filters`. Described in [`engine.md`](../../engine.md#my-filters)
(and [Lists added by address](../../engine.md#lists-added-by-address)),
[`remote.md`](../../remote.md#my-filters-on-the-phone) and
[`storage.md`](../../storage.md#userdefaults-budget).

- My Filters, per profile: the owner's rules in the lists' syntax,
  comments and blank lines kept, with one switch. They convert on the TV
  with the lists' converter and advanced-rule engine into a group of their
  own, `mine`, after the lists. `MyFiltersCheck` names each line the
  converter cannot read; one such line stops the conversion and the last
  rules that converted stay in use. The text has a 32 KB share (30 KB of
  text); the defaults budget went from 400 to 436 KB for it and the lists
  added by address.
- The owner's `@@` exceptions reach the lists: WebKit applies an
  exception only to the rules before it in the same compiled list
  (measured with `scripts/blocklists/exception-scope.swift`), so they also
  go at the end of every group's JSON (`ExceptionTail`), under a compiled
  name of both digests. A change of the exceptions compiles every group
  again; a change of the other rules only `mine`.
- Lists added by address, per profile: an http or https address without
  credentials and a name, at most ten. Each is a `custom` list in a group
  of its own, fetched, refreshed by its `! Expires:`, checked and converted
  like a catalog list, never trusted.
- TV: Settings > Ad Blocking > My Filters (one row per line, Add Rule…,
  edit or delete a line with the TV keyboard, the switch, what the last
  save did) and an Added by Address section with Add a List by Address…
  and Remove List. Phone: Library > My Filters, a monospaced box with a
  line count and Save, the lists with their switches, fetch times and
  Remove, and This Site's Add Rule for This Site, which starts the box
  with `<site>##`. The text goes up in parts (`FiltersCommand`).
- Backups carry the text, its switch and the lists in the block lists'
  section, each through a save's or an add's checks; a restore converts
  the text again.

Checked: BrowserBlocking `MyFiltersTests` (conversion, the exceptions
handed out, the tail last after a list's rules, a bad rule named by its
line, every supported kind of rule passing, the owner's scriptlet
exception turning a list's scriptlet off in the engine); BrowserCore
`MyFiltersModelTests` (the budget, `mine` after every group, the tail on
every group but `mine` under new names and past the limit, address and
name checks, ten lists and the share, loading only valid lists, refresh by
`! Expires:` and HTML refused), `ProfileBackupTests` (round trip, Merge,
damaged files), `DefaultsBudgetTests`, `SettingsCatalogTests`;
BrowserRemote `FiltersCommandTests`, `PanelStringsTests`,
`RemoteLoaderTests`. `exception-scope.swift` on the Mac's WebKit: an
exception in a list of its own, in either order, unblocks nothing and
unhides nothing; after the rules in the same list it unblocks, and the
converter's site exception unhides. In the tvOS 27.2 simulator: the UI
test `FocusTransitions/testMyFiltersWithTheTVKeyboard` (a rule typed with
the TV keyboard becomes a row and is deleted again); `e2e` 93/93 and
`e2e-secure` 133/133, with `checkFilters`'s 18 checks: rules saved from
the phone hide an element and block a request, the switch turns them off
and on, a bad rule is named by its line while the old rules keep
blocking, a list added by address served by the test server is fetched
and blocks, and the owner's `@@` rules let through what that list and the
default lists (google-analytics.com) block, 18.5 s after the save while
every group compiled again. All package tests pass (`mise run test`,
1,355 tests), and `mise run rule-compare` passes: the default lists are
unchanged. An earlier `e2e-secure` run failed the secure transport's
checks while another agent's simulator app held the remote's ports; it
passed once that app was stopped.

Not checked: the conversion and compile times and memory on the TV, and
the TV keyboard and dictation with rule syntax (device checklist 50 to
52); the phone page on a real iPhone.

Questions for the owner:

- My Filters' `trusted-` scriptlets run (AdGuard trusts user rules; uBO
  asks first). A phone that can save rules could then run any of them.
- An owner's `@@` beats a list's `$important` block here, where uBO would
  keep the block; and a `#@#` exception reaches the lists' advanced rules
  but not their compiled hiding rules (`@@||site^$elemhide` does).
- The 36 KB came from raising the budget's total, not from the bookmarks.
- Hide an Element's rules would fit My Filters better; not migrated.

Commits: `68fba73` (BrowserCore and BrowserBlocking), `e8d5286` (the TV),
`730b8eb` (backup), `c6ebeb7` (the phone), `9808ea9` (e2e and the WebKit
measurement).
