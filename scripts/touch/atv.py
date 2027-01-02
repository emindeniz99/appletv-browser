# /// script
# requires-python = ">=3.14,<3.15"   # 3.15 unchecked: miniaudio 1.71 had no wheel for it
# dependencies = [
#   "pyatv==0.18.0",
#   # pyatv 0.18.0 passes the private key to SRPClientSession positionally (auth/hap_srp.py,
#   # step1); srptools 2.0.0 made it keyword-only, so pairing raises TypeError (pyatv #2934).
#   "srptools<2",
# ]
#
# [tool.uv]
# exclude-newer = "7 days"
# no-build = true
# ///
"""Touch-surface swipes and clicks on a paired Apple TV, through pyatv (Companion protocol).

XCUIRemote (BrowserUITests) presses buttons but cannot touch the Siri Remote's surface, so
pointer moves and swipe scrubbing go through this. See docs/testing.md for the setup.

    atv.py pair                                   pair once; type the PIN the TV shows
    atv.py swipe X1 Y1 X2 Y2 MS                   swipe, 0-1000 coordinates, MS milliseconds
    atv.py click                                  click the touch surface
    atv.py steps "tap"                            touch the centre and lift, no click (Tap to Click)
    atv.py steps "tap:500:500:400"                a touch at X Y held MS milliseconds (default 80)
    atv.py steps "swipe:450:500:540:500:300,wait:0.5,click"
    atv.py steps "key:play_pause,wait:1,key:down,key:select:hold"
    atv.py steps "key:play_pause:hold"            hold Play/Pause for a second (plays a page's video)
    atv.py steps "key:select:hold:3"              hold Select for 3 seconds (0.1 to 10)
    atv.py steps "click,wait:1,text:hello"        type into the text field the keyboard shows
    atv.py steps "sleep"                          put the TV to sleep; exit 1 unless it says Asleep
    atv.py steps "wake"                           wake it; exit 1 unless it says Awake
    atv.py steps "state"                          print Awake, Screensaver or Asleep; changes nothing
    atv.py steps "listen:30"                     print what the TV tells keyboards about the field
                                                  for 30 s, while someone types from the iPhone
    atv.py steps "keys:merhaba dünya,expect:merhaba dünya"
                                                  type key by key as the iPhone's keyboard does, then
                                                  check the field holds exactly that; exit 1 if not, or
                                                  if the field went back to an older text meanwhile

Environment:
    WB_ATV_IP        the Apple TV's LAN address (required)
    WB_ATV_CREDS     pairing file; default ~/.config/wb-browser/pyatv.conf. It holds the
                     long-term private key in plain text: keep it out of every repo.
    WB_ATV_PIN_FILE  optional: wait for the PIN in this file instead of reading stdin
                     (for an agent that reads the PIN off a screenshot)
    WB_TYPE_MS       milliseconds between keys for keys: (default 90, about 11 a second)

Never turn on pyatv's DEBUG logging: it writes the keys and the PIN to the log.
"""

import asyncio
import os
import sys
import time

import pyatv
from pyatv.const import InputAction, Protocol, TouchAction
from pyatv.exceptions import ConnectionFailedError, ConnectionLostError, ProtocolError
from pyatv.protocols.companion import keyed_archiver
from pyatv.protocols.companion.api import HidCommand
from pyatv.protocols.companion.plist_payloads import get_rti_input_text_payload
from pyatv.storage.file_storage import FileStorage

from atv_connect import connected
from atv_keys import KEYS, PYATV_HOLD, hold_key, parse_key
from atv_power import STEPS as POWER_STEPS, power_step

IP = os.environ.get("WB_ATV_IP") or sys.exit("Set WB_ATV_IP to the Apple TV's address")
CREDS = os.environ.get("WB_ATV_CREDS", os.path.expanduser("~/.config/wb-browser/pyatv.conf"))
PIN_FILE = os.environ.get("WB_ATV_PIN_FILE")
# What pyatv raises when the TV does not answer or closes the connection while it is opened.
CONNECT_ERRORS = (ConnectionFailedError, ConnectionLostError, ProtocolError, TimeoutError)
TYPE_MS = int(os.environ.get("WB_TYPE_MS", "90"))


