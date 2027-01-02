"""The key step of atv.py: its grammar, the press and the timed hold, kept apart from it so they are tested
without pyatv or a TV (mise run test:scripts).

    key:<button>             one press
    key:<button>:hold        held for 1 s, through pyatv's own hold
    key:<button>:hold:<s>    held for <s> seconds, 0.1 to 10 (device checklist item 89 holds 3 s)

pyatv 0.18.0 has no timed hold in its public interface: `RemoteControl.select(InputAction.Hold)`
and the other buttons hold for the fixed second of the Companion remote's `_press_button`
(`delay=1`). A timed hold sends that method's two HID commands itself, the button down and,
after the wait, up, through `CompanionAPI.hid_command`. That method has no underscore but is
not in pyatv's documented interface either, so check it again after a pyatv upgrade.

A press sends them itself too. pyatv's own waits for the TV's answer to "down" before it sends
"up", so a slow moment of the network became a longer press: 0.42 s on 2027-01-02, which opened
a row's held menu where the script meant Select.
"""

import asyncio
import math

# Each button atv.py presses: the name of its pyatv `HidCommand` over Companion.
KEYS = {
    "up": "Up",
    "down": "Down",
    "left": "Left",
    "right": "Right",
    "select": "Select",
    "menu": "Menu",
    "home": "Home",
    "play_pause": "PlayPause",
}

# The longest hold the TV needs is a few seconds (2x playback, scanning); a typo such as 30 for
# 3.0 should not keep a button down on a TV someone else may be about to use.
HOLD_MIN_S = 0.1
HOLD_MAX_S = 10.0

# What `parse_key` returns for `key:<button>:hold`: pyatv's own one-second hold.
PYATV_HOLD = "pyatv"


def parse_key(args):
    """The button and the hold of a key step's arguments (the parts after `key:`).

    The hold is None for a press, PYATV_HOLD for `:hold`, or the seconds of `:hold:<s>`.
    Raises ValueError, with a message for the person who wrote the step, on anything else."""
    if not args or args[0] not in KEYS:
        name = args[0] if args else ""
        raise ValueError(f"Unknown key: {name!r}; one of {', '.join(KEYS)}")
    key, rest = args[0], args[1:]
    if not rest:
        return key, None
    if rest[0] != "hold" or len(rest) > 2:
        raise ValueError(f"key:{':'.join(args)}: after the key, only :hold or :hold:<seconds>")
    if len(rest) == 1:
        return key, PYATV_HOLD
    try:
        seconds = float(rest[1])
    except ValueError:
        seconds = math.nan
    if not HOLD_MIN_S <= seconds <= HOLD_MAX_S:
        raise ValueError(
            f"key:{':'.join(args)}: hold for {HOLD_MIN_S:g} to {HOLD_MAX_S:g} seconds, such as :hold:3"
        )
    return key, seconds


async def press_key(api, command):
    """Presses a button once (`api` and `command` as in `hold_key`): down and up leave together, in
    this order, so how long the TV takes to answer is no part of the press."""
    await asyncio.gather(api.hid_command(True, command), api.hid_command(False, command))


async def hold_key(api, command, seconds, sleep=asyncio.sleep):
    """Holds a button down for `seconds`: `api` is the Companion API (`hid_command(down,
    command)`), `command` its HidCommand. The button goes up even when the wait is cut short,
    so an interrupted run does not leave it held on the TV."""
    await api.hid_command(True, command)
    try:
        await sleep(seconds)
    finally:
        await api.hid_command(False, command)
