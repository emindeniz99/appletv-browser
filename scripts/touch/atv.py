"""Touch-surface swipes and clicks on a paired Apple TV, through pyatv (Companion protocol).

XCUIRemote (BrowserUITests) presses buttons but cannot touch the Siri Remote's surface, so
pointer moves and swipe scrubbing go through this. See docs/testing.md for the setup.

    atv.py pair                                   pair once; type the PIN the TV shows
    atv.py swipe X1 Y1 X2 Y2 MS                   swipe, 0-1000 coordinates, MS milliseconds
    atv.py click                                  click the touch surface
    atv.py steps "swipe:450:500:540:500:300,wait:0.5,click"
    atv.py steps "key:play_pause,wait:1,key:down,key:select:hold"
    atv.py steps "key:play_pause:hold"            hold Play/Pause for a second (plays a page's video)
    atv.py steps "click,wait:1,text:hello"        type into the text field the keyboard shows

Environment:
    WB_ATV_IP        the Apple TV's LAN address (required)
    WB_ATV_CREDS     pairing file; default ~/.config/wb-browser/pyatv.conf. It holds the
                     long-term private key in plain text: keep it out of every repo.
    WB_ATV_PIN_FILE  optional: wait for the PIN in this file instead of reading stdin
                     (for an agent that reads the PIN off a screenshot)

Never turn on pyatv's DEBUG logging: it writes the keys and the PIN to the log.
"""

import asyncio
import os
import sys
import time

import pyatv
from pyatv.const import InputAction, Protocol
from pyatv.protocols.companion.api import HidCommand
from pyatv.storage.file_storage import FileStorage

IP = os.environ.get("WB_ATV_IP") or sys.exit("Set WB_ATV_IP to the Apple TV's address")
CREDS = os.environ.get("WB_ATV_CREDS", os.path.expanduser("~/.config/wb-browser/pyatv.conf"))
PIN_FILE = os.environ.get("WB_ATV_PIN_FILE")
KEYS = {"up", "down", "left", "right", "select", "menu", "home", "play_pause"}


async def find(loop, storage):
    found = await pyatv.scan(loop, hosts=[IP], protocol=Protocol.Companion, storage=storage, timeout=5)
    if not found:
        sys.exit(f"No Apple TV answered at {IP}")
    return found[0]


async def read_pin():
    if not PIN_FILE:
        return int(input("PIN shown on the TV: "))
    print(f"Waiting for the PIN in {PIN_FILE}", flush=True)
    deadline = time.time() + 120
    while not os.path.exists(PIN_FILE):
        if time.time() > deadline:
            sys.exit("No PIN within 2 minutes")
        await asyncio.sleep(0.5)
    with open(PIN_FILE) as f:
        pin = int(f.read().strip())
    os.remove(PIN_FILE)
    return pin


async def pair(loop, storage):
    # pyatv does not check the TV's proof while pairing (later connects do), so pair only on
    # a network you trust.
    handler = await pyatv.pair(await find(loop, storage), Protocol.Companion, loop, storage=storage, name="WB QA")
    await handler.begin()
    handler.pin(await read_pin())
    await handler.finish()
    await handler.close()
    await storage.save()
    print("paired" if handler.has_paired else "pairing failed")


async def run(loop, storage, steps):
    atv = await pyatv.connect(await find(loop, storage), loop, storage=storage)
    try:
        for step in steps:
            name, *args = step.split(":")
            if name == "swipe":
                x1, y1, x2, y2, ms = (int(a) for a in args)
                await atv.touch.swipe(x1, y1, x2, y2, ms)
            elif name == "click":
                await atv.touch.click(InputAction.SingleTap)
            elif name == "key":
                # A button press like the physical remote's, with no Automation Mode:
                # up, down, left, right, select, menu (Back), home, play_pause.
                key = args[0]
                if key not in KEYS:
                    sys.exit(f"Unknown key: {key}")
                press = getattr(atv.remote_control, key)
                hold = len(args) > 1 and args[1] == "hold"
                if key == "play_pause" and hold:
                    # pyatv's public API has no hold for Play/Pause; the Companion remote's own
                    # button press holds it down for a second, as for the other buttons.
                    companion = atv.remote_control.main_instance
                    await companion._press_button(HidCommand.PlayPause, InputAction.Hold)
                elif key == "play_pause":
                    await press()
                else:
                    await press(action=InputAction.Hold if hold else InputAction.SingleTap)
            elif name == "text":
                # Replaces the text of the focused text field (the system keyboard must show).
                await atv.keyboard.text_set(step.split(":", 1)[1])
            elif name == "wait":
                await asyncio.sleep(float(args[0]))
            else:
                sys.exit(f"Unknown step: {step}")
            await asyncio.sleep(0.2)
    finally:
        await asyncio.gather(*atv.close())


async def main():
    os.umask(0o077)
    os.makedirs(os.path.dirname(CREDS), exist_ok=True)
    loop = asyncio.get_running_loop()
    storage = FileStorage(CREDS, loop)
    await storage.load()
    command, rest = sys.argv[1], sys.argv[2:]
    if command == "pair":
        await pair(loop, storage)
    elif command == "swipe":
        await run(loop, storage, ["swipe:" + ":".join(rest)])
    elif command == "click":
        await run(loop, storage, ["click"])
    elif command == "steps":
        await run(loop, storage, rest[0].split(","))
    else:
        sys.exit(__doc__)


asyncio.run(main())
