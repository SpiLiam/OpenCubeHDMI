# SPDX-FileCopyrightText: 2026 SpiLiam
# SPDX-License-Identifier: CERN-OHL-S-2.0
# Source: https://github.com/SpiLiam/OpenCubeHDMI
"""Plays the console: writes one 480p picture as the bytes of the digital port, and what the screen should then show.

The expected picture is worked out from the definition (areas, means, BT.601), not from the way the chip does it.
"""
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

lines = []
for line in range(525):
    row = line - 36
    for point in range(858):
        column = point - 122
        select = (point & 1) << 8
        if 0 <= row < H and 0 <= column < W and not blanked[row, column]:
            color = (cr if column & 1 else cb)[row, column // 2]
            lines += [select | int(y[row, column]), select | int(color)]
        else:
            flags = 0x81 | (0 if point < 62 else 0x10) | (0 if line < 6 else 0x20)
            lines += [select, select | flags]
open("port.hex", "w").write("\n".join("%03x" % v for v in lines) + "\n")

def taller(plane):                      # each of the 1080 lines is the mean of the rows it covers
    out = np.zeros((1080, plane.shape[1]))
    for o in range(1080):
        top, bottom = o * 4 / 9, (o + 1) * 4 / 9
        for row in range(int(top), min(int(np.ceil(bottom - 1e-9)), H)):
            out[o] += plane[row] * (min(bottom, row + 1) - max(top, row)) * 9 / 4
    return out
def full_color(plane):                  # a color for each column: its own, or the mean of both neighbours
    after = np.concatenate([plane[:, 1:], plane[:, -1:]], axis=1)
    out = np.zeros((plane.shape[0], W)); out[:, ::2] = plane; out[:, 1::2] = (plane + after) / 2
    return out
yy, bb, rr = taller(y), full_color(taller(cb)), full_color(taller(cr))
yy, bb, rr = (yy - 16) * 255 / 219, (bb - 128) * 255 / 224, (rr - 128) * 255 / 224
rgb = np.stack([yy + 1.402 * rr, yy - 0.714136 * rr - 0.344136 * bb, yy + 1.772 * bb], axis=-1)
expected = np.zeros((1080, 1920, 3))
expected[:, 240:1680] = np.repeat(np.clip(rgb, 0, 255), 2, axis=1)
np.save("expected.npy", expected.astype(np.float32))
