# SPDX-FileCopyrightText: 2026 SpiLiam
# SPDX-License-Identifier: CERN-OHL-S-2.0
# Source: https://github.com/SpiLiam/OpenCubeHDMI
"""Plays the console: writes one picture, or two fields, as the bytes of the digital port, and what the screen should then
show. console.py MODE [smooth]

The expected picture is worked out from the definition (areas, means, BT.601), not from the way the chip does it.
"""
import sys
import numpy as np
from modes import MODES
mode = MODES[sys.argv[1]]
smooth = "smooth" in sys.argv
W, H = 720, mode.rows
rng = np.random.default_rng(1)
y = np.zeros((H, W)); cb = np.full((H, W // 2), 128.0); cr = cb.copy()
X, Y = np.meshgrid(np.arange(W), np.arange(H))
# bars at the top, noise in the middle (nothing can be shifted there unseen), then a ramp and one-point lines
bars = [(235, 128, 128), (210, 16, 146), (170, 166, 16), (145, 54, 34), (106, 202, 222), (81, 90, 240), (41, 240, 110), (16, 128, 128)]
one, two, three = H // 4, H * 5 // 8, H * 19 // 24
for i, (a, b, c) in enumerate(bars):
    y[:one, i * 90:i * 90 + 90] = a; cb[:one, i * 45:i * 45 + 45] = b; cr[:one, i * 45:i * 45 + 45] = c
y[one:two] = rng.integers(16, 236, (two - one, W))
for plane in cb, cr: plane[one:two] = rng.integers(16, 241, (two - one, W // 2))
y[two:three] = 16 + X[two:three] * 219 // 719
y[three:] = np.where((X[three:] + Y[three:]) % 7 == 0, 235, 40)
y[0] = y[-1] = 235; y[:, 0] = y[:, -1] = 235
blanked = np.zeros((H, W), dtype=bool)
blanked[two - 40:two - 20, 100:180] = True        # games blank parts of the picture: black
y[blanked] = 16
cb[blanked[:, ::2]] = 128; cr[blanked[:, ::2]] = 128

def byte_pair(row, column):
    return int(y[row, column]), int((cr if column & 1 else cb)[row, column // 2])
lines = []
for line in range(mode.halves // 2):
    field = sum(line >= first - 5 for first in mode.first_lines) - 1
    field_row = line - mode.first_lines[field]
    row = field_row * mode.fields + field
    counts = field >= 0 and 0 <= field_row < H // mode.fields
    for point in range(mode.points):
        half = line * 2 + (point >= mode.points // 2)
        column = point - mode.first_point
        select = (column & 1) << 8
        if counts and 0 <= column < W and not blanked[row, column]:
            bright, color = byte_pair(row, column)
        else:
            synced = any(start <= half < start + mode.sync_halves for start in mode.syncs)
            even = mode.fields == 2 and half >= mode.halves // 2
            bright = 0
            color = (0x80 | (0 if point < 62 else 0x10) | (0 if synced else 0x20) | (0x40 if even else 0)
                     | (mode.points == 864) << 1 | (mode.bytes == 2))
        if mode.bytes == 2: lines += [select | bright, select | color]
        else:                           # the bytes that mean nothing are noise
            a, b = (select | int(v) for v in rng.integers(0, 256, 2))
            lines += [select | bright, a, select | color, b]
assert len(lines) == mode.size
open("port.hex", "w", newline="\n").write("\n".join("%03x" % v for v in lines) + "\n")

def sharp(plane):                       # each of the 1080 lines is the mean of the rows it covers
    out = np.zeros((1080, plane.shape[1]))
    for o in range(1080):
        top, bottom = o * H / 1080, (o + 1) * H / 1080
        for row in range(int(top), min(int(np.ceil(bottom - 1e-9)), H)):
            out[o] += plane[row] * (min(bottom, row + 1) - max(top, row)) * 1080 / H
    return out
def between(plane, first, step):        # each line is a mix of the rows above and below it, in 16ths; rows first, first + step...
    rows = plane[first::step]; out = np.zeros((1080, plane.shape[1]))
    for o in range(1080):
        place = ((o + 0.5) * H / 1080 - 0.5 - first) / step
        above = int(np.floor(place)); share = np.floor((place - above) * 16 + 0.5) / 16
        out[o] = rows[max(above, 0)] * (1 - share) + rows[min(above + 1, len(rows) - 1)] * share
    return out
def full_color(plane):                  # a color for each column: its own, or the mean of both neighbours
    after = np.concatenate([plane[:, 1:], plane[:, -1:]], axis=1)
    out = np.zeros((plane.shape[0], W)); out[:, ::2] = plane; out[:, 1::2] = (plane + after) / 2
    return out
def screen(taller):
    yy, bb, rr = taller(y), full_color(taller(cb)), full_color(taller(cr))
    yy, bb, rr = (yy - 16) * 255 / 219, (bb - 128) * 255 / 224, (rr - 128) * 255 / 224
    rgb = np.stack([yy + 1.402 * rr, yy - 0.714136 * rr - 0.344136 * bb, yy + 1.772 * bb], axis=-1)
    expected = np.zeros((1080, 1920, 3), dtype=np.float32)
    expected[:, 240:1680] = np.repeat(np.clip(rgb, 0, 255), 2, axis=1)
    return expected
# two pictures in a row: the same one, or both fields
if mode.fields == 2: shown = [screen(lambda p: between(p, 0, 2)), screen(lambda p: between(p, 1, 2))]
else: shown = [screen((lambda p: between(p, 0, 1)) if smooth else sharp)]
np.save("expected.npy", np.stack(shown))
