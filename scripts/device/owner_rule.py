"""The rule behind scripts/device/owner-hold.py: has the owner left the Apple TV?

Standard library only, so the tests run on any Python (mise run test:scripts). owner-hold.py
feeds it the TV's attention state; nothing here talks to the TV or to devlock.

The owner's rule (2026-11-08): while the owner holds the TV, an agent may take it over once the
owner has done nothing on it for 3 minutes. A paused video left on screen counts as away.

The signal is the attention state tvOS reports over the Companion protocol: Awake, Screensaver
or Asleep (docs/testing.md, "Sharing the TV with the owner"). tvOS starts the screen saver only
after its inactivity delay, and not while a video plays, so:

- Awake: the owner may be doing something now. A playing video keeps the TV awake.
- The screen saver starting: no input for at least SCREENSAVER_DELAY before that moment. A
  paused video, or a page left alone, ends here like any other still screen.
- Asleep: the TV went to sleep; from awake that is someone pressing sleep, so it counts as
  activity at that moment.
"""

from dataclasses import dataclass

ASLEEP, SCREENSAVER, AWAKE = "Asleep", "Screensaver", "Awake"

# The shortest screen saver delay tvOS offers (Settings > General > Screen Saver > Start After)
# is 2 minutes, and the owner's TV uses it: the screen saver started 2 min 5 s after the app
# woke the TV (2026-11-08). Whatever the setting, the screen saver starting proves at least
# this long without input.
SCREENSAVER_DELAY = 120

# The owner's quiet window.
AWAY_AFTER = 180

# A record older than this means the watcher lost the TV; nobody may claim on old news.
STALE_AFTER = 60


@dataclass
class Verdict:
    away: bool
    reason: str


def observe(record: dict, now: float, state: str) -> dict:
    """The record after seeing `state` at `now`. A record holds the last state seen, when it
    was seen (`seen`) and the latest time the owner may have done something (`last_active`)."""
    before = record.get("state")
    last_active = record.get("last_active")
    if state == AWAKE:
        last_active = now
    elif state == SCREENSAVER and before != SCREENSAVER:
        # Also on the first look: a screen saver on now proves the delay without input.
        last_active = now - SCREENSAVER_DELAY
    elif state == ASLEEP and (before == AWAKE or last_active is None):
        # Put to sleep from awake, or found asleep with no history: count it as activity now.
        last_active = now
    elif state not in (ASLEEP, SCREENSAVER):
        # An unknown state: assume the owner is there.
        last_active = now
    return {"state": state, "seen": now, "last_active": last_active}


def verdict(record: dict, now: float, away_after: float = AWAY_AFTER) -> Verdict:
    """May an agent take the TV from the owner now?"""
    seen = record.get("seen")
    if seen is None:
        return Verdict(False, "owner hold has no reading from the TV yet")
    if now - seen > STALE_AFTER:
        return Verdict(False, f"owner hold has had no reading from the TV for {now - seen:.0f} s")
    if record.get("state") == AWAKE:
        return Verdict(False, "owner active 0 s ago (the TV is awake)")
    quiet = now - record["last_active"]
    if quiet < away_after:
        return Verdict(False, f"owner active {quiet:.0f} s ago")
    return Verdict(True, f"owner away: no activity for {quiet:.0f} s ({record['state'].lower()})")
