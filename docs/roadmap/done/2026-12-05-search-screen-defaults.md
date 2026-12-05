# The search screen, friendlier

The owner asked on 2026-12-05 for friendlier defaults on the search screen,
and later the same evening for Safari's Recent Searches on it.

- **Suggestions on by default**, in normal and private tabs: what you type
  goes to the engine anyway when you search. Google stays the default
  engine. `SearchSuggestions.enabledByDefault` is true and the private-tab
  refusal is gone; the setting is a registered default, so a profile that
  turned it off keeps its stored `false`. Requests still carry no cookies.
  Guest gets them too, and its Settings has no switch for them.
- **Back off when the engine refuses** (`SuggestionThrottle`, tracked
  sources item 6, from TV Bro): after a 429 or 403 an engine is not asked
  for 10 minutes, and no more than 30 requests go in any minute, all
  engines together. The 220 ms pause and the 2-character minimum stay. The
  back-off is logged once, with the host and the status, never the query.
- **Two lines before anything is typed**: "Hold the Siri button to
  dictate." and, on the phone remote, "Type on your phone with the phone
  remote." when a phone is paired and the remote is on, else "To type on
  your phone, choose Pair a Phone in Settings > Phone Remote." Guest's
  Settings has no Phone Remote, so Guest without a paired phone gets only
  the first line.
- **Recent Searches**: the last five searches from a normal tab's search
  screen, newest first, a search made again moving to the top, and a Clear
  Recent Searches row (Safari's words in every language). Only words sent
  to an engine as a search are kept, never an address. Private tabs and
  Guest neither keep nor show them. They live in a new churn list next to
  history (`searches`, 2 KB), age out with Remove History Items, and go
  with Clear History, Clear History On Exit, Reset Everything and deleting
  history since a time. They travel in a backup's History section and
  never reach iCloud. A new list needs no migration.

Where the old promise that private tabs send nothing while typing was
changed: `SearchSuggestions` and its tests (rewritten for the new rule:
a private tab asks the same way, without cookies), the footer under the
toggle in Settings and the same text on the phone's Settings page
(`SettingsDescription`), `privacy.md` (the requests table, the private-tab
list and a new Search suggestions section with what Safari, Chrome and
Firefox do), `engine.md`, the README's Privacy section, and the monkey
note in `testing.md`.

**Five Recent Searches.** Apple documents no count for Safari's list, and
none was found in reviews of iOS 18.4, which added it. Five rows fit under
the keyboard beside a row of Favorites, and the owner asked for about
five. Nothing older is kept, since it would never show.

Tests: `SearchSuggestionsTests` (on by default, a stored off kept,
private tabs asking without cookies), `SearchEnginesTests`,
`SuggestionThrottleTests` (429, 403, the 10 minutes ending, other
statuses, one report per back-off, per host, the 30-a-minute cap, a log
line without the query), `RecentSearchesTests`, `RecentSearchStoreTests`
(reopening, Clear History, Clear Recent Searches, deleting since a time,
a backup), `HistoryLimitTests` (searches age out, Manually keeps them),
`ProfileBackupTests` (searches go with history; an older file leaves them
alone) and the store and iCloud suites pass. In the simulator:
`SearchScreenTests` (both phone lines and a search shown under Recent
Searches the next time). The settings text the phone shows changed, so
the full `e2e` (105 of 105) and `e2e-secure` (219 of 219) ran in the
simulator and passed; the panel itself did not change. Translations are
the agent's; Recent Searches and Clear Recent Searches are Safari's own
strings. Not on the Apple TV.

tvOS's own search field already says "Hold [microphone] to dictate in
<language>" on its right, so the dictation line repeated it. The owner
dropped it the same day (`fix/drop-dictation-line`); the phone line
stays.

Commits:

- `e33d3c5e` feat(search): turn suggestions on by default and add typing hints
- `faccf9df` feat(search): show recent searches before anything is typed
- `bfc11c83` Merge branch 'main' into feat/search-screen-defaults
- `7e16a7dc` feat(search): age recent searches out with remove history items
- `bbc6088a` refactor(search): name the store's search row apart from the screen's
- `139f4a06` test(search): check the search screen's lines and recent searches
