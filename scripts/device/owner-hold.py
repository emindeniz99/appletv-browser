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
"""The owner's hold on the Apple TV, and how an agent takes the TV over once the owner has left.

    owner-hold.py start                 the owner is using the TV: take the appletv lock for them
                                        and watch the TV in the background
    owner-hold.py stop                  the owner is done: stop watching and release the lock
    owner-hold.py claim REASON [TTL]    an agent wants the TV: exit 0 with the appletv lock held
                                        under $DEVLOCK_TOKEN, or 1 ("owner active N s ago")

The rule (owner_rule.py): while the owner holds the TV, an agent may take it once the owner has
done nothing for 3 minutes; a paused video counts as away. Without an owner hold, claim takes
the lock as `devlock acquire` would. The watcher reads the TV's attention state (awake, screen
saver, asleep) over the Companion protocol every 10 s; it presses nothing and changes nothing.
It keeps one Companion connection open, and the TV allows one per pairing: an atv.py run while
the owner holds the TV drops it, and its reconnect drops the atv.py run.

State and log: ~/Library/Caches/appletv-browser/owner-hold.json and owner-hold.log.

Environment:
    WB_ATV_IP        the Apple TV's LAN address (start)
    WB_ATV_CREDS     pyatv pairing file, as for scripts/touch/atv.py
    DEVLOCK_TOKEN    the agent's own devlock token (claim); release with `devlock release appletv`

Never turn on pyatv's DEBUG logging: it writes the keys to the log.
"""

import asyncio
import json
import os
import signal
import subprocess
import sys
import time

from owner_rule import observe, verdict

CACHE = os.path.expanduser("~/Library/Caches/appletv-browser")
STATE = os.path.join(CACHE, "owner-hold.json")
LOG = os.path.join(CACHE, "owner-hold.log")
TOKEN = "owner-hold"
REASON = "owner is using the TV"
TTL = 600  # renewed every RENEW seconds while the watcher runs
RENEW = 60
POLL = 10


def devlock(*args, token):
    env = dict(os.environ, DEVLOCK_TOKEN=token)
    return subprocess.run(["devlock", *args], env=env, capture_output=True, text=True)


def read_state():
    try:
        with open(STATE) as f:
            return json.load(f)
    except FileNotFoundError:
        return None


def write_state(state):
    temporary = STATE + ".tmp"
    with open(temporary, "w") as f:
        json.dump(state, f)
    os.replace(temporary, STATE)


def running(pid):
    try:
        os.kill(pid, 0)
        return True
    except (ProcessLookupError, TypeError):
        return False


def log(text):
    print(time.strftime("%F %T"), text, flush=True)


async def watch():
    """The background loop: records the TV's attention state and keeps the owner's lease."""
    import pyatv
    from pyatv.const import Protocol
    from pyatv.storage.file_storage import FileStorage

    ip = os.environ["WB_ATV_IP"]
    creds = os.environ.get("WB_ATV_CREDS", os.path.expanduser("~/.config/wb-browser/pyatv.conf"))
    loop = asyncio.get_running_loop()
    storage = FileStorage(creds, loop)
    await storage.load()
    record, renewed = {}, time.monotonic()
    while True:
        try:
            found = await pyatv.scan(loop, hosts=[ip], protocol=Protocol.Companion, storage=storage, timeout=5)
            if not found:
                raise ConnectionError(f"no Apple TV answered at {ip}")
            atv = await pyatv.connect(found[0], loop, storage=storage)
            try:
                api = atv.remote_control.main_instance.api
                while True:
                    state = (await api.fetch_attention_state()).name
                    if state != record.get("state"):
                        log(f"TV {state}")
                    record = observe(record, time.time(), state)
                    write_state({"pid": os.getpid(), **record})
                    if time.monotonic() - renewed >= RENEW:
                        if devlock("acquire", "appletv", REASON, str(TTL), token=TOKEN).returncode != 0:
                            log("the appletv lock went to someone else; stopping")
                            os.remove(STATE)
                            return
                        renewed = time.monotonic()
                    await asyncio.sleep(POLL)
            finally:
                await asyncio.gather(*atv.close())
        except Exception as error:  # a dropped connection, the TV off the network
            log(f"no reading ({type(error).__name__}: {error}); trying again")
            await asyncio.sleep(5)


def stop_watcher(state):
    pid = state.get("pid")
    if running(pid):
        os.kill(pid, signal.SIGTERM)
        for _ in range(50):
            if not running(pid):
                break
            time.sleep(0.1)


def start():
    state = read_state()
    if state and running(state.get("pid")):
        print("the owner already holds the TV")
        return 0
    if not os.environ.get("WB_ATV_IP"):
        print("set WB_ATV_IP to the Apple TV's address", file=sys.stderr)
        return 2
    # An agent in the middle of a TV run finishes it first (owner, 2026-11-08: "I'll wait for the
    # agent"); `devlock wait` blocks until the slot is free.
    if devlock("acquire", "appletv", REASON, str(TTL), token=TOKEN).returncode != 0:
        print("an agent is using the TV; waiting for it to finish", flush=True)
        taken = devlock("wait", "appletv", REASON, str(TTL), token=TOKEN)
        if taken.returncode != 0:
            print(f"could not take the appletv lock:\n{taken.stderr.strip()}", file=sys.stderr)
            return 1
    os.makedirs(CACHE, exist_ok=True)
    with open(LOG, "a") as out:
        watcher = subprocess.Popen(
            [sys.executable, os.path.abspath(__file__), "watch"],
            stdin=subprocess.DEVNULL, stdout=out, stderr=out, start_new_session=True,
        )
    write_state({"pid": watcher.pid})
    print(f"the owner holds the TV; watching it (pid {watcher.pid}, log {LOG})")
    return 0


def stop():
    state = read_state() or {}
    stop_watcher(state)
    if os.path.exists(STATE):
        os.remove(STATE)
    devlock("release", "appletv", token=TOKEN)
    print("the owner's hold is released")
    return 0


def claim(reason, ttl):
    token = os.environ.get("DEVLOCK_TOKEN", "")
    if not token or token == TOKEN:
        print("set DEVLOCK_TOKEN to your own token first", file=sys.stderr)
        return 2
    state = read_state()
    if state:
        if not running(state.get("pid")):
            print("busy: the owner holds the TV but its watcher is not running (owner-hold stop ends the hold)")
            return 1
        answer = verdict(state, time.time())
        if not answer.away:
            print(answer.reason)
            return 1
        stop_watcher(state)
        os.remove(STATE)
        devlock("release", "appletv", token=TOKEN)
        print(answer.reason)
    taken = devlock("acquire", "appletv", reason, str(ttl), token=token)
    if taken.returncode != 0:
        print(f"busy: the appletv lock is held:\n{taken.stderr.strip()}")
        return 1
    print("claimed: you hold the appletv lock; `devlock release appletv` when done")
    return 0


def main():
    command, rest = (sys.argv[1], sys.argv[2:]) if len(sys.argv) > 1 else ("", [])
    if command == "start" and not rest:
        return start()
    if command == "stop" and not rest:
        return stop()
    if command == "claim" and 1 <= len(rest) <= 2:
        return claim(rest[0], int(rest[1]) if len(rest) == 2 else 1800)
    if command == "watch":
        asyncio.run(watch())
        return 0
    sys.exit(__doc__)


sys.exit(main())
