# Top Shelf extension carried AdGuard's page scripts and did not build

Status: fixed (a536b8b)

Found by agent D. The project's "Exceptions for Browser folder in TopShelf
target" set listed AdGuard's `extended-css.min.js`,
`scriptlets.corelibs.json`, both licences and the README. For a target that
does not own a synchronized folder, that list *adds* files, so the Top
Shelf extension took about 710 KB of page scripts it never runs, and the
two files named `LICENSE` collided: building the TopShelf target alone
stopped with "Multiple commands produce .../TopShelf.appex/LICENSE". Only
`Localizable.xcstrings` belongs in that list. After the fix the target
builds (Release, simulator) and `TopShelf.appex` is 3.8 MB: the binary,
the strings and swift-psl's bundle, no AdGuard files. Nothing embeds the
extension yet (Top Shelf waits for an App ID), so the app was not affected.
