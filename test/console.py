# SPDX-FileCopyrightText: 2026 SpiLiam
# SPDX-License-Identifier: CERN-OHL-S-2.0
# Source: https://github.com/SpiLiam/OpenCubeHDMI
"""Plays the console: writes one 480p picture, or two 480i fields, as the bytes of the digital port, and what the screen should then show.

The expected picture is worked out from the definition (areas, means, BT.601), not from the way the chip does it.
"""
import sys
import numpy as np
W, H = 720, 480
rng = np.random.default_rng(1)
y = np.zeros((H, W)); cb = np.full((H, W // 2), 128.0); cr = cb.copy()
X, Y = np.meshgrid(np.arange(W), np.arange(H))
# bars at the top, noise in the middle (nothing can be shifted there unseen), then a ramp and one-point lines
bars = [(235, 128, 128), (210, 16, 146), (170, 166, 16), (145, 54, 34), (106, 202, 222), (81, 90, 240), (41, 240, 110), (16, 128, 128)]
for i, (a, b, c) in enumerate(bars):
    y[:120, i * 90:i * 90 + 90] = a; cb[:120, i * 45:i * 45 + 45] = b; cr[:120, i * 45:i * 45 + 45] = c
y[120:300] = rng.integers(16, 236, (180, W)); cb[120:300] = rng.integers(16, 241, (180, W // 2)); cr[120:300] = rng.integers(16, 241, (180, W // 2))
y[300:380] = 16 + X[300:380] * 219 // 719
y[380:] = np.where((X[380:] + Y[380:]) % 7 == 0, 235, 40)
y[0] = y[-1] = 235; y[:, 0] = y[:, -1] = 235
blanked = np.zeros((H, W), dtype=bool)
blanked[200:220, 100:180] = True        # games blank parts of the picture: black
y[blanked] = 16
cb[blanked[:, ::2]] = 128; cr[blanked[:, ::2]] = 128

mode = sys.argv[1]                      # 480p, smooth or 480i
def byte_pair(row, column):
    return int(y[row, column]), int((cr if column & 1 else cb)[row, column // 2])
lines = []
if mode != "480i":
    for line in range(525):
        row = line - 36
        for point in range(858):
            column = point - 122
            select = (point & 1) << 8
            if 0 <= row < H and 0 <= column < W and not blanked[row, column]:
                lines += [select | v for v in byte_pair(row, column)]
            else:
                flags = 0x81 | (0 if point < 62 else 0x10) | (0 if line < 6 else 0x20)
                lines += [select, select | flags]
else:                                   # two fields of 262 1/2 lines; the bytes that mean nothing are noise
    for line in range(525):
        for point in range(858):
            half = line * 2 + (point >= 429)
            second = line >= 263
            field_row = line - (281 if second else 18)
            row = field_row * 2 + second
            column = point - 119
            select = (point + 1 & 1) << 8
            a, b = (select | int(v) for v in rng.integers(0, 256, 2))
            if 0 <= field_row < 240 and 0 <= column < W and not blanked[row, column]:
                bright, color = byte_pair(row, column)
            else:
                synced = half < 6 or 525 <= half < 531
                bright, color = 0, 0x80 | (0 if point < 62 else 0x10) | (0 if synced else 0x20) | (0x40 if half >= 525 else 0)
            lines += [select | bright, a, select | color, b]
open("port.hex", "w").write("\n".join("%03x" % v for v in lines) + "\n")

def sharp(plane):                       # each of the 1080 lines is the mean of the rows it covers
    out = np.zeros((1080, plane.shape[1]))
    for o in range(1080):
        top, bottom = o * 4 / 9, (o + 1) * 4 / 9
        for row in range(int(top), min(int(np.ceil(bottom - 1e-9)), H)):
            out[o] += plane[row] * (min(bottom, row + 1) - max(top, row)) * 9 / 4
    return out
def between(plane, first, step):        # each line is a mix of the rows above and below it, in 16ths; rows first, first + step...
    rows = plane[first::step]; out = np.zeros((1080, plane.shape[1]))
    for o in range(1080):
        place = ((o + 0.5) * 4 / 9 - 0.5 - first) / step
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
np.save("expected.npy", np.stack({
    "480p": lambda: [screen(sharp)], "smooth": lambda: [screen(lambda p: between(p, 0, 1))],
    "480i": lambda: [screen(lambda p: between(p, 0, 2)), screen(lambda p: between(p, 1, 2))]}[mode]()))
