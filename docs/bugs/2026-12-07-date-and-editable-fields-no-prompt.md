# Date, time and some editable fields cannot be filled

Status: open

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
