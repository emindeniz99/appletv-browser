# The hosts group stayed pruned against lists that were off

Status: fixed (e542a14)

Found while making block list choices per profile, not on a page. The
`hosts` group (AdGuard DNS filter) drops every `||host^` rule another
group already blocks (`HostPruning`), so its JSON depends on which other
lists are on. The app chose a group's JSON by the group's own lists only
(`BlocklistPlan.entries`, `needsConversion`), so with EasyPrivacy (or any
list of another group) turned off it kept the bundled hosts group, pruned
against that list: hosts only that list and the DNS filter named went
unblocked though the DNS filter was still on. With profiles, two profiles
with different lists would also have shared one hosts group. And when the
TV did convert the hosts group, it pruned only against the lists it had
fetched itself: in the simulator, with uBlock quick fixes off, the group
came out at 144,349 rules instead of 33,942, near WebKit's 150,000.

Fixed in e542a14: the lists a hosts group is pruned against are part of the
group (`BlocklistGroup.prunedAgainst`, kept in the index of converted
groups), so a change in another group converts it again, and the TV
fetches the pruning lists it has not cached before it prunes. Test:
`BlocklistSharingTests` "The hosts group is converted again when the lists
it is pruned against change".
