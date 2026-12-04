# Cookie notices that offer no choice: what Answer Cookie Banners does with them

2026-12-04. Follows finding 2 of the
[autoconsent 18.13.0 audit](../audits/2026-12-04-autoconsent-18.13.0.md):
some autoconsent rules "reject" a notice by pressing its only button (OK,
Got it, the close button, a lone accept). That acknowledges the notice, and
on some sites stores consent. The app's own heuristic never does it. The
owner wanted a setting, with "do not press them" as the default.

The numbers come from
[`notice-shapes.py`](2026-12-04-cookie-notice-rules/notice-shapes.py), run
over the 17.2.0 and 18.13.0 npm packages (integrity checked against the
registry, as in the audit).

## Which rules count

The audit counted rules whose opt-out equals their opt-in: 74 in 17.2.0,
148 in 18.13.0. That misses rules whose opt-out is the same press with a
step more. `scripts/vendor/autoconsent_notices.py` counts a rule when what
each way through its opt-out clicks, one way through its opt-in clicks too.
Steps that only wait or check are left out, and an `if` gives one way per
branch.

| | 17.2.0 | 18.13.0 |
| --- | ---: | ---: |
| Opt-out equal to opt-in (the audit) | 74 | 148 |
| The script's count | 86 | 168 |
| of them generic (they run on every site) | 26 | 54 |
| In the audit's count but not the script's | 0 | 0 |

The 20 more in 18.13.0 are of three kinds. Eighteen make the same press
with a wait before or after it, or under a condition (`sitepark-sitekit`
presses only a button that reads OK; `kingrecords-co-jp` presses again if
the notice is still there). One, `cookie-disclaimer-close`
(generic, the audit's finding 3), presses a close button that carries the
banner's `accept-cookie` class, which the opt-in also presses when the
banner has no accept button. The last, `blocksy`, presses a button named
"decline" both ways; with the rule off, the heuristic may still press a
"Decline" button as a refusal (not tested).

Kept out on purpose: `hu-manity`, whose opt-out presses Save and whose
opt-in picks a choice before the same Save. Its opt-out saves the defaults,
a refusal. A count that took every opt-out whose clicks the opt-in also
makes would have listed it.

Missed: a rule that names the same button differently in its two halves.
`remove-cookie-notice` (generic) finds its OK link by XPath in the opt-out
and by CSS in the opt-in. Most rules whose one opt-out click differs from
their one opt-in click are reject and accept pairs; finding the few others
needs reading, not a script.

## The setting

| Option | For | Against |
| --- | --- | --- |
| **One choice row: Off, Reject, Reject or Dismiss (chosen)** | One row and one key; three real states; the app's other three-way settings (Remember Speed) look the same; the phone shows it from the same description | A new key: the old switch's value is not carried over (the app is unreleased) |
| The switch, plus a second switch "Dismiss Notices" | Keeps the old key | A row that means nothing while the first is off; two keys for one choice |
| Hide such a notice instead of leaving it | Off the screen with no consent signal | Below |

Reject keeps the title Answer Cookie Banners and its translations; "Off"
and "Reject" were already in the catalog. This Site's switch for one site
works the same in every mode.

### Hiding a notice instead of pressing it: dropped

The idea: under Reject, turn a notice rule into a cosmetic one and hide
the notice with the app's user style sheets (`CookieBannerSheets`), so it
leaves the screen with no click. Not built, for three reasons from the
rule data:

- 34 of the 168 rules have no prehide selector, so there is nothing to
  hide by; their selectors would have to be written by hand.
- 14 look like a modal: a selector or step names a modal, overlay,
  backdrop or lightbox, or a class on `body` or `html`. Hiding the box of
  such a notice can leave the page under a backdrop or with scrolling
  locked, and nothing in the rule says which element locks it.
- Prehide selectors are written to hide a banner for a second or two
  before it is answered, not for the page's life; no rule author checked
  them as a permanent hide.

The case it covers is already covered elsewhere: the EasyList Cookie List,
in the default block lists, hides notices that have nothing to reject
(NTV's "OKUDUM" bar, [`engine.md`](../engine.md#content-blocking)). A test on the local
pages could only show the hiding working on a page written for it, so none
was run; whether the EasyList Cookie List covers these 168 notices was not
measured.

## The cost

Under Reject every `init` answer carries the 168 names in `disabledCmps`:
2,701 bytes of JSON, against about 297 KB of generic rules in a main
frame's answer. Removing the rules from the rules JSON instead would save
those bytes and the prehide selectors of the disabled rules, but it would
need a second cached generic answer per mode; `disabledCmps` is
autoconsent's own switch and is applied before the prehide is built, so a
disabled rule prehides nothing either.

## Checked

- `CookieBannerNoticesTests` (BrowserCore): a notice rule is in
  `disabledCmps` under Reject and not under Reject or Dismiss; two rules
  that press a real reject button are in neither; the list carries the
  SHA-256 of the vendored compact set and names only rules in it.
- `scripts/vendor/test_autoconsent_notices.py`: the count, case by case,
  with the shapes above.
- `CookieBannerTests` (UI, a tvOS simulator from the pool, Debug
  build, blocking off): `/cookie-notice`, a notice the generic
  `cookie-disclaimer-close` rule knows, which reports a press of its close
  button and its display 10 s after the load.

  | Answer Cookie Banners | Close pressed | Display at 10 s |
  | --- | --- | --- |
  | Reject or Dismiss | at 116 ms | `none` |
  | Reject | no | `block` |
  | not set (the default) | no | `block` |

  With the rule disabled the heuristic, in "reject" mode, found no button
  to press either. The "not pressed" rows rest on the 10 s window, which
  the first row shows is long enough by a wide margin.

Not checked: the Apple TV, real sites, and how many of the 168 notices the
EasyList Cookie List hides.
