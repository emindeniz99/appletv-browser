# Settings > Profiles: a profile's row closes Settings

Status: fixed (9bfb704)

Found by the phone remote's e2e on `feat/profiles-phone` in the tvOS 27.2
simulator: Select on a profile's row (or Add Profile) in Settings >
Profiles closed Settings and showed the start page, instead of opening
Edit Profile; a real Select (`axe key 40`) did the same as an agent press,
with and without a phone connected. The launch had the phone remote's test
secret, so the accessibility runtime was running. The picker's long press
opens Edit Profile normally, so the e2e goes that way. Not yet checked
without the remote, or on the TV; `ProfileTests` reach Edit Profile through
Settings and would show it.

Fixed on `feat/profiles`: Edit Profile (and its PIN pad) is now pushed in
Settings' own navigation (`NavigationLink`, `navigationDestination`) instead
of a full-screen cover presented from a row of the Form, and
`ProfileTests.testAddAndDeleteProfileInSettings` and
`testPINLocksAndUnlocks` go through Settings > Profiles to Edit Profile, the
PIN pad and Delete. Why the cover closed Settings was not found.
