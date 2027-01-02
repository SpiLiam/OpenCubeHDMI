# SPDX-FileCopyrightText: 2026 SpiLiam
# SPDX-License-Identifier: CERN-OHL-S-2.0
# Source: https://github.com/SpiLiam/OpenCubeHDMI
"""After console.py MODE stripes, bench_cube and check.py --real: each row of the screen has one color from its first point
to its last, but for the dither and for ULTRA's weights, which come back every 8 points (3 columns).
level.py LEFT WIDTH. A setting of the next row that arrives while the last columns are on their way shows here.
"""
import sys
import numpy as np

left, width = int(sys.argv[1]), int(sys.argv[2])
with open("picture0.ppm", "rb") as f:
    _, w, h, _ = f.readline().split()
    picture = np.frombuffer(f.read(), np.uint8).reshape(int(h), int(w), 3).astype(int)[:, left:left + width]
off = np.abs(picture - picture[:, width // 16 * 8 + np.arange(width) % 8]).max(axis=2)
different = len(np.unique(picture[:, 0], axis=0))
if off.max() <= 2 and different > 100:
    print(f"ok   every row has one color from end to end ({different} different ones)")
else:
    columns = np.flatnonzero(off.max(axis=0) > 2)
    print(f"BAD  {np.count_nonzero(off.max(axis=1) > 2)} rows change color along the way, by up to {off.max()}"
          + (f", in columns {columns[0]} to {columns[-1]}" if len(columns) else f"; {different} different rows"))
