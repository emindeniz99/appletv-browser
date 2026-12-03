"""Prints Chromium's translations of its Picture-in-Picture "Skip Ad" button.

    python -I chromium_skip_ad.py <folder with generated_resources_<lang>.xtb files>

The files are chrome/app/resources/generated_resources_<lang>.xtb from the Chromium repository
(BSD-3-Clause). The message is IDS_PICTURE_IN_PICTURE_SKIP_AD_CONTROL_TEXT in
chrome/app/generated_resources.grd; an .xtb file names it by grit's id, the first 64 bits of the
MD5 of the English text with the top bit cleared. Standard library only.
"""

import hashlib
import pathlib
import re
import sys

ENGLISH = "Skip Ad"
ID = int(hashlib.md5(ENGLISH.encode()).hexdigest()[:16], 16) & 0x7FFFFFFFFFFFFFFF

for path in sorted(pathlib.Path(sys.argv[1]).glob("generated_resources_*.xtb")):
    match = re.search(rf'<translation id="{ID}">([^<]*)</translation>', path.read_text(encoding="utf-8"))
    print(path.stem.removeprefix("generated_resources_"), match.group(1) if match else None)
