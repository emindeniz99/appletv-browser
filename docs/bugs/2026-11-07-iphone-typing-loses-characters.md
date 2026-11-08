# Typing from the iPhone keyboard loses characters

Status: fixed (98c3fa4)

**Reopened 2026-11-07 evening, then found to be the wrong build.** The
owner saw the text jump back again, and a passive recorder (`atv.py`
`listen:` step) showed the TV sending each key's text back twice, the
second copy up to 0.9 s late, while Apple's Search app on the same TV sent
none. That build was G's branch at `03da5f5`, installed at 18:39, which did
not contain `98c3fa4` (committed 18:40): the check that said it did looked
at the branch as it was later. On a build from main with `98c3fa4`
(19:17), three search sessions typed from the iPhone got no text back from
the TV at all, like Apple's app. The owner confirmed on that build that typing
from the iPhone works (2026-11-07).


Typing into the search screen from the iPhone's Apple TV keyboard lost
characters at normal speed. The cursor jumped back and forth, and on the
phone, text just typed disappeared and came back. Slow typing worked. The
phone remote's panel was not involved.

- Cause: SwiftUI's `.searchable` set the search bar's text from its
  binding on every update, and the binding lagged the field, so it wrote
  an older string and then the newer one. The iPhone keyboard edits the
  field through a remote text session, and every write sent the field's
  text back to the phone: about two updates per key, some of them older
  than what the phone already showed.
- Evidence: in the simulator, a breakpoint on `-[UISearchBar setText:]`
  logged 20 writes while 85 characters went in
  (`scripts/typing/field-writes.sh`). On the Apple TV, 207 keys sent like
  the iPhone keyboard at 30 ms each made the TV send 279 updates back, 7
  of them to an older text (`scripts/touch/atv.py`, `keys:` step).
- Fix: the search screen uses UIKit's `UISearchController`, and the text
  flows one way, from the field to the results; nothing writes the field
  while you type (`98c3fa4`). After it: no writes in the simulator, no
  updates at all on the TV, and all 207 characters landed.
- The page text prompt (`PageEntryViewController`) never had this: the
  system keyboard edits its own field and the app writes nothing until
  Done (checked with the same breakpoint).
- Find on Page's field and Settings' Home Page field were checked the same
  way (2026-11-07, simulator, the same breakpoints driven by
  `RemotePresses`): each got one write, SwiftUI setting the new field up
  before the keyboard opened, and none while the text went in. The Home
  Page text landed whole. Nothing to fix there.
