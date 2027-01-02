# A phone reads the names of another profile's userscripts in the log

Status: fixed (19851f7a)

Found on 2027-01-02 in the [review of what was merged](../audits/2027-01-02-review-since-1223.md)
(L3). A phone connected while one profile is open hides the lines of the others
that tell a site. A line about a userscript or an extension went through whole:
its name, which often names the site it was made for, and the text of its error,
which can quote the page.

**Cause.** The rule for lines that tell a site without an address
(`DiagnosticsReader.tellsSite`) knew only SponsorBlock and YouTube.

**Fix.** It knows lines that begin with "Userscript " or "Extension " too. They
carry their profile's tag as the app writes them, and another profile's phone
reads "(another profile)". Lines already in the log are hidden too, when a
profile has a PIN. A private tab's line never held the name.

Test: `DiagnosticsReaderTests`, "A line about a userscript or an extension is its
own profile's only".
