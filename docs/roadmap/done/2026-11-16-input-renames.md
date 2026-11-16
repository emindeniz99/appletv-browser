# The old input modes' names (6i, second half)

ROADMAP 6i, second half, on 2026-11-16, branch `refactor/input-renames`:
items 8 to 10 of the survey,
[`design/2026-11-15-old-input-modes.md`](../../design/2026-11-15-old-input-modes.md),
left over when the old input modes went
([first half](2026-11-15-old-input-modes-removed.md)). Names only; nothing
the viewer sees changes.

| Old | New |
| --- | --- |
| `InputMode.cursor` | `InputMode.normal` |
| agent access `mode cursor` | `mode normal` |
| `isLinkMode`, `applyLinkMode` | `isSmartFocus`, `applySmartFocus` |
| `ArrowPress.action(…, linkMode:)` | `smartFocus:` |
| UI test class `LinkModeTests` | `SmartFocusTests` |
| "link mode" in comments, the `/links` page's title, living docs | "smart focus" |
| `SitePointerMode` | `PointerMode` |
| `TouchSurface` (`links`, `movePointer`, `clicksOnly`) | gone: the profile's setting is a `PointerMode` |
| `settings.touchSurface` = `links`, `movePointer`, `clicksOnly` | `settings.pointerMode` = `smartFocus`, `pointer`, `clicksOnly` |
| settings catalog id `touchSurface` | `pointerMode` |
| a site's Pointer stored as `"cursor"` (`"p"`) | `"pointer"` |
| phone wire value `cursor` (This Site > Pointer Mode) | `pointer` |
| panel string key `cursor` | `pointerChoice` |
| UI-test launch argument `-settings.touchSurface movePointer` / `links` | `-settings.pointerMode pointer` / `smartFocus` |

`LinkNavigation`, the link ring and their helpers keep their names: they
are the links the highlight moves between. Records of past work (done,
bugs, research, design) keep the names they were written with; the one
open bug's test reference points at `SmartFocusTests`.

- **Stored values: migrated in the suites.** Storage format 2 to 3,
  `StoreStep.pointerModeRenamed`: each profile's keep suite moves
  `settings.touchSurface` to `settings.pointerMode` with the new values,
  and renames `"cursor"` to `"pointer"` in the sealed site list. It is a
  rename, so dropping would only have put the owner's choices back to the
  defaults. Backup files and iCloud values are not stepped and stay at
  version 1: a JSON step would make older builds refuse every newer backup
  and stop syncing, for one setting. From them the old key is ignored and a
  site's `"cursor"` reads as Default
  ([`storage.md`](../../storage.md#migrations)).
- **Found on the way:** the phone panel looks up a value's word under the
  value's own name, and `pointer` is also This Site's setting, so the
  choice list and the Library's Websites would have said "Pointer Mode"
  for the value. The value now has its own word (`pointerChoice`), and
  `PanelStringsTests.valuesDoNotBorrowASettingsWord` fails for any value
  that shares a setting's name without one.
- **Migration tests** count from `StoreFormat.app.current`, so the next
  step does not have to renumber them; the template starts from 3.

Commits: `3418659e` (InputMode), `32961f47` (smart focus), `e4e6fd0e`
(`PointerMode`), `d141213a` (the stored names and the step).

Checked in the tvOS 27.2 simulator: `mise run lint`; `mise run test:only`
over the input, settings, backup, migration and phone suites (181 tests in
21 suites and 33 + 18 in the remote and store targets); `ui:only`
SmartFocusTests (22) and FocusTransitions (70: 66 in one run that hit its
2,700 s timeout on a busy machine, the 4 it had not reached run again
alone), all passing; `mise run e2e:quick`, 62 and 71 checks, all passing;
a Debug simulator build. Not tried on the TV, so the step has not run on
the owner's data.
