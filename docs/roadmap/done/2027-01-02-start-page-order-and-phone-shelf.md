# The order of the start page's shelves, and From Your Phone

Both were in the roadmap's "Moved here by the owner" list; the owner chose
them on 2027-01-02.

**Order.** Settings > Search lists the shelves in the order the start page
draws them. Hold Select on one and choose Move: Up and Down carry it, Select
or Back drops it. It is the Apple TV Home Screen's way and the sidebar's;
[`DESIGN.md`](../../../DESIGN.md#the-start-page) compares it with Safari's
handles and two other ways. The order is a setting of the profile
(`settings.shelfOrder`), in its backup and its iCloud copy as the switches
are. A shelf that a later version adds stands after the one it follows by
default.

**From Your Phone.** The newest six pages sent with Open on TV or typed as an
address on the phone, as a shelf after Favorites. A page is listed when
history keeps it and goes when history loses it; Remove from Start Page and
Remove All take it off the shelf alone. Nothing of a private tab or Guest, no
iCloud, no backup. What counts as sent, and where it is kept:
[`engine.md`](../../engine.md#the-start-page-launch-and-the-error-screen),
[`storage.md`](../../storage.md#the-churn-suite).

The phone's Library now says `library: true` when it opens a page, so a
bookmark opened from the phone is not listed as sent.

Tests: `StartPageShelvesTests`, `SentPagesTests`, `SentPageStoreTests`,
`SettingsCatalogTests`, `RemoteCommandTests` and `StartPageShelvesUITests`
(both flows with the remote, in the simulator). Not seen on an Apple TV yet;
no native speaker has read the new translations.
