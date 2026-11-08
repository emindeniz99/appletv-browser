"""LLDB breakpoint callback for scripts/typing/field-writes.sh.

Prints one WB-WRITE line each time something sets a text field's or a search bar's text: the
new value, the value the field showed, and the function that did it. A field the user is typing
into must never be written while they type
(docs/bugs/2026-11-07-iphone-typing-loses-characters.md).
"""

import lldb


def hit(frame, bp_loc, extra, internal_dict):
    options = lldb.SBExpressionOptions()
    options.SetLanguage(lldb.eLanguageTypeObjC_plus_plus)
    new = frame.EvaluateExpression("(id)$x2", options).GetObjectDescription()
    old = frame.EvaluateExpression("(id)[(id)$x0 text]", options).GetObjectDescription()
    thread = frame.GetThread()
    caller = next(
        (
            thread.GetFrameAtIndex(i).GetFunctionName()
            for i in range(1, min(thread.GetNumFrames(), 8))
            if "setText" not in (thread.GetFrameAtIndex(i).GetFunctionName() or "")
        ),
        "?",
    )
    print(f"WB-WRITE new={new!r} shown={old!r} by={caller[:120]}", flush=True)
    return False
