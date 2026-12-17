# C3: pointer auto-hide

Area: Input. Row C3 of the candidates table in
[`research/2026-11-08-comparison.md`](../../research/2026-11-08-comparison.md#candidates).

Done on 2026-12-18 as the first option
([`2026-12-18-pointer-auto-hide.md`](../done/2026-12-18-pointer-auto-hide.md)).

**The problem.** A still pointer sits over an in-page video or the text
being read. TV Bro and tvOSofaBrowse hide it after 5 s and take the next
press to show it again.

**Options.**

1. Fade after 5 s without a move; the first Select after the fade only
   brings the pointer back. A setting, on by default. Taken: a click on a
   pointer nobody can see lands where the viewer did not aim, and 5 s is
   what both models use.
2. Fade, and let the first Select click where the pointer was. One press
   less, but a blind click.
3. Hide only over playing video. Narrower, and the reading case stays.

**Where it never fades.** Smart focus and Keyboard have no pointer. Drag
mode holds something; a held Select or arrow, the toolbar raised over the
page, or any panel or menu means the viewer is busy elsewhere, and a
pointer that faded there would be gone when they come back.
