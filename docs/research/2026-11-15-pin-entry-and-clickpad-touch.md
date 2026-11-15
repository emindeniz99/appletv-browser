# PIN entry, and a tap on the clickpad

Research, 2026-11-15. The owner asked two things:

- **A.** Typing a profile's four-digit PIN with the Siri Remote is hard.
  What else could unlock a profile?
- **B.** Can a touch on the clickpad confirm without a press, like tapping
  a trackpad?

No app code changed. API claims were checked against the tvOS 27.2 SDK in
`Xcode-27-2.app` and Apple's documentation JSON
(`developer.apple.com/tutorials/data/...`). Anything marked **unverified**
was not checked here.

## Short answer

What I would build for A, in order:

1. **Keep a recent unlock across a relaunch** (S, half a day). Today a
   profile with a PIN asks at every cold launch, even five minutes after
   the PIN was typed. tvOS ends background apps often, so this is likely
   the most common PIN prompt.
2. **One PIN on the phone unlocks the phone and the TV** (S, under a day;
   inferred from the code, check it first). Today the phone may need the
   PIN twice.
3. **"This phone unlocks <profile>"**, approval from a trusted paired phone
   (M, about 2 days). Already option C in
   [`design/profiles.md`](../design/profiles.md#paired-phones). All on the
   home network.
4. **A direction pattern instead of digits, as an option per profile** (M,
   2 to 3 days). Fewer presses than the pad (6 against about 11) and
   nothing on screen shows the code.
5. **Face ID on the phone through WebAuthn**, only on the public HTTPS panel
   (L, 4 to 6 days, plus hosting the loader). Not possible on the TV's own
   HTTP page.

Not worth building: a 0–9 row (more presses), digit swiping, a press count,
dictation, remote button chords, tvOS users. A native tvOS passkey is
possible but needs a public domain and leaves open questions; spike it
before planning it.

For B: **yes, technically; build it only as an opt-in "Tap to Click" for
the pointer, and nowhere else** (M, about 2 days, and only testable on the
TV). Apple's HIG says a press confirms and a tap may only navigate or show
information, because a resting thumb makes taps by accident.

## A. Unlocking a profile

### Today's flow

- A profile can have a four-digit PIN (`PINVerifier.length`). The Keychain
  keeps a verifier, never the PIN: a 16-byte salt and PBKDF2-SHA256 with
  100,000 rounds (`Packages/BrowserCore/Sources/BrowserCore/ProfilePINs.swift`).
- The picker (`Browser/Profiles/ProfilePicker.swift`) shows the PIN pad
  (`Browser/Profiles/PinPadView.swift`) for a card with a lock. The pad is a
  3×3 grid of 1 to 9, then 0 under 8 and Delete under 9. Focus starts on 5;
  arrows move, Select types the focused key, Play/Pause deletes, Back
  cancels, a keyboard's digits type directly. The fourth digit checks at
  once.
- **Attempt limit** (`PINBackoff`): five free tries, then a wait of 30 s
  that doubles with each wrong PIN, up to 15 minutes. A right PIN resets
  the count. The count and the last failure live in the Keychain item, so a
  relaunch does not reset them. The TV's pad and every phone share one
  count (`ProfilePIN.check`).
- **When it asks:** at every launch on a profile with a PIN
  (`ProfileLaunch.choice`: "A PIN always asks"), and when the app comes back
  after Lock After (Never, 5 min, 30 min default, 4 h) or, with Ask at
  Launch on, after the TV slept (`ProfileLock`, `SceneDelegate.lockIfAwayLong`).
- **The phone:** while the TV shows its pad, the panel's PIN sheet opens by
  itself (`PinSheet` in `Packages/BrowserCore/PhonePanel/src/Profiles.tsx`)
  and sends one digit per message over the sealed channel
  (`PhoneRemote.swift`). Separately, every phone session to a profile with
  a PIN starts locked and must type the PIN on its own lock screen
  (`typeSessionPIN`, [`remote.md`](../remote.md#profiles)).

### Two weaknesses of the current pad

**The screen shows the PIN.** Each digit is typed by moving focus onto a
key and pressing Select. The focused key is a white platter. Anyone who
can see the TV can read the four keys that were pressed. The dots hide
nothing from someone watching the pad. This matters more than guessing.

**Guessing is slow enough.** With the backoff above, someone guessing
gets 104 tries in the first day and needs about 52 days for 5,000 tries,
half of the 10,000 PINs (computed from `PINBackoff`). The PIN is "a lock
against the family" by design, so that is adequate. Deleting the profile
is the way past a forgotten PIN, and it removes the data, so it reveals
nothing.

**Possible friction bug (inferred from the code, not seen).** When a
profile locks after Lock After, the TV shows the locked picker and every
phone session locks too. A right PIN on the phone's lock screen unlocks
only that phone session (`typeSessionPIN` calls `unlockSession`). The TV
stays locked: the phone must then press the card and type the PIN again on
the TV's pad. Check with `mise run e2e:quick` or by hand before changing
it.

### The alternatives

Each one: how it works, what tvOS allows, security, effort, and whether it
stays on the home network.

#### A different pad layout

- **A single 0–9 row** (tvOS's Restrictions passcode is four digits, set
  under Settings > General > Restrictions,
  [Apple](https://support.apple.com/en-us/HT200198); the owner's brief says
  its screens use a horizontal row, not seen here). For a random PIN the
  row needs **12.4 arrow presses** on average (32 at most) starting at 5;
  the current grid needs **7.16** (14 at most). Computed over all 10,000
  PINs. A swipe can fling along a row, but the grid is better for clicks.
  Same screen exposure. **Not worth it.**
- **Swiping to pick a digit** (a dial per digit): shows the digit on
  screen, slower than the grid for most digits. **No.**
- **A press count** (press Select n times for digit n): up to ten presses
  per digit, the clicks can be counted by ear. **No.**

#### A direction pattern

The person presses a sequence of the ring's arrows, for example Up Up Left
Right Down Left. The screen shows only dots, never which arrow.

- **tvOS:** the arrows arrive as `UIPress` presses (`upArrow` and the
  others) on the second-generation remote's ring. On the first-generation
  glass remote they come from clicks at the edges (unverified on that
  remote). No entitlement. A keyboard's arrow keys work the same way; the
  phone needs a four-arrow pad.
- **Security:** four directions, length 6 gives 4,096 codes; length 7 gives
  16,384, more than the 10,000 PINs. The backoff applies unchanged. The
  screen shows nothing, so someone watching the TV learns nothing; someone
  watching the thumb on the remote can still learn it, which is harder in a
  dim room. Swipes should not count, only clicks, so a resting thumb adds
  nothing.
- **Effort:** M, 2 to 3 days. `PINRecord` already stores a salted hash of a
  string; a pattern is a string such as `UULRDL`. New: a kind per profile
  (digits or pattern), a set-up flow typed twice, a pad view without keys
  (an arrow glyph flashes and is replaced by a dot, so the person sees the
  press landed), VoiceOver saying "3 of 6 entered", the phone's arrow pad,
  and tests.
- **Fit:** fully local. The best "typed on the TV" option, and faster: 6
  presses against about 11 (7 moves and 4 Selects).

#### Unlocking from the paired iPhone

**Approve instead of typing (option C).** A profile can trust one or more
paired phones. When the TV shows the pad for that profile, a trusted
phone's panel shows "Unlock <profile> on the TV" and one button. The phone
already holds a credential the TV issued at pairing, and every message is
sealed with it ([`remote.md`](../remote.md)), so the TV knows which phone
asked.

- **tvOS:** nothing new; it is our own protocol. A new command such as
  `{"t":"prof","op":"approve","id":…}`, accepted only from a trusted phone
  and only while the TV's pad for that profile is up.
- **Security:** it moves the secret from "knows four digits" to "holds this
  phone". iOS's own passcode protects a locked iPhone; an unlocked iPhone
  left on the sofa is the risk. A family member's phone is not trusted
  unless someone trusted it. Trusting a phone should need the PIN once.
  Removing the phone removes the trust.
- **Effort:** M, about 2 days with e2e checks.
- **Fit:** fully local, on the default Home network page.

**Face ID through WebAuthn.** The phone page would ask
`navigator.credentials.get()` with a challenge from the TV; iOS asks for
Face ID and signs the challenge with a passkey; the TV checks the
signature.

- **The TV's own page cannot do it.** WebAuthn exists only in a secure
  context (`[SecureContext]` in the
  [WebAuthn spec](https://w3c.github.io/webauthn/#iface-pkcredential);
  [MDN](https://developer.mozilla.org/en-US/docs/Web/API/Web_Authentication_API)).
  Today's page is `http://<tv>:47801/`, not secure. The spec also refuses an
  IP address as the relying party: "Only the domain format of host is
  allowed here" ([spec, `create()` steps](https://w3c.github.io/webauthn/#sctn-createCredential)),
  and an RP origin must be `https` (or `http://localhost`)
  ([spec, RP ID](https://w3c.github.io/webauthn/#rp-id)).
- **The public HTTPS panel can.** The roadmap's "Phone remote without
  trusting the home network" puts the panel on a public HTTPS page that
  talks to the TV over WebTransport, pinned to the TV's certificate hash
  (proven on the owner's iPhone, 2026-11-08; built on the TV; loader hosting
  still open, [`ROADMAP.md`](../ROADMAP.md)). That page is a secure context
  on a real domain, so it can create and use a passkey whose RP ID is the
  page's host (for GitHub Pages, `<user>.github.io`; that `github.io` is a
  public suffix, so each user site is its own registrable domain, is
  **unverified** here).
- **What it needs:** the hosted loader; a registration step per person and
  profile (the TV sends a challenge, the page calls `credentials.create()`
  with `userVerification: "required"` and attestation `none`, the TV keeps
  the credential id and P-256 public key in the profile's Keychain); then
  each unlock sends a fresh challenge, the page returns the assertion, and
  the TV checks `clientDataJSON` (type `webauthn.get`, the challenge, the
  page's origin), the RP ID hash and the user-verified flag, and verifies
  the ES256 signature with CryptoKit's `P256.Signing`. No server: the TV is
  the relying party. A small CBOR reader in BrowserCore is needed for the
  public key, unless Safari's `getPublicKey()` can be used (**unverified**).
  Whether WebAuthn works in a Home Screen copy of the page is
  **unverified**.
- **Security:** the best of the list: it proves the person, not just the
  phone. It trusts the loader's host, as the Shared network choice already
  does.
- **Effort:** L, 4 to 6 days after the loader is hosted.
- **Fit:** not "everything on the home network". The page comes from the
  internet; the ceremony itself is local to the phone (Face ID), and the
  passkey syncs through iCloud Keychain. The Home choice stays PIN or
  option C.

A variation worth a spike if the owner wants Face ID with the Home page:
the HTTP panel opens the public HTTPS page in a window only for the
ceremony and gets the assertion back through `postMessage`. Not checked;
the Home page's accepted LAN risk would still apply.

#### tvOS's own means

- **Passkeys in the TV app (`ASAuthorizationPlatformPublicKeyCredentialProvider`).**
  Available on tvOS 16.0 and later (SDK header and
  [Apple documentation](https://developer.apple.com/documentation/authenticationservices/asauthorizationplatformpublickeycredentialprovider)).
  On the TV, the system asks a nearby iPhone or iPad, which uses Face ID;
  "If you create a passkey on Apple TV for an app, it's stored on your
  iPhone or iPad", when the TV's primary user has the same Apple ID as that
  device, or the device set up the TV
  ([Apple TV guide](https://support.apple.com/guide/tv/atvb59935874/17.0/tvos),
  tvOS 17 page; tvOS 27 wording not found). It needs an associated domain:
  "You need to have an associated domain with the `webcredentials` service
  type when making a registration or assertion request; otherwise, the
  request returns an error"
  ([Supporting passkeys](https://developer.apple.com/documentation/authenticationservices/supporting-passkeys)).
  That means a public HTTPS domain serving
  `/.well-known/apple-app-site-association` with the app's App ID, fetched
  through Apple's CDN at install and about weekly after
  ([Supporting associated domains](https://developer.apple.com/documentation/xcode/supporting-associated-domains)).
  The app has an explicit App ID now, which this needs. The TV can verify
  the assertion itself; no server.
  **Open questions** (unverified): whether a non-primary tvOS user, or a
  family member's own iPhone, can register; whether it works with no
  internet; what the system sheet looks like. Same-account proximity on the
  TV uses Bluetooth LE ([Apple Platform Security](https://support.apple.com/guide/security/sec8839a8de2/web),
  for Password AutoFill; not stated for passkeys). Effort: S spike, then M.
  Fit: needs a public domain once; not local-only.
- **LocalAuthentication** is not on tvOS: the 27.2 SDK has no
  `LocalAuthentication.framework`, and `LAContext`'s documentation lists iOS,
  iPadOS, Mac Catalyst, macOS, visionOS and watchOS only
  ([Apple](https://developer.apple.com/documentation/localauthentication/lacontext)).
  The Apple TV has no biometrics or passcode of its own.
- **tvOS users.** The app carries `com.apple.developer.user-management:
  runs-as-current-user` (`Browser/Resources/Browser.entitlements`), so each
  tvOS user already gets their own app data and their own set of in-app
  profiles ([Apple](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.user-management)).
  Switching users in Control Center, at power-on or in Settings asks for no
  passcode ([Apple TV guide, tvOS 27](https://support.apple.com/guide/tv/atvb07c60378/tvos)),
  so it separates people but locks nothing. `TVUserManager` (map app
  profiles to tvOS users) is deprecated since tvOS 16 (SDK header).
- **New in tvOS 26 or 27:** nothing for app profiles or authentication. No
  `tvos(26…)` or `tvos(27…)` availability appears in AuthenticationServices,
  TVServices or DeviceDiscoveryUI headers or in AuthenticationServices'
  Swift interface (27.2 SDK); the 26 and 27 additions in GameController are
  controller inputs. Also
  [`2026-11-14-tvos-26-27-apis.md`](2026-11-14-tvos-26-27-apis.md).
- **DeviceDiscoveryUI** (`DDDevicePickerViewController`, tvOS 16.0, SDK
  header) pairs the TV app with its own iPhone app over an encrypted local
  channel. A native iPhone companion could use Face ID through
  LocalAuthentication and approve over that channel, all local. It needs an
  iPhone app installed from Xcode or TestFlight. Effort L.

#### Staying unlocked longer

Most of this exists: Lock After and the sleep check. Two gaps:

- **A cold launch always asks.** `ProfileLaunch.choice` returns the picker
  for any profile with a PIN, whatever Lock After says. tvOS ends
  background apps to free memory, and a browser holds web content
  processes, so a relaunch shortly after the PIN was typed is likely
  common (not measured). Fix: at each unlock and each move to the
  background, write the time, `systemUptime` and the boot session
  (`sysctl kern.bootsessionuuid`) next to the PIN record; at launch, apply
  `ProfileLock.locksOnReturn` to that, and always ask after a reboot or a
  sleep. Effort S. Local. It weakens nothing that Lock After does not
  already allow on a return from the background.
- **A "Until the TV sleeps" choice** for Lock After: lock only on sleep
  (the wall clock ran on while uptime stood still, `ProfileLock.sleepGap`).
  Small, but the sleep check is "not yet seen on the TV"
  ([`design/profiles.md`](../design/profiles.md)); verify that first.

#### Dictation, a game controller, button combinations

- **Dictation.** Saying the PIN aloud defeats it. Also no API: Speech's
  `SFSpeechRecognizer` is `API_UNAVAILABLE(tvos)` (27.2 SDK), and system
  dictation only fills a text field, which the pad avoids on purpose.
  **No.**
- **Keyboard.** Already works: a Bluetooth keyboard's digits type into the
  pad (`onKeyPress` in `PinPadView`).
- **Game controller.** tvOS moves focus with a controller's d-pad and
  selects with A (system behaviour, unverified in this app), so the pad
  already works with one. It is no easier than the remote.
- **Remote button chords** (Play/Pause held with an arrow, and so on). The
  app sees only the arrows, Select, Back and Play/Pause
  ([`remote-controls.md`](../remote-controls.md)); chords are awkward and
  hard to discover. The direction pattern gives the same benefit more
  simply. **No.**

## B. A tap on the clickpad

### The APIs

- **UIKit touches.** The clickpad's touches reach an app as
  `UITouch.TouchType.indirect`: "the trackpad of an Apple TV remote
  generates indirect touches" (tvOS 9.0,
  [Apple](https://developer.apple.com/documentation/uikit/uitouch/touchtype/indirect)).
  A gesture recognizer accepts every touch type by default
  ([`allowedTouchTypes`](https://developer.apple.com/documentation/uikit/uigesturerecognizer/allowedtouchtypes)).
  Pan and swipe recognizers work on the touchpad
  ([App Programming Guide for tvOS](https://developer.apple.com/library/archive/documentation/General/Conceptual/AppleTV_PG/DetectingButtonPressesandGestures.html)).
  A `UITapGestureRecognizer` triggers on a Select press by default
  (same guide); restricted to an arrow press type, it reports a positional
  tap, which "recognizes a tap (finger down onto the touch surface and then
  back up again within a short delay)"
  ([Apple forums](https://developer.apple.com/forums/thread/17857)).
  Whether a tap recognizer with `allowedPressTypes = []` and indirect
  touches fires on a light centre tap is **unverified**; overriding
  `touchesEnded` gives the same information without relying on it.
- **GameController.** `GCMicroGamepad.dpad` is "touching anywhere on the
  entire touch surface" and `buttonA` is "pressing anywhere on the touch
  surface", for both Siri Remote generations; `reportsAbsoluteDpadValues`
  gives the raw position instead of a window around the first touch
  (`GCMicroGamepad.h`, 27.2 SDK). `GCDirectionalGamepad` (tvOS 14.5) is the
  2021 second-generation remote: its dpad is the whole surface, "including
  the inner and outer rings"; its cardinal dpad is the outer ring's
  presses; its centre button the inner ring's press (`GCDirectionalGamepad.h`).
  `GCControllerButtonInput` has a `touched` state since tvOS 14; whether the
  Siri Remote reports `buttonA` as touched without a press is
  **unverified**. A tap could be read as dpad values appearing and going
  back to zero with no `buttonA` press, but UIKit's touches are simpler and
  already in use.

### What each remote reports

- **First generation (2015)**, "a Touch surface for touch navigation";
  **second generation (2021)**, "a touch-enabled clickpad"
  (`GCProductCategories.h`). Both report touches on the whole top surface as
  indirect touches and the click as Select. On the second generation the
  ring's edge presses are arrows.
- **Settings > Remotes and Devices on tvOS 27:** **Clickpad** (silver remote
  only): "Click and Touch" or "Click Only", which turns off touch surface
  tracking; **Touch Surface Tracking**: Fast, Medium or Slow
  ([Apple](https://support.apple.com/guide/tv/atvb267f9798/tvos)). With
  Click Only an app gets no touches, so no tap either.
- **Settings > Accessibility > Tap to Navigate** (silver remote only): taps
  on the up, down, left or right area move like the arrows; "To select
  onscreen items, you still need to press the clickpad center"
  ([Apple](https://support.apple.com/guide/tv/atvb0a39a724/tvos)).

### What Apple and the system do

- **HIG:** "Differentiate between press and tap, and avoid responding to an
  inadvertent tap. Pressing is an intentional action, and it works well for
  choosing a button, confirming a selection… Tap gestures are fine for
  navigation or showing additional information", because people tap by
  accident when they "rest a thumb on the remote, pick it up, move it
  around, or hand it to someone else"; avoid taps during live video
  ([HIG, Remotes](https://developer.apple.com/design/human-interface-guidelines/remotes)).
- **System apps follow it.** In video playback, resting a finger on the
  clickpad shows the controls; nothing commits without a press
  ([Apple TV guide](https://support.apple.com/guide/tv/atvb7944597f/tvos)).
  A centre tap without a click selects nothing anywhere in tvOS
  ([Tap to Navigate](https://support.apple.com/guide/tv/atvb0a39a724/tvos);
  [Apple Community](https://discussions.apple.com/thread/255198066):
  "Tapping the center button without clicking is ignored").
- **Third-party apps:** I found none that confirms on a light tap. The
  browsers in [`remote-controls.md`](../remote-controls.md#what-other-tv-browsers-map)
  all click with a press.

### How this app reads touches

`BrowserViewController` overrides `touchesBegan`, `touchesMoved`,
`touchesEnded` and `touchesCancelled` (around BVC:2010) on a page with
nothing over it. The thumb moves the pointer through `TouchPointer`
(nothing moves within an 8-point dead zone, `TouchPointer.deadZone`), or in
smart focus moves the highlight once per 260 points (`LinkSwipe`).
`PointerFreeze` stops the pointer while Select is down so a click does not
drag it, and `ArrowTouchGuard` keeps a thumb pressing the ring from also
moving it. The Select and Play/Pause recognizers set
`allowedTouchTypes = []`, so they never see touches. Today a tap with no
click does nothing ([`remote-controls.md`](../remote-controls.md#the-table),
"Touch tap, no click").

A tap fits there: in `touchesEnded`, a touch that lasted under about
0.2 s, travelled less than the dead zone, saw no press while it was down
(the clickpad's click begins while the finger is down) and did not follow
an arrow press within `ArrowTouchGuard`'s window would be a tap. The rule
belongs in BrowserCore as a pure type with tests, like `TouchPointer`. One
catch: a click must not also count as a tap, so a tap can act only once
the finger lifts and no press began, never on touch down.

### Can it be tested without the TV?

- **XCUIRemote** has no touch surface ([`testing.md`](../testing.md#touch-surface-swipes-and-clicks-pyatv)).
- **axe 1.8.0 cannot touch the tvOS 27.2 simulator.** Measured 2026-11-15 on
  a pool simulator: `axe swipe` failed with "Could not find the Main Screen
  Surface", `axe touch` with "Unable to determine rotated simulator
  orientation". `axe key` worked.
- **The Simulator's Apple TV Remote window** used to send touch-surface
  moves with Option held ([archived Simulator guide](https://developer.apple.com/library/archive/documentation/IDEs/Conceptual/iOS_Simulator_Guide/AppleTV/AppleTV.html)).
  Xcode 27's Device Hub has no Siri Remote: a developer reports it missing
  with no answer ([Apple forums](https://developer.apple.com/forums/thread/844235)),
  and `DeviceHub.app` in Xcode 27.2 contains no string naming a remote or
  touch surface (searched here).
- **The real TV can be driven.** pyatv's touch API sends a touch without a
  click: `touch.action(x, y, mode)` with `TouchAction.Press` (1) and then
  `Release` (4), coordinates 0 to 1000 (`pyatv/const.py` and
  `pyatv/interface.py`, [pyatv](https://github.com/postlund/pyatv)). A
  `tap` step in `scripts/touch/atv.py` would cover the end-to-end check;
  the classifier itself is unit-tested in BrowserCore. Whether a resting
  thumb fires it can only be judged by a person with the remote.

### Where a tap would help, and where it would hurt

- **Pointer mode, opt-in "Tap to Click"** (Settings > Siri Remote, off by
  default). Helps: pressing the clickpad nudges the thumb, which is why
  `PointerFreeze` exists; a tap clicks where the pointer is without that.
  It is the trackpad habit the owner described. Hurts: a quick tap at the
  end of a swipe, or picking up the remote, clicks a link. Mitigations: a
  short time limit, the dead zone, nothing within about 0.3 s of a swipe,
  and never while page media plays or in full screen (HIG). Effort M,
  about 2 days with the pyatv step.
- **Smart focus's Select:** no. The highlight is often on a link; an
  accidental tap opens a page, and smart focus is the default for everyone.
- **The PIN pad:** no. An accidental tap types a digit, and a wrong PIN
  costs one of five free tries. The direction pattern (A) is the better fix
  for the pad.
- **Panels, menus, the toolbar, the native player:** no. They are the
  system's focus engine; a tap there would disagree with every other tvOS
  app.

## Effort summary

| Item | What | Effort | Local only |
| --- | --- | --- | --- |
| A1 | Recent unlock survives a relaunch | S | yes |
| A2 | One phone PIN unlocks phone and TV (check first) | S | yes |
| A3 | Trusted phone approves (option C) | M | yes |
| A4 | Direction pattern per profile | M | yes |
| A5 | Face ID via WebAuthn on the public HTTPS panel | L, after hosting | no: public page |
| A6 | Native tvOS passkey | S spike, then M | no: public domain |
| B | Opt-in Tap to Click for the pointer | M | yes |

## How this was checked

- Code read in this worktree at `52e244c`: the files named above, plus
  `docs/design/profiles.md` and `docs/remote.md`.
- SDK: `AppleTVOS27.2.sdk` headers for AuthenticationServices,
  TVServices, GameController, Speech, AVFAudio and DeviceDiscoveryUI, and
  the absence of `LocalAuthentication.framework`.
- Simulator `WB-Pool-tv2` (Apple TV 4K (2nd generation), tvOS 27.2),
  claimed from the pool and released: the axe touch attempts above. A try
  to open tvOS's Restrictions passcode screen there stopped when the
  simulator took key presses only now and then, so the system pad's layout
  was not seen.
- Arithmetic: expected arrow presses for both layouts over all 10,000
  PINs, and the backoff's guessing rate, computed from the constants in
  `PINBackoff`.
