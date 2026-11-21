"""Counts the CSS rules SafariConverterLib 4.3.2 would reject, and prints each one.

Usage: python3 -I css_scan.py <list.txt>...

`forbidden` is a Python port of `scanContent` in
Sources/ContentBlockerConverter/Rules/CssInjectionContentValidator.swift of
AdguardTeam/SafariConverterLib at v4.3.2 (175c4b8, 2026-11-19), GPL-3.0: a `url(`, `image-set(`
or `-webkit-image-set(` call or an `@import`, in any case and through CSS escapes, anywhere in the
rule text. A rule is scanned when it injects CSS (#$#, #$?#, uBO's :style()) or is an extended
hiding rule (#?#) with a style block, as `needsScan` in that version's CosmeticRule.swift says;
exceptions are not scanned. Reads every file as data.
"""

import re
import sys

MARKER = re.compile(r"^(\[\$[^\]]*\])?[^\s/|]*?(#@?\$\?#|#@?\$#|#@?\?#|#@?#)")
FUNCTIONS = {"url", "image-set", "-webkit-image-set"}


def is_name(b):
    return (97 <= b <= 122) or (65 <= b <= 90) or (48 <= b <= 57) or b in (45, 95) or b >= 128


def forbidden(content):
    data = content.encode("utf-8")
    i, name, at_name = 0, "", False
    while i < len(data):
        b = data[i]
        if b == 0x5C:  # backslash: a CSS escape is appended to the name
            j, cp, digits = i + 1, 0, 0
            while digits < 6 and j < len(data) and chr(data[j]) in "0123456789abcdefABCDEF":
                cp = cp * 16 + int(chr(data[j]), 16)
                digits += 1
                j += 1
            if digits:
                if j < len(data) and data[j] in (0x20, 0x09, 0x0A, 0x0C, 0x0D):
                    j += 1
            elif j < len(data):
                cp = data[j]
                j += 1
            ch = chr(cp) if 0 < cp <= 0x10FFFF and not (0xD800 <= cp <= 0xDFFF) else "�"
            name += ch.lower() if "A" <= ch <= "Z" else ch
            i = j
        elif is_name(b):
            name += chr(b + 32) if 65 <= b <= 90 else chr(b)
            i += 1
        else:
            if b == 0x28 and name in FUNCTIONS:
                return True
            if at_name and name == "import":
                return True
            name, at_name = "", b == 0x40
            i += 1
    return at_name and name == "import"


def main():
    scanned = rejected = 0
    for path in sys.argv[1:]:
        with open(path, encoding="utf-8", errors="replace") as f:
            for raw in f:
                line = raw.strip()
                m = MARKER.match(line)
                if not m or "@" in m.group(2):
                    continue
                marker, content = m.group(2), line[m.end():]
                inject = marker in ("#$#", "#$?#") or (marker == "##" and ":style(" in content)
                extended_style = marker == "#?#" and "{" in content
                if not (inject or extended_style):
                    continue
                scanned += 1
                if forbidden(content):
                    rejected += 1
                    print("rejected:", line[:160])
    print(f"scanned {scanned}, rejected {rejected}")


if __name__ == "__main__":
    main()
