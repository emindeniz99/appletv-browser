# C63: an unsigned app file in releases

Area: Releases. From the news of 2027-01-01
([`research/2027-01-01-news-from-other-browsers.md`](../../research/2027-01-01-news-from-other-browsers.md#an-app-file-without-a-mac));
no row in the comparison's candidates table.

**Waits for a decision.** The owner liked it on 2027-01-01 and put it off the
same day: nobody knows yet whether the sideloading tools can be trusted. To
research and decide later.

**What it is.** Releases hold source only, so installing needs a Mac with
Xcode. With an unsigned `.ipa` in each release, people with a Windows or
Linux computer could sign the app with their own Apple account and install
it with a sideloading tool. Never TestFlight, never the App Store.

**The open question: trust in the tools.** Naming one in the README tells
people to give it an Apple account. Every tool signs in as if it were Xcode,
the open ones come from people known only by a user name, and accounts have
been locked. Who publishes each, where the password goes, what was reported
and what could not be checked:
[`2027-01-01-sideloading-tools.md`](../../research/2027-01-01-sideloading-tools.md#trust).
A middle way: ship the file, name no tool, and say what a tool gets to see.

## The design, for whoever builds it

A draft is on the local branch `feat/app-file-in-releases-draft`: one
commit, linted, with unit tests for the packer. **Nothing in it was built or
run beyond that**: no `.ipa` was made, the app was not started in this form,
and the workflow never ran.

**What goes.** The distribution build that exists
(`scripts/distribution/build.sh --unsigned`) with `WB_FREE_ACCOUNT=YES` and
the default bundle id; no second target. That switch already leaves out the
entitlements: App Group, iCloud and User Management. The packer also leaves
out the Top Shelf extension, which shows nothing without the App Group and
takes one of a free account's 10 App IDs. So people lose Top Shelf, iCloud
sync and separate data per tvOS user. By the code the app needs none of them
to start and keeps bookmarks, tabs and profiles under the running bundle's
id, whatever a tool changes it to.

**What a release holds.** `WebBrowser-<version>-tvOS-unsigned.ipa`, its
SHA-256, and the texts of the filter lists. The packer stops at a build with
the builder's own bundle id, a signature, an entitlement, a path of the
machine or uncommitted code.

**How a release gets it.** release-please's workflow calls a second one with
the new tag, since a release made with the job's token starts none; it can
also be started by hand for a tag. One job builds on the `xcode-27` runner,
which has Xcode 27.2 (CI of 2027-01-01), and can only read. A second job,
on Linux, checks the SHA-256, attests the files and uploads them. No cache,
no signing secret, actions pinned, the tag only through `env`. Mac minutes
are free for a public repository.

**What the licences ask.** The app as a whole is GPL-3.0, so handing it out
needs:

- its source beside it: the release's own tag, which GitHub attaches, and
  the filter lists' texts, since the build fetches those on its day;
- where the sources are of the four parts kept in built form: AdGuard
  Scriptlets, Extended CSS and Popup Blocker, and autoconsent;
- the licences' texts in the app, and a place in it that says so: the draft
  adds Settings > About > Licenses, in all twelve languages;
- an answer on Peter Lowe's list, which states no licence. Its
  [policy page](https://pgl.yoyo.org/adservers/policy.php) invites people to
  combine it with their lists and publish them.

**Left to do:** decide on the tools; build it and look at the file; run it in
a simulator with another bundle id (start, a bookmark after a relaunch,
profiles, a page, a video); try the workflow on a tag; then a person with a
spare account on an Apple TV
([the list](../../research/2027-01-01-sideloading-tools.md#what-only-a-person-can-confirm)).

Effort S from the draft, a few hours, without the research on the tools.
Risk: people's Apple accounts, not our code.
