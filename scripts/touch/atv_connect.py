"""Opening a connection to the Apple TV for atv.py, again when the TV drops or ignores it."""

import asyncio
import sys


async def connected(connect, errors, pause=2, tries=3):
    """What `connect()` returns, from the first of `tries` that raises none of `errors`.

    Nothing is pressed or typed while connecting, so another try cannot do a step twice. A check of
    the TV opens well over a hundred connections in a run, one after the other, and one of about 600
    failed in pyatv's first command (2027-01-02, "Command _systemInfo failed"). The reason goes to
    stderr: pyatv's own message leaves it out."""
    for left in reversed(range(tries)):
        try:
            return await connect()
        except errors as error:
            if left == 0:
                raise
            print(f"no connection ({error!r}, from {error.__cause__!r}); trying again", file=sys.stderr, flush=True)
            await asyncio.sleep(pause)
