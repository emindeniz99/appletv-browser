# C62: set the PIN while adding a profile

Area: Profiles. From the new-user walkthrough
([`research/2026-12-17-new-user-walkthrough.md`](../../research/2026-12-17-new-user-walkthrough.md),
finding 10); no row in the comparison's candidates table.

Done on 2026-12-17: Add Profile has Edit Profile's lock rows, and the lock
is written the moment the profile is added (`1c44e8a1`,
[`2026-12-17-pin-in-add-profile.md`](../done/2026-12-17-pin-in-add-profile.md)).
Layout A below.

**What tripped.** Add Profile asks for a name, a picture and a colour,
and has no PIN. To give the new profile a PIN you add it, find it in the
Profiles list, open it again and choose Set PIN: about six presses more
than a form with a PIN row. The first walkthrough (2026-12-16) found the
same and judged it a short look; it is filed here so the owner can
decide.

**Option.** Set PIN and Set Pattern rows on Add Profile, above the Add
Profile button, with the same pads the profile page uses.

Effort XS to S. Risk low.

## Two layouts

Compared on 2026-12-17 against tvOS's own Settings, DESIGN.md (Panels and
Settings, Profiles, Focus) and the way the app stores a lock.

| | A: lock rows in the form | B: a step after Add Profile |
| --- | --- | --- |
| What you see | Name, Picture, then Edit Profile's lock rows (Set PIN, Set Pattern) with their footer, then Add Profile | Name, Picture, Add Profile, then a question: Set PIN, Set Pattern or Not Now |
| Presses for a PIN | Down to Set PIN, the pad twice, Down to Add Profile | Add Profile, a choice, the pad twice |
| Presses without a PIN | as today | one more on every add (Not Now) |
| tvOS | Settings > General > Restrictions sets its passcode from a row of the list, on a pad of its own | the pad comes after the form, not from the row where you turn the lock on |
| DESIGN.md | a list panel of system rows, the same rows and footer as Edit Profile | a dialog no other page has |
| The lock and the profile | the add and the Keychain write run in one turn, so the profile is never listed without its lock | the profile exists without its lock until the step ends; an iCloud sync in that window copies its name and picture, then removes them ("it has a PIN now") |
| Code | the pad hands its new lock back instead of writing it (`keep`), and the add writes it (`NewProfileLock`) | no change to the pad; the page waits for the step before it closes |

**Chosen: A.** You pay nothing for it when you want no lock, the rows look
and work like Edit Profile's, and the new profile never exists without the
lock you chose. B is the runner-up: it needs no change to the pad.

On Add Profile the lock waits for the profile, so its rows act on what you
chose, not on a Keychain item. Change PIN and Use a Pattern Instead set a
new lock and ask for no old one; Remove PIN forgets it without a pad. The
pad turns the two entries into the salted hash at once (`PINRecord`), so
the digits never wait for the add. If the Keychain refuses the lock after
the add, an alert says the profile was added without it.
