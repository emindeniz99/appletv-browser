# C58: teach the remote on the first launch

Area: Input. From the new-user walkthrough
([`research/2026-12-17-new-user-walkthrough.md`](../../research/2026-12-17-new-user-walkthrough.md),
finding 1); no row in the comparison's candidates table.

Done on 2026-12-18: the install's first launch opens a short guide to
the remote over the start page, once per install
([`2026-12-18-remote-guide-on-first-launch.md`](../done/2026-12-18-remote-guide-on-first-launch.md)).
The comparison and the choice are under [Forms compared](#forms-compared).

**What tripped.** Nothing on the first launch says what the remote's
buttons do in this app: Play/Pause raises the toolbar and then the
sidebar, held Select opens a link's menu, held Play/Pause plays a video
full screen, and Back on a first page leaves the app. The Remote
Controls Guide explains all of it on one screen, but it is the last row
of Settings > Siri Remote, below ten switches, and since design stage 6d
nothing opens it by itself. The 6 s toast "Press Play/Pause for the
toolbar" on a profile's first web page exists (`TeachingHint`), and both
walkthroughs (2026-12-16 and this one) missed it.

**Options.**

- Show the Remote Controls Guide once, on a profile's first launch, with
  Done focused (what the app did before stage 6d).
- A line on the start page, under the toolbar, until the first time
  Play/Pause is used: "Play/Pause: toolbar and tabs. Hold Select on a
  link: more."
- Keep the toast and make it longer and larger.

Effort XS to S. Risk low: the guide already exists. The UI tests that
broke when the guide opened at every fresh install (2026-11-10) would
need the launch argument that skips it.

## Forms compared

The question: how should a new user learn what Play/Pause, a held
Select, a held Play/Pause and Back do in this app, before they need
them? Play/Pause matters most. It opens the toolbar and the sidebar,
which hold everything else, and the app gives no on-screen cue to press
it.

**What the platform says.** Apple's Human Interface Guidelines,
Onboarding (read 2026-12-18), add nothing for tvOS. Their advice: teach
by doing; prefer tips in context to a separate flow; keep any flow
brief; make a tutorial optional; don't show it again on later launches
once skipped; make it easy to find later, for example in settings.
TipKit, Apple's framework for tips in context, runs on tvOS
(`popoverTip`, `TipView`).

**What Apple's apps do.** Apple's own tvOS apps teach the remote almost
nowhere, because they keep the system's meanings: Back goes back,
Play/Pause plays. The TV's setup teaches the clickpad once, while it
pairs the remote. This browser changes Play/Pause to open its toolbar, so
the system's habits do not cover it. That gap is why it needs teaching
at all. This paragraph comes from memory of the apps; no one checked them
on a device this round.

| Form | Teaches Play/Pause before it is needed | Presses to get past it | Fits the guidelines | Cost |
| --- | --- | --- | --- | --- |
| A. The full Remote Controls Guide at the first launch, Done focused (the app before design stage 6d) | yes | 1 | no: eight dense rows, about 200 words, read before the first page | none in code; it brought back the 2026-11-10 test failures, which the launch flag below now prevents |
| B. One short screen over the start page: four rows, OK focused, once per install (chosen) | yes | 1 | yes: brief, optional, once, and a row in Settings finds it again | one view, which reuses the guide's rows; a launch flag for tests |
| C. A paged guide, one control per page with the remote drawn | yes | 4 or 5, or Back to skip | partly: optional, but each page costs a press | four pages of text and drawings to translate into 11 languages |
| D. Coach marks at the first use of each control (the `TeachingHint` toasts, or TipKit's popover tips) | no: a mark at the first use of Play/Pause comes after the press it should teach | 0 | yes | exists; both walkthroughs missed the 6 s Play/Pause toast |
| E. A line on the start page until Play/Pause is first used (option 2 above) | partly: one line, two controls | 0 | yes | start page layout and focus change; the line goes when Play/Pause is used, so it cannot be read again |

**Choice: B.** It is the only form that names Play/Pause before the
first page and costs one press. It also stays short enough to read from
the couch. D remains for the holds that apply to one screen (All Tabs,
the sidebar, Bookmarks), as DESIGN.md's Teaching section says. B
reverses part of the owner's "no tutorial screen" of 2026-11-14, so the
owner may still choose otherwise; the walkthroughs are the new evidence.
Runner-up: E, if the owner wants nothing modal on the first launch.

**How it behaves.** Title "Siri Remote", the remote's SF Symbol
(`appletvremote.gen4.fill`) on the leading half, as on Settings > Siri
Remote. Rows: Play/Pause, Hold Select, Hold Play/Pause, Back, each in a
line or two, shorter than the full guide's. The first build used the full
guide's text for two rows, and OK fell below the screen's edge. A last
line names Settings > Siri Remote > Remote Controls Guide, now that
page's first row. OK, Back and Play/Pause close
it. Play/Pause also takes its step of the cycle, as over the Settings
guide. It does not mention the phone remote.

**Once per install, not per profile.** The remote does the same in every
profile, and a household that adds a profile has seen the guide. A
profile's own first-use hints still teach the holds. The stage 6d tutorial
was per profile, and the e2e's new profiles met it
([`2026-11-10-first-secure-press-guide.md`](../../bugs/2026-11-10-first-secure-press-guide.md)).
The device's suite keeps the mark (`remoteGuide.shown`). The app sets it
when the guide shows, so a launch that ends with the guide open counts as
the one time. A launch under the profile lock or a question from the TV
leaves the guide for the next launch. An install that already ran an
older build shows it once after the update.

**Kept true to the code.** The rows come from `ControlsGuide.Row`, and
the full guide's view draws them (`ControlsGuideView.entry`).
`FirstLaunchGuideTests` holds each shorter line to the code that handles
the press. Play/Pause steps through the toolbar, the sidebar and the page
(`ToolbarMachine`). A held Play/Pause plays the video, or raises the
toolbar while something plays (`PlayPauseHold`). Hold Select on a link
opens the link menu from the default mode, with Open in New Tab first
and Add Bookmark in it (`LinkActions`). Back goes back, then raises the
toolbar, then leaves the app, and on the start page leaves at once
(`BackPress`).
Press against hold matches the recognizers: Select held 0.55 s, Play/Pause
held `PlayPauseHold.minimumPressDuration` (0.6 s), Back a press.

**Out of the tests' way.** `-WBTestNoRemoteGuide YES` is part of
`TestLaunch.arguments` and `testLaunchArgs`, so every UI test, e2e,
monkey and smoke launch skips the guide. `lint:test-launches` now fails
a script launch that spells out the suggestions flag but not this one.
`FirstLaunchGuideUITests` passes `NO` after them, and the last value wins.

