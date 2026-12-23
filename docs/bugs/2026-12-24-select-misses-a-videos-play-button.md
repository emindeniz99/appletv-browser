# Select does not play a paused video that runs past the bottom of the screen

Status: fixed (2d0f5a41)

Found on 2026-12-23 in the
[0.9.0 walkthrough](../research/2026-12-23-walkthrough-0.9.0.md) ("Select on a
page video that is paused with the system's controls hides the controls and
does not play it"), on test page 59.

Seen again on 2026-12-24 in the tvOS 27.2 simulator, three presses of three on
each of three pages: 57, 59 and 1e (`/video-end`). On `/video-frame`, whose
video is whole on the screen, Select plays and pauses.

## Cause

WebKit's controls have the play button in the video's middle, and a press
elsewhere shows or hides them. Select presses where the hidden pointer is, and
smart focus put that in the middle of the part of the video on screen. The
three videos end below the screen, so that is above the button.

## Fix

Select presses the element's own middle, and the middle of the part on screen
only when the element's own is not there (`LinkNavigation.aim`). A site's own
player with its play button in the middle gains the same.

The alternative was to play the video from the browser when a press left it
paused. It would have repaired playing and not pausing, which missed the
button the same way.

A video so far down that its middle is off the screen is still pressed beside
the button. Smart focus scrolls what it lands on into view, so that takes a
video taller than the screen.

## Tests

- `LinkNavigationTests.aim` (BrowserCore).
- `PlaybackHardening.testSelectPausesAndPlaysAVideoThatRunsPastTheScreen`.
