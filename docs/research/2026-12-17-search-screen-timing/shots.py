"""Each screenshot's share of bright pixels (luma over 60): 0 on the blank search screen, about
0.09 once the keyboard and the results are drawn, about 0.1 on the start page."""

import sys
from pathlib import Path

from PIL import Image

for path in sorted(Path(sys.argv[1]).glob("shot-*.png")):
    pixels = Image.open(path).convert("L").resize((240, 135)).get_flattened_data()
    bright = sum(1 for p in pixels if p > 60) / len(pixels)
    print(f"{path.stem[5:]} ms  bright {bright:.3f}")
