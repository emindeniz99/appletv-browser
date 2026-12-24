# A deleted profile's folder comes back on a busy device

Status: fixed (d161bb0a)

Found on 2026-12-24 by the full check before 0.9.1:
`SwitchCommandTests/testAProfileBeingDeletedForGoodDoesNotOpen` found the
folder of a profile deleted seconds before. In 0.9.0 and before.

## What went wrong

A profile was deleted for good, and its folder under `Caches/Profiles` was
there again with one thing in it: the database of WebKit's tracking prevention,
`WebKit/ResourceLoadStatistics/observations.db`, about 430 KB. The app had
taken the profile off `profiles.pendingDelete` with its last file, so the next
launch left the folder too. Nothing would ever have removed it.

The profile itself was gone: in no list, not to be opened, its cookies,
history, tabs and settings deleted. The name of the site the test had visited
was not in the files that came back, and they had the same size each time, as
a database made anew would. The site was a local address, though, so this does
not prove that no name can be in them.

## Cause

To delete a profile the app makes a store on its folders, has WebKit remove the
data and deletes the folders when WebKit says it is done. It asked for
`allWebsiteDataTypes`, WebKit's public types. Tracking prevention's records are
a private type, which Clear Cookies & Website Data and Clear Site Data already
asked for and this did not.

What follows fits the runs but was not seen in WebKit itself: its network
process opens that database on a queue of its own. Without the type, WebKit's
answer does not wait for that queue. On a busy device the folders went first,
and the database was then made in them again.

## Fix

- Deleting a profile asks for the private types as well (`everyType` in
  `WebsiteData`), so WebKit's answer comes after its work on that database.
- The profile stays on `profiles.pendingDelete` until the next launch, even
  when its files went at once. That launch deletes whatever WebKit wrote later,
  before any store is made.

A folder that came back under an earlier build stays: that build took the
profile off the list, and the app does not delete a folder just because no list
names it. A damaged list would then cost every profile its data.

## Measured

The test repeated in the tvOS 27.2 simulator (Release), with eight busy loops
beside it on the Mac:

| | Folder came back |
|---|---|
| before, no extra load | 0 of 6 |
| before, under load | 7 of 16 |
| WebKit asked for every type, under load | 0 of 20 |

The 20 runs had the first part of the fix only. Not tried on the Apple TV.

## Tests

- `SwitchCommandTests/testAProfileBeingDeletedForGoodDoesNotOpen` looks for the
  folder. On a quiet Mac it passes without the fix too; repeat it under load.
- `ProfilesTests` ("Deleting a profile closes its web views and its store
  before any folder goes"): the profile is still marked for the next launch
  after its files went.
