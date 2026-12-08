# Date, time and some editable fields cannot be filled

Status: fixed (2cd64f1e)

Found in the Webby audit
([`research/2026-12-07-webby-audit-core.md`](../research/2026-12-07-webby-audit-core.md),
finding 6). Seen in a tvOS 27.2 simulator.

## What happens

A click on a date or time field, or on an element marked `contenteditable`
with no value, opens no prompt. The page gets the mouse events and nothing
else, and the remote has no keyboard for the page, so you cannot fill the
field.

In the simulator, `/form` from
[`core_probe_pages.py`](../research/2026-12-07-webby-audit/core_probe_pages.py):
a click on its plain text field opened the prompt (`PageEntryViewController`).
Clicks on `<input type=date>` and on `<div contenteditable>` reached the page,
whose log shows `date-click` and `ce-click`, and opened nothing.

## Cause

The click script picks the fields that get the prompt
(`PageScripts.swift:1181-1182`, from Webby). Its type list is `text`,
`search`, `email`, `url`, `tel`, `password`, `number` and none, so `date`,
`time`, `datetime-local`, `month` and `week` fall through to a plain click.
Its selector `[contenteditable=true]` matches only the value `true`, so
`contenteditable` with no value and `plaintext-only` are missed.

## Fix

Give date and time inputs a prompt that writes a value in the input's format
(or a picker), and find editable elements with `isContentEditable` on the
clicked element's ancestors. Add both to a test page next to the plain field.

## Reproduced

On 2026-12-08 in the tvOS 27.2 simulator, with the app built from main
(`c804d1a7`): `PageFieldTests` opens `/fields?only=date` and
`/fields?only=editable` (test page 10f), where the field sits under the
pointer, and presses Select. Both failed with "opened no prompt"; the page
reported only `click`.

## Fix

### Editable elements

The click script asks the clicked element's `isContentEditable` and fills
the outermost editable ancestor, so `contenteditable` with no value,
`plaintext-only`, and a click on an element inside an editable one all open
the prompt. The selectors the hover test, smart focus and Let Clicks Through
use take `PageFunctions.editableSelector`,
`[contenteditable]:not([contenteditable=false i])`: any value but `false`,
so an island marked `false` inside an editor is no field of its own. Smart
focus counts an element as a field when it `isContentEditable`.

### Date and time fields

What tvOS offers, from the tvOS 27.2 SDK: `UIDatePicker` and `UIPickerView`
are `API_UNAVAILABLE(tvos)`, SwiftUI's `DatePicker` is
`@available(tvOS, unavailable)`, and WebKit shows no picker for a page on
tvOS. SwiftUI's `Picker` is there, as a list.

Compared, for the Siri Remote:

- **A picker of our own** (a list `Picker` or a stepper per part): no
  format to get wrong, but a date far from the start costs a press per day
  or per year, a time a press per minute, and it is new UI for five input
  types.
- **The text prompt with a checked format (chosen):** the prompt the other
  fields use, with the number keyboard. Its placeholder is an example in
  the field's form, with the day above 12 so the order is plain
  (`2027-03-25`, `14:30`, `2027-03-25 14:30`, `2027-03`, `2027-W12`). It
  takes the digits in that order with any separators (`2027 3 5`), so no
  dash has to be found on the keyboard, and the phone's typing, the
  iPhone keyboard and dictation work as in any field. A value the field
  would drop keeps the prompt open with "Type it in this form:" and the
  example (`DateFieldText` in BrowserCore, tested in `DateFieldTextTests`).

The value goes in through the `value` setter with `input` and `change`, as
for a text field. Afterwards `PageFieldTests` passes: a date typed as
`2027 3 5` reaches the page as `2027-03-05`, `25.03.2027` keeps the prompt
open and the field unchanged, a week typed `2026 w 53` arrives as
`2026-W53`, and the three editable kinds take typed text.

### The class

`mise run lint:editable` (`scripts/lint/editable-fields.py`, tested in
`scripts/lint/test_editable_fields.py`) fails on a script in the app or the
packages that finds editable elements by `contenteditable` being `true`, or
by a bare `[contenteditable]` with no `false` exclusion after it. Run before
the fix, it found the click script's selector and the hover test's; the two
selectors in BrowserCore and smart focus's attribute check were changed with
them. Run on the first version of the fix, which widened the three selectors
to a bare `[contenteditable]`, it found all three. `LinkTargetsScriptTests`
lists an editor with an island marked `False` and a lone `false` element:
neither is a target.
