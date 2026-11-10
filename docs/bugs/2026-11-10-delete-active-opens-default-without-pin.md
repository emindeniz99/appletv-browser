# Deleting the open profile opens the default profile without its PIN

Status: fixed (1aa0719)

Found while building Profiles on the phone (2026-11-10), from the code.
`ProfileActions.delete` left the profile being deleted for the default one
first, with `ProfileSwitch.open(default)`, which showed the default
profile's pages at once: it asked for no PIN, where the picker asks for
one. So a person in a profile without a PIN, or one who knew its PIN, who
deleted that profile from Settings > Profiles landed in the default
profile even when the default profile had a PIN. The phone's Delete went
the same way: it asked for the deleted profile's PIN, not the default
profile's. The phone's own sessions locked again after the switch; the TV
did not.

**Reproduced** by `ProfileTests.testDeletingTheOpenProfileAsksForTheDefaultPIN`
in the tvOS 27.2 simulator with the fix taken out: after Delete, focus was
on the default profile's start page ("Focus is wrong on the locked picker,
on the default profile's card: start.search holds it").

**Fix.** `ProfileSwitch.open` and `show` take whether the profile opens
locked, and every caller says so. `ProfileOpening` in BrowserCore decides
it: a profile the app opens without anyone choosing it opens behind the
locked picker, its own card focused, when it has a PIN nobody typed. The
picker is presented as the new browser becomes the window's root, before
its first frame, and the phone remote sees the profile as locked from its
first state. The callers:

- Deleting the open profile (TV or phone): the default profile, locked
  when it has a PIN (`ProfileOpening.afterDeleting`).
- A restore or copy into the open profile (`ProfileSwitch.reopen`): it
  stays unlocked, as it was; a profile that locked meanwhile (Lock After
  while the write ran) opens locked again, since the picker went with the
  old browser.
- The picker's cards, at launch and over a page, and a switch from the
  phone: the PIN was typed on the picker or the TV's pad, or the profile
  has none.
- A launch's `.open`: only a profile without a PIN, or the one a test
  launch names (`ProfileLaunch`).

A profile without a PIN still opens in one step. The Remote Controls Guide
waits for a later launch when the profile opens locked.

Tests: `ProfileOpeningTests`, the UI test above (passes with the fix), and
in `e2e-secure.mts` "the phone deletes the open profile, and the default
one with a PIN locks the phone" and "the TV shows the locked picker on the
default profile's card, and the phone none of its pages". `-WBProfilePIN`
now works for the default profile too, which these tests need.
