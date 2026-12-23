# What an extension stores in a private tab reaches its other scripts

Status: fixed (2b6fa531)

Found by the review of 2026-12-23 (L6). In 0.9.0 and before.

An extension that is on in private tabs keeps what a private tab stores apart, in
memory, until the last private tab closes (`ExtensionMemory`). Its
`storage.onChanged` event did not: it carried the new value to the background
page and to the extension's scripts in every normal tab. They live on after the
private tabs and may store it.

## The other broadcasts

- **Userscripts' value listeners** had the rule, with a hole. Changes set in one
  turn of the main queue go out together, and they were collected by script
  alone. When a normal and a private tab set a value in the same turn, both went
  out as a change of whichever came first, so a private tab's value could reach
  normal tabs.
- `GM_getTabs` lists only tabs of the same kind. Tab and navigation events of a
  private tab go only to extensions that are on in private tabs. A message or a
  port goes where the script sends it; [`privacy.md`](../privacy.md) says that the
  background may keep what a private tab's message told it. These are unchanged.

## Fix

- `ExtensionMemory.heard`: a private tab's change is told to private tabs only. A
  normal change goes everywhere, except to a private tab about a key that private
  tabs wrote over: it goes on reading its own value.
- `ScriptValueChanges` keeps each tab's changes apart and says which tabs hear of
  them.

Tests: `ExtensionMemoryTests`, `ScriptValueChangesTests`;
`ProfileTests/testWhatAnExtensionStoresInAPrivateTabStaysThere` with the WB Store
Extension of the test server.
