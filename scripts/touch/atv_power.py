"""The sleep and wake steps of atv.py, kept apart from it so they are tested without pyatv or a
TV (mise run test:scripts).

pyatv's power interface does both. Over Companion, `turn_off` sends the remote's Sleep HID
command and `turn_on` its Wake (pyatv 0.18.0, `protocols/companion`). Neither waits for the
TV (`await_new_state` is not supported over Companion), so each step then reads the TV's
attention state, as owner-hold.py does, until the TV says it got there.
"""

import asyncio

# Each step: the power method that sends it, and the attention state that proves it worked.
STEPS = {"sleep": ("turn_off", "Asleep"), "wake": ("turn_on", "Awake")}

# How long the TV may take to report the new state, and how often it is asked.
SETTLE_S = 10
POLL_S = 0.5


async def power_step(atv, step, settle=SETTLE_S, poll=POLL_S):
    """Sends `step` ("sleep" or "wake") and waits up to `settle` seconds for the TV's attention
    state to show it. Returns the last state read; the caller fails the run when it is not
    the one `STEPS` wants, so a sleep the TV ignored is never read as done."""
    method, wanted = STEPS[step]
    await getattr(atv.power, method)()
    api = atv.remote_control.main_instance.api
    loop = asyncio.get_running_loop()
    deadline = loop.time() + settle
    while True:
        state = (await api.fetch_attention_state()).name
        if state == wanted or loop.time() >= deadline:
            return state
        await asyncio.sleep(poll)