def session_of(data):
    """The text input session's id and text in a _tiStart answer or a _tiStarted event."""
    ti = (data or {}).get("_tiD")
    if ti is None:
        return None, None
    uuid, text = keyed_archiver.read_archive_properties(
        ti, ["sessionUUID"], ["documentState", "docSt", "contextBeforeInput"]
    )
    return uuid, text or ""


def went_back(before, after):
    """While keys are appended, the text before the cursor only grows; anything else is the
    field changing under the keyboard. Once it is long, the TV sends only the part nearest the
    cursor: a shorter text found further on in the last one is that window, not a change."""
    if after.startswith(before):
        return False
    head = after[: max(1, len(after) - 2)]
    return not (len(after) < len(before) and before.find(head) > 0)


async def listen(atv, seconds):
    """Joins the TV's text input session without typing and prints, with the time, every
    text update the TV sends to keyboards while someone types from the iPhone. A text that
    goes back to an older one is the field changing under the iPhone's keyboard."""
    api = atv.keyboard.main_instance.api
    # Never stops a session: the iPhone may be typing into it.
    uuid, text = session_of((await api._text_input_start()).get("_c"))
    t0 = time.monotonic()
    if uuid is None:
        print(f"listening {seconds} s; no text field yet, waiting for one", flush=True)
    else:
        print(f"listening {seconds} s; the field holds {text!r}", flush=True)
    last = text
    received = api.event_received

    def record(name, data):
        nonlocal last
        if name.startswith("_ti"):
            shown = None
            if isinstance(data.get("_tiD"), bytes):
                (shown,) = keyed_archiver.read_archive_properties(
                    data["_tiD"], ["documentState", "docSt", "contextBeforeInput"]
                )
            mark = ""
            if name == "_tiStarted":
                _, shown = session_of(data)
            elif shown is not None and last is not None and went_back(last, shown):
                mark = "  <- went back"
            print(f"{time.monotonic() - t0:7.3f} {name} {shown!r}{mark}", flush=True)
            if shown is not None:
                last = shown
        received(name, data)

    api.event_received = record
    await asyncio.sleep(seconds)
    api.event_received = received


