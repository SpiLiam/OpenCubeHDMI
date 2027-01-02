# SPDX-FileCopyrightText: 2026 SpiLiam
# SPDX-License-Identifier: CERN-OHL-S-2.0
# Source: https://github.com/SpiLiam/OpenCubeHDMI
"""Plays the console: writes one picture, or two fields, as the bytes of the digital port, and what the screen should then
show. console.py MODE [smooth] [720p|1080p|1440p]
console.py MODE rows: two pictures or fields whose colors give the number of each row, for bench_live.
console.py MODE stripes: every row has one color, another one than its neighbors, for level.py.

The expected picture is worked out from the definition (areas, means, BT.601), not from the way the chip does it.
"""
import sys
import numpy as np
from modes import MODES, RESOLUTIONS

mode = MODES[sys.argv[1]]
smooth = "smooth" in sys.argv[2:]
numbered = "rows" in sys.argv[2:]
stripes = "stripes" in sys.argv[2:]
res_name = next((a for a in sys.argv[2:] if a in RESOLUTIONS), "1080p")
res = RESOLUTIONS[res_name]
W, H = 720, mode.rows
TW, TH = res.target_w, res.target_h

rng = np.random.default_rng(1)
y = np.zeros((H, W)); cb = np.full((H, W // 2), 128.0); cr = cb.copy()
X, Y = np.meshgrid(np.arange(W), np.arange(H))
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
blanked[two - 40:two - 20, 100:180] = True
y[blanked] = 16
cb[blanked[:, ::2]] = 128; cr[blanked[:, ::2]] = 128
if numbered:            # no row between two others of the same side: pre_filter leaves these colors alone
    number = np.arange(H) // mode.fields
    y[:] = 128; blanked[:] = False
    cb[:] = (16 + number % 220)[:, None]
    cr[:] = (20 + 60 * (number // 220) + 12 * (np.arange(H) % mode.fields))[:, None]

if stripes:
    blanked[:] = False
    for plane in y, cb, cr: plane[:] = rng.integers(40, 216, H)[:, None]


def byte_pair(row, column):
    return int(y[row, column]), int((cr if column & 1 else cb)[row, column // 2])


lines = []
pictures = 2 if numbered and mode.fields == 1 else 1
for line in range(mode.halves // 2 * pictures):
    if line == mode.halves // 2: cr += 12
    line %= mode.halves // 2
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
        if mode.bytes == 2:
            lines += [select | bright, select | color]
        else:
            a, b = (select | int(v) for v in rng.integers(0, 256, 2))
            lines += [select | bright, a, select | color, b]
assert len(lines) == mode.size * pictures
open("port.hex", "w", newline="\n").write("\n".join("%03x" % v for v in lines) + "\n")
if numbered: sys.exit()


def sharp_v(plane):
    out = np.zeros((TH, plane.shape[1]))
    for o in range(TH):
        top, bottom = o * H / TH, (o + 1) * H / TH
        for row in range(int(top), min(int(np.ceil(bottom - 1e-9)), H)):
            out[o] += plane[row] * (min(bottom, row + 1) - max(top, row)) * TH / H
    return out


def between_v(plane, first, step):
    rows = plane[first::step]; out = np.zeros((TH, plane.shape[1]))
    for o in range(TH):
        place = ((o + 0.5) * H / TH - 0.5 - first) / step
        above = int(np.floor(place)); share = np.floor((place - above) * 16 + 0.5) / 16
        out[o] = rows[max(above, 0)] * (1 - share) + rows[min(above + 1, len(rows) - 1)] * share
    return out


def widen_h(plane, use_smooth):
    # Matches enlarge.v horizontal resampling: 720 columns -> target_w (960, 1440, or 1920)
    if TW == 1440 and not use_smooth:
        return np.repeat(plane, 2, axis=1)
    out = np.zeros((plane.shape[0], TW))
    ratio = W / TW
    for o in range(TW):
        if use_smooth:
            place = (o + 0.5) * ratio - 0.5
            left = int(np.floor(place))
            share = np.floor((place - left) * 16 + 0.5) / 16
        else:
            top, bottom = o * ratio, (o + 1) * ratio
            left = int(np.floor(top))
            if int(np.floor(bottom - 1e-9)) == left:
                share = 0.0
            else:
                share = (bottom - (left + 1)) / ratio
                share = np.floor(share * 16 + 0.5) / 16
        l_idx = max(0, min(W - 1, left))
        r_idx = max(0, min(W - 1, left + 1))
        out[:, o] = plane[:, l_idx] * (1 - share) + plane[:, r_idx] * share
    return out


def full_color(plane):
    after = np.concatenate([plane[:, 1:], plane[:, -1:]], axis=1)
    out = np.zeros((plane.shape[0], W)); out[:, ::2] = plane; out[:, 1::2] = (plane + after) / 2
    return out


def screen(taller):
    yy, bb, rr = taller(y), full_color(taller(cb)), full_color(taller(cr))
    yy = widen_h(yy, smooth)
    bb = widen_h(bb, smooth)
    rr = widen_h(rr, smooth)
    yy, bb, rr = (yy - 16) * 255 / 219, (bb - 128) * 255 / 224, (rr - 128) * 255 / 224
    rgb = np.stack([yy + 1.402 * rr, yy - 0.714136 * rr - 0.344136 * bb, yy + 1.772 * bb], axis=-1)
    expected = np.zeros((res.h, res.w, 3), dtype=np.float32)
    expected[:, res.x_off:res.x_off + TW] = np.clip(rgb, 0, 255)
    return expected


if mode.fields == 2:
    shown = [screen(lambda p: between_v(p, 0, 2)), screen(lambda p: between_v(p, 1, 2))]
else:
    shown = [screen((lambda p: between_v(p, 0, 1)) if smooth else sharp_v)]
np.save("expected.npy", np.stack(shown))
