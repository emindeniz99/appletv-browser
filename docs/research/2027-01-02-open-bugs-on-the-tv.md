# The last open bugs, measured on the Apple TV

2027-01-02. Scripts that settled the bugs still open that day, on an Apple TV 4K
(2nd generation) with tvOS 27.3.1. The results are in the bugs' own notes; this
page says which script made which.

| Bug | Result | Script |
| --- | --- | --- |
| [Source B stops after a seek](../bugs/2026-12-05-film-source-stalls-after-seek.md) | closed: that stream is gone | none, read again |
| [Source A stays at 00:00](../bugs/2026-11-08-source-a-stuck-at-zero.md) | closed: it plays | `film-source.mts` |
| [A page's process keeps ending](../bugs/2026-11-07-page-process-keeps-ending.md) | closed: the page's own memory, and it comes back | `long-visit.mts`, `footprints.py`, `endings.py` |
| [Old audio after a profile switch](../bugs/2026-12-01-profile-switch-old-audio.md) | fixed, now seen on the TV | `profile-switch.mts` |
| [No card in Control Center](../bugs/2026-11-08-control-center-no-audio.md) | closed: a bare app gets none either | `bare-player/`, `control-center.mts` |

All are in [`2027-01-02-open-bugs-on-the-tv/`](2027-01-02-open-bugs-on-the-tv/).
Each says at its top how to run it. `session.mts` holds what they share: start only
on a TV nobody uses, work in a profile of their own that stays out of iCloud, put
the owner's back, delete their own, and leave the TV asleep.

## Learned on the way

- **The TV's volume says nothing about silence.** It read 0 over Companion while
  a tone was heard, probably because the sound goes to an AirPlay output. Two switches
  of the profile check had played it without the mute. The scripts now mute, or
  play a track nobody can hear
  ([`testing.md`](../testing.md#silent-by-default)).
- **Instruments leaves memory behind on the TV**
  ([`testing.md`](../testing.md#the-memory-of-a-page-on-the-tv)).
- **Where tvOS ends an ordinary page** is about 850 MB, not the 1,041 to 1,290 MB
  of our own test page
  ([`2027-01-01-fewer-pixels.md`](2027-01-01-fewer-pixels.md#on-the-tv)).
- **`-WBTestSwitchLink` opens its link at every switch,** also at the one back. Read
  the first profile's tabs after a new launch without it, or the link seems to
  have stayed there.
