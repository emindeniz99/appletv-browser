# Peter Lowe's hosts not blocked: ads.tiktok.com, ads.pinterest.com

Status: fixed (8800fc1)

On adblock.turtlecute.org two hosts that Peter Lowe's list names were not
blocked. The cause was uBlock Unbreak, which joins every group:

- `||ads.pinterest.com^$badfilter` followed by `||ads.pinterest.com^$3p`
  means "block it only as a third party". The converter's `$badfilter`
  matching ignores the party options, so it cancelled the `$3p` rule as
  well and the host was blocked in no group. Fixed in `8800fc1`:
  `Badfilter` applies `$badfilter` before conversion with the options the
  converter leaves out (audit finding 15), with tests.
- The same shape covers 46 hosts in Unbreak, `analytics.google.com` among
  them: it stays allowed as a first party, as Unbreak intends, and is
  blocked again as a third party.
- `||ads.tiktok.com^$badfilter` cancels the block on purpose (uAssets
  #13655: TikTok's advertiser site), with no replacement. Left as it is;
  AdGuard Base's rule for the test page blocks it there (turtlecute 132 of
  132 on the TV).

Neither the list's `hostformat=adblockplus` lines nor the hosts-group
pruning was involved.
