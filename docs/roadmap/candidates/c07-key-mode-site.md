# C7: key mode per site

Area: Input. Row C7 of the candidates table in
[`research/2026-11-08-comparison.md`](../../research/2026-11-08-comparison.md#candidates).

Done on 2026-12-18 as the first option
([`2026-12-18-keyboard-mode.md`](../done/2026-12-18-keyboard-mode.md)).

**The problem.** A site built for a TV remote or a keyboard (a TV web
app, a game, a short-video feed) reads the arrow keys and Enter, and the
pointer or the highlight gets in its way. aiostreams-tvos turns the
remote into key events for its one web app.

**Options.**

1. A site's Pointer Mode, Keyboard, beside Smart Focus, Pointer and Click
   Only. Taken: This Site, the page menu and the phone already carry
   that choice per site, and a held Select already switches a page out
   of its mode, so the way out needs nothing new.
2. A separate per-site switch. Two settings that fight over the arrows.
3. A profile-wide mode. Plain pages would lose the pointer and the
   highlight; the profile's Pointer Mode does not offer Keyboard.

**The way out.** Play/Pause and its hold, Back, Page Up and Page Down stay
the browser's. A held Select switches the page to the pointer, with a
toast, and a toast on entering Keyboard says so. The phone's touchpad
also switches the page to the pointer. Under VoiceOver the page is in
smart focus, as for every Pointer Mode.

**Delivering the keys.** Two routes, measured in
[`2026-12-18-key-delivery.md`](../../research/2026-12-18-key-delivery.md):

| | Script in the pointer world | WebKit's own key press |
| --- | --- | --- |
| `isTrusted` | false | true |
| Keys, codes, target, order | the same | the same |
| A button's Enter | clicks | clicks |
| Arrows scroll the page | no | no |
| A held arrow | keydowns with `repeat`, one keyup | a whole press per repeat (by the code, not measured) |
| Needs | nothing | the private `_performInteraction:` |

Taken: WebKit with Trusted Clicks on (the default), the script with it off
or when WebKit refuses. A page that ignores synthetic input reacts only to
WebKit's keys; the script keeps working where the private call is gone.
