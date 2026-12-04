"""The "Our lists" numbers of docs/audits/2026-12-04-punycodeswift-5.0.0.md: would PunycodeSwift
5.0.0 encode the non-ASCII domains of a block list differently from 3.0.0?

The converter (Vendor/SafariConverterLib) calls PunycodeSwift's `idnaEncoded` in two places, and
only on a domain with a non-ASCII character: the domain of a `||`-style network pattern
(`NetworkRuleParser.encodeDomainIfRequired`) and each domain of a `$domain=`/`$from=` list or of a
cosmetic rule's domain list (`Rule.addDomains`). This script finds those domains in the given group
texts and compares the labels 3.0.0 encodes (split on '.', a label that needs encoding lowercased,
the rest as written) with the labels 5.0.0 encodes (the whole name mapped first: NFKC, lowercase,
NFC, U+3002 to '.'). A C1 control character (U+0080 to U+009F) makes 5.0.0 return nil.

It errs on the side of finding more: a `||` domain with a `*` counts here, though the converter
does not encode it. Python's NFKC and lowercase stand in for Foundation's; nothing from
PunycodeSwift runs here.

    python3 -I docs/audits/2026-12-04-punycodeswift-5.0.0/idn_mapping.py "$BLOCKLIST_WORK"/lists/group-*.txt
"""
import re
import sys
import unicodedata

HOST_OK = set("!$&'()*+,-.0123456789:;=ABCDEFGHIJKLMNOPQRSTUVWXYZ[]_abcdefghijklmnopqrstuvwxyz~")
COSMETIC = re.compile(r"#@?\$\?#|#@?\$#|#@?\?#|#@?%#|#@#|##|\$@?\$")
PATTERN_DOMAIN = re.compile(r"^(?:@@)?(?:\|\||\|?(?:https?|wss?)://|//|://)([^\^/$:]+)")


def old_labels(x):
    return [p.lower() if any(c not in HOST_OK for c in p) else p for p in x.split(".") if p]


def new_labels(x):
    if any(0x80 <= ord(c) <= 0x9F for c in x):
        return None
    mapped = unicodedata.normalize("NFC", unicodedata.normalize("NFKC", x).lower()).replace("。", ".")
    return [p for p in mapped.split(".") if p]


def domains(line):
    marker = COSMETIC.search(line)
    if marker and not line.startswith(("||", "|", "@@")):
        head = line[:marker.start()]
        if head.startswith("[$"):
            head = head[head.find("]") + 1:] if "]" in head else ""
        return [d.lstrip("~") for d in head.split(",") if d]
    found = []
    m = PATTERN_DOMAIN.match(line)
    if m:
        found.append(m.group(1))
    dollar = line.rfind("$")
    if dollar > 0 and not line[dollar + 1:].startswith("/"):
        for option in line[dollar + 1:].split(","):
            name, _, value = option.partition("=")
            if name in ("domain", "from"):
                found += [d.lstrip("~") for d in value.split("|") if d and not d.startswith("/")]
    return found


def main(paths):
    rules, seen, changed = 0, set(), []
    for path in paths:
        with open(path, encoding="utf-8", errors="replace") as f:
            for line in f:
                line = line.rstrip("\n")
                if not line or line.startswith("!"):
                    continue
                wide = [d for d in domains(line) if any(ord(c) > 127 for c in d)]
                if wide:
                    rules += 1
                for d in wide:
                    if d not in seen:
                        seen.add(d)
                        if old_labels(d) != new_labels(d):
                            changed.append((path.rsplit("/", 1)[-1], d, line[:160]))
    print(f"rules with a non-ASCII domain: {rules}; distinct domains: {len(seen)}; "
          f"encoded differently by 5.0.0: {len(changed)}")
    for c in changed:
        print("\t".join(c))


if __name__ == "__main__":
    main(sys.argv[1:])
