# Putting the app file on an Apple TV without Xcode, checked on 2027-01-01

A release could carry an unsigned app file, for people without a Mac. They
would need a tool that signs it with their own Apple account and installs it
over the network. Which tools do that on an Apple TV today, and can they be
trusted with an Apple account?

The owner put the app file itself on the roadmap the same day, to decide
later: [C63](../roadmap/candidates/c63-app-file-in-releases.md). The open
question is this note's [Trust](#trust).

Read for it: each tool's own pages, its releases and its issues, and for two
of the open ones parts of the code that signs in. **Nothing was installed or
run, no account was used and no Apple TV was touched.** Nobody audited any of
these programs for this note.

## In short

- **Apple's own Xcode aside, none can be called trusted.** The others sign in
  to Apple as if they were Xcode, and the open ones that suit an Apple TV
  come from people known only by a user name.
- **If one had to be named today: atvloadly.** It is made for the Apple TV,
  runs on Windows, Mac and Linux, its code can be read, it renews the app by
  itself, and it has the most reports from tvOS 27.
  **Runner-up: Sidelight**, one desktop app for the same three systems with
  the clearest account of what it sends where, but three weeks old. Look at
  it again in two or three months.
- **Only with a second Apple account** made for this, never the main one.
  Then the worst case is a lost spare account, and what a bad program could
  do to the computer it runs on, which a second account does not help with.

## The tools

