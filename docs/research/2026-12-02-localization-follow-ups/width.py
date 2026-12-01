# The Spanish translator's width check (2026-12-02): label widths in em from SF Pro's
# default instance, read from SFNS.ttf with no kerning and no CJK fallback; scripts/l10n/measure.swift
# measures with Core Text instead. Kept as found (docs/research/2026-12-02-localization-follow-ups.md).
import struct, sys

FONT = '/System/Library/Fonts/SFNS.ttf'
data = open(FONT, 'rb').read()
num = struct.unpack('>H', data[4:6])[0]
tables = {}
for i in range(num):
    tag, _, off, length = struct.unpack('>4sIII', data[12 + 16 * i: 28 + 16 * i])
    tables[tag.decode()] = (off, length)

upm = struct.unpack('>H', data[tables['head'][0] + 18: tables['head'][0] + 20])[0]
nhm = struct.unpack('>H', data[tables['hhea'][0] + 34: tables['hhea'][0] + 36])[0]
hmtx = tables['hmtx'][0]
adv = [struct.unpack('>H', data[hmtx + 4 * i: hmtx + 4 * i + 2])[0] for i in range(nhm)]

cmap_off = tables['cmap'][0]
n = struct.unpack('>H', data[cmap_off + 2: cmap_off + 4])[0]
mapping = {}
for i in range(n):
    pid, eid, off = struct.unpack('>HHI', data[cmap_off + 4 + 8 * i: cmap_off + 12 + 8 * i])
    sub = cmap_off + off
    fmt = struct.unpack('>H', data[sub: sub + 2])[0]
    if fmt == 12:
        ngroups = struct.unpack('>I', data[sub + 12: sub + 16])[0]
        for g in range(ngroups):
            s, e, gid = struct.unpack('>III', data[sub + 16 + 12 * g: sub + 28 + 12 * g])
            for c in range(s, e + 1):
                mapping[c] = gid + (c - s)
        break

def width(text):
    total = 0
    for ch in text:
        gid = mapping.get(ord(ch), 0)
        total += adv[min(gid, nhm - 1)]
    return total / upm

for t in sys.argv[1:]:
    print(f'{width(t):6.2f} em  {t}')
