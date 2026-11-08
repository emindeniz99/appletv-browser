# Two test profiles opened as one

Status: fixed (737255a)

`-WBProfile` named a profile it made "Test" and the id's first four
digits, so `aaaaaaa1` and `aaaaaaa2` got the same name; the second was
refused as a duplicate and the launch opened the last profile instead.
`testProfilesKeepSiteDataApart` failed with the second profile reading the
first one's data. The name now carries the whole id, and a refused profile
is logged.
