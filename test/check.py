# SPDX-FileCopyrightText: 2026 SpiLiam
# SPDX-License-Identifier: CERN-OHL-S-2.0
# Source: https://github.com/SpiLiam/OpenCubeHDMI
"""Decodes the wire as a television would, from the HDMI rules alone, and checks everything. check.py [MODE]"""
import sys
import numpy as np
from modes import MODES

console = len(sys.argv) > 1              # the signal comes from bench_cube, else from bench
mode = MODES[sys.argv[1] if console else "480p"]
H, V, REMAINDER = mode.h, mode.v, mode.remainder

raw = np.array([int(line, 16) for line in open("wire.txt")], dtype=np.int64)
lanes = [raw & 0x3FF, (raw >> 12) & 0x3FF, (raw >> 24) & 0x3FF]
CONTROL = {0b1101010100: 0, 0b0010101011: 1, 0b0101010100: 2, 0b1010101011: 3}
TERC = [0b1010011100, 0b1001100011, 0b1011100100, 0b1011100010, 0b0101110001, 0b0100011110, 0b0110001110, 0b0100111100,
        0b1011001100, 0b0100111001, 0b0110011100, 0b1011000110, 0b1010001110, 0b1001110001, 0b0101100011, 0b1011000011]
ctl = np.full(1024, -1); terc = np.full(1024, -1); color = np.zeros(1024, dtype=np.int64); ones = np.zeros(1024, dtype=np.int64)
for word, value in CONTROL.items(): ctl[word] = value
for value, word in enumerate(TERC): terc[word] = value
for word in range(1024):
    q = word & 255
    if word >> 9: q ^= 255
    out = q & 1
    for i in range(1, 8):
        bit = (q >> i ^ q >> (i - 1)) & 1
        out |= (bit if word >> 8 & 1 else bit ^ 1) << i
    color[word], ones[word] = out, bin(word).count("1")
c = [ctl[l] for l in lanes]
control = (c[0] >= 0) & (c[1] >= 0) & (c[2] >= 0)
problems = []
def check(ok, text):
    print("ok  " if ok else "BAD ", text)
    if not ok: problems.append(text)

# periods, from preambles and guards only
n = len(raw); kind = np.zeros(n, dtype=np.int8)  # 0 control, 1 picture, 2 island
hs = np.zeros(n, dtype=np.int8); vs = np.zeros(n, dtype=np.int8)
i = 0; islands = []; starts = []; bad = 0
edges = np.flatnonzero(~control)
i = edges[0]
while i < n:
    pre = (c[1][i - 1], c[2][i - 1]) if i >= 8 else None
    j = i
    if pre == (1, 1):
        if not all((c[1][i - 8:i] == 1) & (c[2][i - 8:i] == 1)): bad += 1
        length = 2 + 64 + 2
        for k in (i, i + 1, i + 66, i + 67):
            if k < n and (lanes[1][k] != 0b0100110011 or lanes[2][k] != 0b0100110011 or terc[lanes[0][k]] < 12): bad += 1
        islands.append(i + 2); kind[i:i + length] = 2; j = i + length
    elif pre == (1, 0):
        if not all((c[1][i - 8:i] == 1) & (c[2][i - 8:i] == 0)): bad += 1
        for k in (i, i + 1):
            if (lanes[0][k], lanes[1][k], lanes[2][k]) != (0b1011001100, 0b0100110011, 0b1011001100): bad += 1
        starts.append(i + 2); kind[i:i + 2] = 3; kind[i + 2:i + 1922] = 1; j = i + 1922
    elif i > 3000:
        bad += 1; j = i + 1
    else:  # before the first preamble
        while j < n and not control[j]: j += 1
    if j < n and not control[j]: bad += 1
    rest = np.searchsorted(edges, j)
    if rest >= len(edges): break
    i = edges[rest]
check(bad == 0, f"periods, preambles and guards ({len(starts)} picture lines, {len(islands)} islands)")

sync = np.where(control, c[0], np.where(kind == 2, terc[lanes[0]] & 3, 0))
hs = sync & 1; vs = sync >> 1 & 1
rise = np.flatnonzero((hs[1:] == 1) & (hs[:-1] == 0)) + 1; fall = np.flatnonzero((hs[1:] == 0) & (hs[:-1] == 1)) + 1
check(set(np.diff(rise)) <= ({H, H + 1} if REMAINDER > 1 else {H}), f"{H} clocks a line, or one more")
check(set(fall[1:] - rise[:len(fall) - 1]) <= {44} or set((fall - rise[:len(fall)])[:-1]) == {44}, "44 clocks of horizontal sync")
vrise = np.flatnonzero((vs[1:] == 1) & (vs[:-1] == 0)) + 1; vfall = np.flatnonzero((vs[1:] == 0) & (vs[:-1] == 1)) + 1
pictures = np.diff(vrise)
check(len(pictures) and all(abs(pictures - H * V - REMAINDER) < 2.5), f"{V} lines a picture, plus {[int(p) - H * V for p in pictures]} clocks for {REMAINDER:.2f}")
check(set(vfall - vrise[:len(vfall)]) == {H * 5} and set(vrise) <= set(rise), "5 lines of vertical sync, starting with the horizontal one")
starts = np.array(starts)
following = np.searchsorted(rise, starts[:-1])
check(all(rise[following] - starts[:-1] == H - 192), f"picture placed {H - 192} clocks before the sync")