| Tool | Runs on | Apple TV | Source, licence | Free account | Renews by itself | Newest release |
| --- | --- | --- | --- | --- | --- | --- |
| [atvloadly](https://github.com/bitxeno/atvloadly) | Windows 10 and 11, macOS 15 or later, Linux (Docker), Home Assistant | Yes, its purpose: pairs over Wi-Fi with the code the TV shows | Open, AGPL-3.0 | Yes | Yes, while its computer is on | 0.10.1, 2027-01-01 |
| [Sidelight](https://github.com/second-light/Sidelight) | macOS, Windows, Linux | Yes, over Wi-Fi with the code | Open, GPL-3.0 | Yes | Yes, while its computer is on | 1.6.0, 2026-12-31 (repository from 2026-12-11) |
| [Sideloadly](https://sideloadly.io/) | macOS, Windows | Yes, but a TV without a USB port [only from a Mac](https://sideloadly.io/faq) | Closed | Yes | On an Apple TV [for its Patreon supporters](https://sideloadly.io/changelog) (0.42.0) | 0.80.0, no date given |
| [Impactor](https://github.com/claration/impactor) | macOS, Windows, Linux | Not by itself: [no pairing with a TV](https://github.com/claration/impactor/issues/155) | Open, MIT | Yes | Yes | 2.7.3, 2026-11-17; **archived since** |
| [AltServer](https://faq.altstore.io/release-notes/altserver) | macOS for an Apple TV | Since 1.5 (2022), from a Mac that Xcode has paired with the TV | Open, AGPL-3.0 (AltStore's repository) | Yes | Not on a TV: AltStore, which does it, is an iPhone app | 1.8.6, 2026-12-10 |
| Xcode | macOS | Yes | Apple's | Yes | No | 27.3 |
| [Apple Configurator](https://support.apple.com/guide/deployment/depb45db6241/web) | macOS | Apple says it installs apps on an Apple TV | Apple's | No: it installs a file that is signed already | No | not checked |

**Not for an Apple TV:**

- **AltStore and SideStore** are apps for the iPhone and iPad. Neither runs
  on an Apple TV, and AltStore's request for one is
  [open since 2019](https://github.com/altstoreio/AltStore/issues/23). The
  first search was right about the two apps; AltServer, above, is the
  exception on AltStore's side.
- **LiveContainer** runs apps inside itself on an iPhone. Its authors called
  tvOS [hard, since a TV app has no lasting storage](https://github.com/LiveContainer/LiveContainer/issues/88),
  and closed the request.
- **Expo Orbit** has signed apps with a free Apple account and renewed them
  since [2.10.0](https://github.com/expo/orbit/releases) (2026-12-08), which
  the first search missed. The release says "for an iPhone or iPad"; its code
  lists tvOS simulators, not Apple TVs.
- **iloader** ([MIT](https://github.com/nab138/iloader), 2.4.9) does not
  support an Apple TV: [asked for](https://github.com/nab138/iloader/issues/1299),
  and an install over Wi-Fi [fails](https://github.com/nab138/iloader/issues/1087).

atvloadly "uses Impactor", as its page says, through
[its own copy of it](https://github.com/bitxeno/PlumeImpactor), which has the
pairing with a TV and still gets fixes (the last on 2027-01-01). That
Impactor itself is archived does not stop it, but its author now carries
both.

## The limits are Apple's

The same for every tool with a free account
([Apple](https://developer.apple.com/support/compare-memberships/)):

- The app stops opening **7 days** after it was signed. Signed again
  with the same account and bundle id, it keeps its data, the tools say.
- At most **3 apps** signed this way on one device, and 3 devices.
- At most **10 App IDs**, which expire after 7 days. Each extension in an
  app is one more.

A paid membership signs for a year. A tool that renews needs its computer on
and on the TV's network at least once in those 7 days.

## Trust

| Tool | Who publishes it | Code to read | Where the password goes | Known reports |
| --- | --- | --- | --- | --- |
| atvloadly | `bitxeno`, one GitHub account since 2023, no real name given; others send fixes | Yes | To Apple's sign-in as a proof, not itself (below) | A virus scanner [flagged 0.9.3 for Windows](https://github.com/bitxeno/atvloadly/issues/347) (2026-12-23); the author calls it a false alarm of the installer's format. Still open, nobody else looked |
| Sidelight | `second-light`, one GitHub account since September 2026, no real name | Yes | The same, as its page says; the code was not read | None found, but it is three weeks old |
| Sideloadly | Its site names nobody: no person, company or country | **No** | [Its policy](https://sideloadly.io/privacy) says to Apple and nobody else. Nobody outside can check | None found in one search, which proves little |
| Impactor | `claration`, since 2022, no real name | Yes | The same way (below) | None found. Archived, so no more fixes |
| AltServer | AltStore's makers; not looked into | Yes | Not read | Not searched |
| Xcode, Apple Configurator | Apple | No | Apple | – |

What the code of the open ones shows:

- **The password.** Impactor signs in with Apple's own exchange (SRP), which
  proves that you know the password without sending it. atvloadly's web page
  hands the password through a pipe to its copy of Impactor, whose sign-in
  was not compared line by line with the original. That copy saves the address, a name, the team and Apple's session token, and
  no password (`crates/plume_store/src/gsa_account.rs` in
  [the copy](https://github.com/bitxeno/PlumeImpactor)).
  Sidelight [says the same of itself](https://github.com/second-light/Sidelight/blob/main/docs/apple-changes.md).
- **The session token** lets its holder make certificates and App IDs in the
  account. Whoever can read the computer's user folder has it.
- **The "anisette" server.** Apple wants data that only an Apple computer
  makes. The open tools get it from a server that volunteers run. It sees
  your IP address and a made-up computer's identity, by Sidelight's list of
  what it sends, not the address or password. Sideloadly has one of its own,
  as a choice, which sees the IP address, the system and the version.

What can go wrong even with an honest tool:

- **The account can be locked or barred.** Sign-in broke
  [about ten times from September to December 2026](https://github.com/second-light/Sidelight/blob/main/docs/apple-changes.md),
  mostly because Apple changed it, and each time the tools stopped until
  someone found out why. In late December a person found their account
  [locked](https://github.com/bitxeno/atvloadly/issues/344) after trying
  again, and a free account had
  [every profile barred](https://github.com/nab138/iloader/issues/583).
  atvloadly's own page asks for an account made only for this, and names
  account freezing as the user's own risk.
- **atvloadly's page has no password.** Whoever reaches its address on the
  network can install apps with the saved account. Its page says to keep it
  on a trusted network.
- **Its downloads are not signed by a known publisher.** For the Mac its
  release page has you remove the quarantine mark by hand, which turns off
  macOS's check of the app. Sidelight's Mac app is notarised, as it says;
  its Windows one is not signed yet.
- **They update often.** atvloadly had five releases in the last seven days. A
  version somebody read is not the version people install.

**What could not be checked:**

- that the files people download are built from the code on GitHub;
- what any of them does on a computer: no traffic was watched;
- the code beyond the sign-in and the account file, and Sidelight's at all;
- who the authors are;
- Sideloadly, in every respect but its own words.

**What would settle it**, for whoever takes this up: read atvloadly's
sign-in, signing and update code at one version; build it from source and
compare; watch its traffic with a spare account on a spare computer; and ask
again how Sidelight has done after a few months.

## tvOS 27

| Tool | What is known |
| --- | --- |
| atvloadly | Pairing on tvOS 27 [failed in July](https://github.com/bitxeno/atvloadly/issues/121); in September a person wrote that it works, in November another that 0.8.3 sees their TV on 27.2. Its own advice: a new tvOS may stop it, pair again after an update, turn automatic updates off |
| Sidelight | Tried by its author on [an Apple TV 4K with tvOS 26](https://github.com/second-light/Sidelight/blob/main/docs/apple-tv.md). No report from 27 found |
| Sideloadly | One person [signs for a TV on 27.0](https://github.com/bitxeno/atvloadly/issues/274) from a Mac (November, 0.72) |
| Apple Configurator | Apple's forum has reports of Apple TVs it no longer lists [since tvOS 26.4](https://developer.apple.com/forums/thread/841129); none from 27 found |

Apple's sign-in changed on 22, 25 and 26 December 2026. atvloadly 0.10.1,
published this morning, has the last fix; nobody can say yet whether it holds.

## What they need from our file

Read in atvloadly's code and Sidelight's docs:

- Both take a file from a GitHub release and offer the next version.
  atvloadly reads the platform from **words in the file's name** ("tvos"),
  so the name should have it.
- atvloadly's page says it changes the **bundle id** before it signs, since
  Apple gives each id to one team only. The app takes every name it stores
  data under from the running bundle, so by the code any id works. Another
  id is another app to the TV, though: with another tool or account the data
  stays behind.
- Each extension in an app is one more App ID, so the file should have none.

## What only a person can confirm

With a tool and a spare Apple account, on an Apple TV nobody minds:

1. The tool signs and installs the file, and the app opens.
2. Bookmarks and profiles are still there after the tool renews the app, and
   after it installs the next version.
3. The phone remote connects, and its question about the local network shows.
4. Sign-ins outlive a restart of the TV. The app keeps a copy of cookies in
   the Keychain, whose access group follows the signing team.
5. What the person sees on day 8 without a renewal.