async def type_keys(atv, text):
    """One key at a time into one text input session, as the iPhone's Apple TV keyboard sends
    them (an insertion per key), at WB_TYPE_MS. Reports every time the TV restarts the session
    while keys are going in: a restart means the field was replaced under the keyboard."""
    api = atv.keyboard.main_instance.api
    await api._text_input_stop()
    uuid, _ = session_of((await api._text_input_start()).get("_c"))
    if uuid is None:
        sys.exit("No text field is being edited on the TV")
    restarts = []

    async def started(data):
        # The iPhone follows a new session too; its keys go on into that one.
        nonlocal uuid
        new, current = session_of(data)
        if new is not None and new != uuid:
            restarts.append(current)
            uuid = new

    api.listen_to("_tiStarted", started)
    # What the TV tells the keyboard about the field while keys go in. The iPhone's keyboard
    # shows that text; one that goes back to an older text deletes what was just typed there.
    events = []
    received = api.event_received

    def record(name, data):
        if name.startswith("_ti"):
            events.append((name, data))
        received(name, data)

    api.event_received = record
    for char in text:
        await api._send_event("_tiC", {"_tiV": 1, "_tiD": get_rti_input_text_payload(uuid, char)})
        await asyncio.sleep(TYPE_MS / 1000)
    await asyncio.sleep(1)
    api.event_received = received
    print(f"typed {len(text)} keys, {len(restarts)} session restarts", flush=True)
    for current in restarts:
        print(f"  restart with text: {current!r}", flush=True)
    texts = []
    for name, data in events:
        if name == "_tiC" and isinstance(data.get("_tiD"), bytes):
            (shown,) = keyed_archiver.read_archive_properties(
                data["_tiD"], ["documentState", "docSt", "contextBeforeInput"]
            )
            texts.append(shown or "")
    backwards = [(a, b) for a, b in zip(texts, texts[1:]) if went_back(a, b)]
    print(f"the TV sent {len(texts)} text updates, {len(backwards)} of them went back", flush=True)
    for a, b in backwards[:10]:
        print(f"  ...{a[-30:]!r} -> ...{b[-30:]!r}", flush=True)
    if backwards or restarts:
        sys.exit(1)
    if os.environ.get("WB_TI_LOG"):
        with open(os.environ["WB_TI_LOG"], "w") as f:
            f.write("\n".join(repr(t) for t in texts))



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
    config = await find(loop, storage)
    atv = await connected(lambda: pyatv.connect(config, loop, storage=storage), CONNECT_ERRORS)
    try:
        for step in steps:
            name, *args = step.split(":")
            if name == "swipe":
                x1, y1, x2, y2, ms = (int(a) for a in args)
                await atv.touch.swipe(x1, y1, x2, y2, ms)
            elif name == "click":
                await atv.touch.click(InputAction.SingleTap)
            elif name == "tap":
                # A touch with no press: down, still for MS milliseconds, up. With Tap to Click on,
                # a short one does what Select does; a long one is a resting thumb and does nothing.
                given = [int(a) for a in args]
                x, y, ms = (given + [500, 500, 80][len(given) :])[:3]
                await atv.touch.action(x, y, TouchAction.Press)
                await asyncio.sleep(ms / 1000)
                await atv.touch.action(x, y, TouchAction.Release)
            elif name == "key":
                # A button press like the physical remote's, with no Automation Mode:
                # up, down, left, right, select, menu (Back), home (the TV button), play_pause.
                try:
                    key, hold = parse_key(args)
                except ValueError as error:
                    sys.exit(str(error))
                press = getattr(atv.remote_control, key)
                if isinstance(hold, float):
                    # A timed hold: no public pyatv API has one (atv_keys.py, pyatv 0.18.0).
                    companion = atv.remote_control.main_instance
                    await hold_key(companion.api, HidCommand[KEYS[key]], hold)
                elif key == "play_pause" and hold:
                    # pyatv's public API has no hold for Play/Pause; the Companion remote's own
                    # button press holds it down for a second, as for the other buttons.
                    companion = atv.remote_control.main_instance
                    await companion._press_button(HidCommand.PlayPause, InputAction.Hold)
                elif key == "play_pause":
                    await press()
                else:
                    await press(action=InputAction.Hold if hold == PYATV_HOLD else InputAction.SingleTap)
            elif name == "text":
                # Replaces the text of the focused text field (the system keyboard must show).
                await atv.keyboard.text_set(step.split(":", 1)[1])
            elif name == "listen":
                await listen(atv, float(args[0]))
            elif name == "keys":
                await type_keys(atv, step.split(":", 1)[1])
            elif name == "expect":
                wanted = step.split(":", 1)[1]
                got = await atv.keyboard.text_get() or ""
                if got != wanted and len(got) >= 40 and wanted.endswith(got):
                    # A long text comes back as only its part before the cursor.
                    print(f"the field ends with the last {len(got)} expected characters", flush=True)
                elif got != wanted:
                    print(f"expected {wanted!r}\ngot      {got!r}", flush=True)
                    for i, (a, b) in enumerate(zip(wanted, got)):
                        if a != b:
                            print(f"first difference at {i}", flush=True)
                            break
                    sys.exit(1)
                else:
                    print(f"the field holds the {len(wanted)} expected characters", flush=True)
            elif name in POWER_STEPS:
                # Sleep and wake through pyatv's power interface (atv_power.py), each checked
                # against the attention state the TV reports.
                if args:
                    sys.exit(f"{name} takes no arguments")
                state = await power_step(atv, name)
                print(f"the TV is {state}", flush=True)
                if state != POWER_STEPS[name][1]:
                    sys.exit(1)
            elif name == "state":
                state = await atv.remote_control.main_instance.api.fetch_attention_state()
                print(f"the TV is {state.name}", flush=True)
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