seconds = starts[np.flatnonzero(np.diff(starts) > H + 1) + 1]
tops = [starts[0], seconds[0]] if console else [seconds[0]]
expected = np.load("expected.npy") if console else None
order = []
for first in tops:
    rows = [first + H * r for r in range(1080)]
    if rows[-1] + 1920 > n: check(False, "a whole picture"); continue
    picture = np.stack([np.stack([color[lanes[k][s:s + 1920]] for k in (2, 1, 0)], axis=-1) for s in rows]).astype(np.uint8)
    open("picture%d.ppm" % len(order), "wb").write(b"P6 1920 1080 255\n" + picture.tobytes())
    if console:
        gaps = [np.abs(picture - e) for e in expected]
        order.append(int(np.argmin([g.mean() for g in gaps]))); gap = gaps[order[-1]]
        check(gap.max() <= 4, f"every point as expected, within {gap.max():.1f} of 255 (mean {gap.mean():.2f})")
        continue
    order.append(0)
    check((picture[0] == 255).all() and (picture[-1] == 255).all() and (picture[:, 0] == 255).all() and (picture[:, -1] == 255).all(), "white border on the four sides")
    check([tuple(picture[100, 120 + 240 * b] // 255) for b in range(8)] ==
          [(1, 1, 1), (1, 1, 0), (0, 1, 1), (0, 1, 0), (1, 0, 1), (1, 0, 0), (0, 0, 1), (0, 0, 0)], "colour bars")
if console: check(len(set(order)) == len(expected), "both fields, one after the other" if len(expected) == 2 else "two pictures alike")
# direct current balance during the picture
worst = 0
for s in rows[::40]:
    for l in lanes: worst = max(worst, abs(np.cumsum(2 * ones[l[s:s + 1920]] - 10)).max())
check(worst <= 20, f"balance of ones and zeros within {worst}")

def ecc(bits):
    e = 0
    for b in bits: e = (e >> 1) ^ (0x83 if (e ^ b) & 1 else 0)
    return e
kinds = {}; samples = []; wrong = 0; frame = None; status = []; clocks = []; codes = set()
for at in islands:
    if at + 64 > n: break
    words = [terc[l[at:at + 64]] for l in lanes]
    if min(w.min() for w in words) < 0: wrong += 1; continue
    if list(words[0] >> 3 & 1) != [0] + [1] * 63: wrong += 1
    for p in (0, 32):
        w = [x[p:p + 32] for x in words]
        head = [int(b) for b in w[0] >> 2 & 1]
        subs = [[int(b) for t in range(32) for b in (w[1][t] >> k & 1, w[2][t] >> k & 1)] for k in range(4)]
        number = lambda bits: sum(b << i for i, b in enumerate(bits))
        if ecc(head[:24]) != number(head[24:]) or any(ecc(s[:56]) != number(s[56:]) for s in subs): wrong += 1; continue
        hb = [number(head[i:i + 8]) for i in (0, 8, 16)]; body = [[number(s[i:i + 8]) for i in range(0, 56, 8)] for s in subs]
        kinds[hb[0]] = kinds.get(hb[0], 0) + 1
        if hb[0] == 2 and hb[1] & 1:
            b = body[0]; tail = b[6]
            for side in (0, 1):
                data = number([bit for v in b[side * 3:side * 3 + 3] for bit in ((v >> i) & 1 for i in range(8))])
                if bin(data).count("1") + bin(tail >> 4 * side & 15).count("1") & 1: wrong += 1
            samples.append((b[1] | b[2] << 8, b[4] | b[5] << 8))
            if hb[2] & 16: frame = 0
            elif frame is not None: frame = (frame + 1) % 192
            if frame is not None: status.append((frame, tail >> 2 & 1, tail >> 6 & 1))
        if hb[0] == 1:
            b = body[0]; clocks.append(((b[1] & 15) << 16 | b[2] << 8 | b[3], (b[4] & 15) << 16 | b[5] << 8 | b[6]))
            if any(x != b for x in body): wrong += 1
        if hb[0] in (0x82, 0x84):
            data = [v for s in body for v in s]
            if (sum(hb) + sum(data[:hb[2] + 1])) & 255: wrong += 1
            if hb[0] == 0x82: codes.add(data[4])
            print("     information packet %02x:" % hb[0], " ".join("%02x" % v for v in data[:14]))
check(wrong == 0, f"every packet: correction codes, sums and parity ({kinds})")
sent = [tuple(int(v, 16) for v in line.split()) for line in open("sound.txt")]
skip = sent.index(samples[0]) if console and samples[0] in sent else 0
check(samples == sent[skip:skip + len(samples)] and (console or len(sent) - len(samples) <= 2), f"{len(samples)} sound samples, none lost or repeated")
if console: check(all(abs(c - 148351.6) < 3 and k == 6144 for c, k in clocks), f"sound clock figures {sorted(set(clocks))}")
else: check(set(clocks) == {(148750, 6144)}, "sound clock figures")
rate = len(samples) / (n / 148.3516e6) if console else len(sent) / (n / 148.75e6)
check(abs(rate - 48000) < 60, f"{rate:.0f} samples a second")
check(all(l == r == (f in (2, 25, 33)) for f, l, r in status) and len({f for f, _, _ in status}) == 192, "channel status over 192 samples")
check(0x82 in kinds and 0x84 in kinds and codes == {mode.code}, f"picture and sound information present, picture code {codes}")
sys.exit(bool(problems))
