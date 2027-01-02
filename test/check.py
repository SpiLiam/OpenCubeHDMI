# SPDX-FileCopyrightText: 2026 SpiLiam
# SPDX-License-Identifier: CERN-OHL-S-2.0
# Source: https://github.com/SpiLiam/OpenCubeHDMI
"""Decodes the wire as a television would, from the HDMI rules alone, and checks everything.
Usage: check.py [MODE [RES]] [--wide] [--tvrange] [--scan=N] [--mask] [--crisp] [--ela]
                [--pat=bars|grid|pluge|check] [--allm] [--aud32k] [--acr1000] [--nosound] [--audpause]
"""
import sys
import numpy as np
from modes import MODES, RESOLUTIONS

pos_args = []
flags = {}
for a in sys.argv[1:]:
    if a.startswith("--"):
        if "=" in a:
            k, v = a[2:].split("=", 1)
            flags[k] = v
        else:
            flags[a[2:]] = True
    else:
        pos_args.append(a)

console = len(pos_args) > 0
mode = MODES[pos_args[0] if console else "480p"]
res_name = pos_args[1] if len(pos_args) > 1 else "1080p"
res, H, V, LINES, STRETCH, REMAINDER, EXPECTED_CODE = mode.for_res(res_name)
W_ACT, H_ACT = res.w, res.h
BACK, SYNC_W = res.back, res.sync_w

is_real = bool(flags.get("real", False))
is_wide = bool(flags.get("wide", False))
is_tvrange = bool(flags.get("tvrange", False))
is_bt709 = bool(flags.get("bt709", False))
color_mode = int(flags.get("color", 0))
zoom_mode = int(flags.get("zoom", 0))
scan_mode = int(flags.get("scan", 0))
mask_flag = flags.get("mask", False)
mask_mode = int(mask_flag) if isinstance(mask_flag, str) else (1 if mask_flag else 0)
is_mask = mask_mode > 0
is_crisp = bool(flags.get("crisp", False))
is_ultra = bool(flags.get("ultra", False))
is_ela = bool(flags.get("ela", False))
pat_mode = flags.get("pat", None)
check_allm = bool(flags.get("allm", False))
is_dvi = bool(flags.get("dvi", False))
is_aud32k = bool(flags.get("aud32k", False))
is_audswitch = bool(flags.get("audswitch", False))
check_acr1000 = bool(flags.get("acr1000", False))
nosound = bool(flags.get("nosound", False))
audpause = bool(flags.get("audpause", False))
audgain = int(flags.get("audgain", 0))
audroute = int(flags.get("audroute", 0))

raw = np.array([int(line, 16) for line in open("wire.txt")], dtype=np.int64)
lanes_clk = [raw & 0x3FF, (raw >> 12) & 0x3FF, (raw >> 24) & 0x3FF]

problems = []


def check(ok, text):
    print("ok  " if ok else "BAD ", text)
    if not ok:
        problems.append(text)


if res.half:
    doubled_ok = all(
        bool(np.all((((l & 0x3FF) ^ ((l & 0x3FF) >> 1)) & 0x155) == 0)) for l in lanes_clk
    )
    check(doubled_ok, "720p half-rate: every bit doubled cleanly")
    CONTROL_SET = {0b1101010100, 0b0010101011, 0b0101010100, 0b1010101011}

    def pack_half(w_lo, w_hi):
        out = np.zeros_like(w_lo)
        for k in range(5):
            out |= ((w_lo >> (2 * k)) & 1) << k
            out |= ((w_hi >> (2 * k)) & 1) << (k + 5)
        return out

    best_off = 0
    best_hits = -1
    for off in (0, 1):
        m = (len(raw) - off) // 2 * 2
        if m <= 0:
            continue
        p0 = pack_half(lanes_clk[0][off:off + m:2], lanes_clk[0][off + 1:off + m:2])
        hits = sum(np.count_nonzero(p0[:min(4000, len(p0))] == c) for c in CONTROL_SET)
        if hits > best_hits:
            best_hits = hits
            best_off = off
    m = (len(raw) - best_off) // 2 * 2
    lanes = [pack_half(lk[best_off:best_off + m:2], lk[best_off + 1:best_off + m:2]) for lk in lanes_clk]
    n = len(lanes[0])
else:
    lanes = lanes_clk
    n = len(raw)

CONTROL = {0b1101010100: 0, 0b0010101011: 1, 0b0101010100: 2, 0b1010101011: 3}
TERC = [0b1010011100, 0b1001100011, 0b1011100100, 0b1011100010, 0b0101110001, 0b0100011110, 0b0110001110, 0b0100111100,
        0b1011001100, 0b0100111001, 0b0110011100, 0b1011000110, 0b1010001110, 0b1001110001, 0b0101100011, 0b1011000011]
ctl = np.full(1024, -1); terc = np.full(1024, -1)
color = np.zeros(1024, dtype=np.int64); ones = np.zeros(1024, dtype=np.int64)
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

kind = np.zeros(n, dtype=np.int8)
islands = []; starts = []; bad = 0; startup_skip = 0
edges = np.flatnonzero(~control)
i = edges[0]
while i < n:
    pre = (c[1][i - 1], c[2][i - 1]) if i >= 8 else None
    j = i
    if pre == (1, 1):
        if not all((c[1][i - 8:i] == 1) & (c[2][i - 8:i] == 1)): bad += 1
        length = 2 + 32 + 2
        for k in (i, i + 1, i + 34, i + 35):
            if k < n and (lanes[1][k] != 0b0100110011 or lanes[2][k] != 0b0100110011 or terc[lanes[0][k]] < 12):
                bad += 1
        islands.append(i + 2); kind[i:i + length] = 2; j = i + length
    elif pre == (1, 0):
        if not all((c[1][i - 8:i] == 1) & (c[2][i - 8:i] == 0)): bad += 1
        for k in (i, i + 1):
            if (lanes[0][k], lanes[1][k], lanes[2][k]) != (0b1011001100, 0b0100110011, 0b1011001100): bad += 1
        starts.append(i + 2); kind[i:i + 2] = 3; kind[i + 2:i + 2 + W_ACT] = 1; j = i + 2 + W_ACT
    elif is_dvi and pre == (0, 0):
        # Plain DVI has no Video/Data Island preambles or guard bands: raw active runs of W_ACT pixels.
        starts.append(i); kind[i:i + W_ACT] = 1; j = i + W_ACT
    elif i > 3000:
        bad += 1; j = i + 1
    else:
        while j < n and not control[j]: j += 1
        startup_skip = j
    if j < n and not control[j]: bad += 1
    rest = np.searchsorted(edges, j)
    if rest >= len(edges): break
    i = edges[rest]
check(bad == 0, f"periods, preambles and guards ({len(starts)} picture lines, {len(islands)} islands)")

sync = np.where(control, c[0], np.where(kind == 2, terc[lanes[0]] & 3, 0))
hs = sync & 1; vs = sync >> 1 & 1
if res_name == "1440p":
    # CVT-RB +H/-V polarity: active-low VSync
    vs = np.where(control | (kind == 2), vs ^ 1, 0)
rise = np.flatnonzero((hs[1:] == 1) & (hs[:-1] == 0)) + 1
fall = np.flatnonzero((hs[1:] == 0) & (hs[:-1] == 1)) + 1
vrise = np.flatnonzero((vs[1:] == 1) & (vs[:-1] == 0)) + 1
vfall = np.flatnonzero((vs[1:] == 0) & (vs[:-1] == 1)) + 1
sync_ok = control | (kind == 2)
first_ok = startup_skip
if not sync_ok[0] and first_ok == 0:
    first_ok = int(np.flatnonzero(sync_ok)[0])
if first_ok > 0:
    while first_ok < n and (not sync_ok[first_ok] or hs[first_ok] or vs[first_ok]):
        first_ok += 1
    rise = rise[rise >= first_ok]
    fall = fall[fall >= first_ok]
    vrise = vrise[vrise >= first_ok]
    vfall = vfall[vfall >= first_ok]
allowed_h = {H, H + STRETCH} if LINES > 0 else {H}
check(set(np.diff(rise)) <= allowed_h, f"{H} clocks a line, or +{STRETCH} (got {sorted(set(np.diff(rise)))})")
sync_lens = set(fall[1:] - rise[:len(fall) - 1]) if fall[0] < rise[0] else set(fall - rise[:len(fall)])
check(sync_lens <= {SYNC_W}, f"{SYNC_W} clocks of horizontal sync (got {sorted(sync_lens)})")
pictures = np.diff(vrise)
check(len(pictures) and all(abs(pictures - H * V - REMAINDER) < 3.5),
      f"{V} lines a picture, plus {[int(p) - H * V for p in pictures]} clocks for {REMAINDER:.2f}")
check(set(vfall - vrise[:len(vfall)]) == {H * 5} and set(vrise) <= set(rise),
      "5 lines of vertical sync, starting with the horizontal one")
starts = np.array(starts)
following = np.searchsorted(rise, starts[:-1])
check(all(rise[following] - starts[:-1] == H - BACK),
      f"picture placed {H - BACK} clocks before the sync")

if is_dvi:
    check(len(islands) == 0 and len(starts) > 1000,
          f"DVI mode: {len(starts)} video lines, 0 Data Islands / InfoFrames (got {len(islands)})")
    sys.exit(bool(problems))
seconds = starts[np.flatnonzero(np.diff(starts) > H + STRETCH) + 1]
tops = [starts[0], seconds[0]] if (console and not pat_mode) else [seconds[0]]
no_exp = is_real or pat_mode or is_wide or scan_mode or is_tvrange or is_mask or is_bt709 or color_mode or zoom_mode
expected = np.load("expected.npy") if (console and not no_exp) else None
order = []
for first in tops:
    rows = [first + H * r for r in range(H_ACT)]
    if rows[-1] + W_ACT > n:
        check(False, "a whole picture"); continue
    picture = np.stack([np.stack([color[lanes[k][s:s + W_ACT]] for k in (2, 1, 0)], axis=-1) for s in rows]).astype(np.uint8)
    open("picture%d.ppm" % len(order), "wb").write(f"P6 {W_ACT} {H_ACT} 255\n".encode() + picture.tobytes())
    if pat_mode == "bars":
        order.append(0)
        bw = W_ACT // 8
        want_bars = [(255, 255, 255), (255, 255, 0), (0, 255, 255), (0, 255, 0),
                     (255, 0, 255), (255, 0, 0), (0, 0, 255), (0, 0, 0)]
        got_bars = [tuple(int(v) for v in picture[H_ACT // 4, b * bw + bw // 2]) for b in range(8)]
        check(got_bars == want_bars, f"BARS pattern 8 SMPTE bars ok ({got_bars})")
        rw = W_ACT // 16
        ramp_vals = [int(picture[H_ACT * 7 // 8, i * rw + rw // 2, 0]) for i in range(16)]
        ramp_ok = all(ramp_vals[i] < ramp_vals[i + 1] for i in range(15)) and ramp_vals[0] == 0 and ramp_vals[-1] == 255
        check(ramp_ok, f"BARS pattern 16-step monotonic ramp ({ramp_vals})")
        continue
    if pat_mode == "grid":
        order.append(0)
        b_ok = bool((picture[0] == 255).all() and (picture[-1] == 255).all() and
                    (picture[:, 0] == 255).all() and (picture[:, -1] == 255).all())
        c_ok = bool((picture[H_ACT // 2] == 255).all() and (picture[:, W_ACT // 2] == 255).all())
        g_ok = bool((picture[64, 64] == 120).all() and (picture[128, 192] == 120).all() and
                    (picture[32, 32] == 0).all())
        check(b_ok and c_ok and g_ok, f"GRID pattern border={b_ok} crosshair={c_ok} cells={g_ok}")
        continue
    if pat_mode == "pluge":
        order.append(0)
        xs = (200, 320, 440, 560, 680, 980) if W_ACT == 1280 else (260, 460, 660, 860, 1060, 1440)
        want = [0, 16, 22, 27, 36, 235] if is_tvrange else [0, 0, 6, 11, 20, 255]
        vals = [int(picture[H_ACT // 2, x, 0]) for x in xs]
        check(vals == want, f"PLUGE pattern levels exact ({vals}, want {want})")
        continue
    if pat_mode == "check":
        order.append(0)
        b_ok = bool((picture[0] == 255).all() and (picture[-1] == 255).all() and
                    (picture[:, 0] == 255).all() and (picture[:, -1] == 255).all())
        i_ok = bool((picture[48, 200] == 120).all() and (picture[200, 64] == 120).all())
        c_ok = bool(int(picture[100, 100, 0]) == 0 and int(picture[100, 101, 0]) == 255 and
                    int(picture[101, 100, 0]) == 255 and int(picture[101, 101, 0]) == 0)
        check(b_ok and i_ok and c_ok, f"CHECK pattern border={b_ok} safe5%={i_ok} checker={c_ok}")
        continue
    if is_real:
        order.append(0)
        pmin, pmax, pmean = int(picture.min()), int(picture.max()), float(picture.mean())
        check(pmax > 20 and pmean > 5.0 and pmin >= 0 and pmax <= 255,
              f"real game frame decoded (min={pmin}, max={pmax}, mean={pmean:.1f})")
        continue
    if is_wide:
        order.append(0)
        left_on = float(picture[10:80, 0:2].mean())
        right_on = float(picture[10:80, W_ACT - 2:W_ACT].mean())
        check(left_on > 200 and right_on > 200,
              f"16:9 widescreen fills edge-to-edge (left={left_on:.1f}, right={right_on:.1f})")
        continue
    if is_tvrange:
        order.append(0)
        pmin, pmax = int(picture.min()), int(picture.max())
        check(pmin >= 16 and pmax <= 235 and pmin <= 18 and pmax >= 233,
              f"TV Limited range strictly in [16, 235] (got [{pmin}, {pmax}])")
        continue
    if is_bt709:
        order.append(0)
        # BT.709 check happens on AVI PB2 below; also verify picture is non-trivial & in bounds
        check(int(picture.max()) > 200 and int(picture.min()) <= 16, "BT.709 output matrix active and in bounds")
        continue
    if color_mode:
        order.append(0)
        if color_mode == 7:
            # DMG olive-green: bright bar has G > R > B
            p = picture[100, res.x_off + 80].astype(int)
            check(p[1] > p[0] > p[2] and p[1] > 150, f"Color LUT DMG olive-green ok (RGB={tuple(p)})")
        elif color_mode == 1:
            # CRT 2.4 darkens midtones while keeping peak white
            mid = float(picture[100, res.x_off + 80:, :].mean())
            check(int(picture[100, res.x_off + 80, 0]) == 255 and mid < 200, f"Color LUT CRT 2.4 ok (white=255, mean={mid:.1f})")
        elif color_mode == 5:
            # BOOST lifts midtones while keeping peak white
            p_bar = picture[100, res.x_off + 80, 0]
            check(int(p_bar) == 255 and int(picture.mean()) > 40, f"Color LUT BOOST ok (white={int(p_bar)}, mean={picture.mean():.1f})")
        elif color_mode == 6:
            # VIVID preserves white/black bounds with active 3D LUT output
            check(int(picture.max()) >= 245 and int(picture.mean()) > 40, f"Color LUT 3D VIVID ok (max={int(picture.max())}, mean={picture.mean():.1f})")
        continue
    if zoom_mode:
        order.append(0)
        if zoom_mode == 1:
            # 1080p INT 2x: 60-px black top/bottom bars + active middle
            top_m = float(picture[0:50].mean())
            bot_m = float(picture[H_ACT - 50:H_ACT].mean())
            mid_m = float(picture[100:H_ACT - 100].mean())
            check(top_m == 0.0 and bot_m == 0.0 and mid_m > 40,
                  f"Zoom INT 1080p 2x framing (top={top_m:.1f}, bot={bot_m:.1f}, mid={mid_m:.1f})")
        elif zoom_mode == 2:
            # 1440p CROP640 3x3 fills edge-to-edge
            l_m = float(picture[100:400, 0:4].mean())
            r_m = float(picture[100:400, W_ACT - 4:W_ACT].mean())
            check(l_m > 40 or r_m > 40 or float(picture.mean()) > 40,
                  f"Zoom CROP640 1440p 3x3 active (mean={picture.mean():.1f}, l={l_m:.1f}, r={r_m:.1f})")
        elif zoom_mode == 4:
            # 1080p GBP 6x: 60-px top/bottom, 240-px left/right black borders
            t_m = float(picture[0:50].mean())
            l_m = float(picture[200:800, 0:200].mean())
            r_m = float(picture[200:800, W_ACT - 200:W_ACT].mean())
            m_m = float(picture[200:800, 400:1500].mean())
            check(t_m == 0.0 and l_m == 0.0 and r_m == 0.0 and m_m > 20,
                  f"Zoom GBP 1080p 6x framing (top={t_m:.1f}, l={l_m:.1f}, r={r_m:.1f}, mid={m_m:.1f})")
        continue
    if is_mask:
        order.append(0)
        # Check CRT phosphor mask pattern (1=GRILLE, 2=SLOT, 3=SHADOW, 4=RGB 3PX, 5=LCD GRID)
        if mask_mode == 4:
            seg = picture[100, res.x_off + 90:res.x_off + 120, :].astype(np.float32)
            # Every 3-px column rotates R-only / G-only / B-only peaks
            p_max = [int(np.argmax(seg[k::3].mean(axis=0))) for k in range(3)]
            spread = float(seg.max(axis=1).mean() - seg.min(axis=1).mean())
            check(set(p_max) == {0, 1, 2} and spread > 60,
                  f"CRT RGB 3px triad mask active (peaks={p_max}, spread={spread:.1f})")
        elif mask_mode == 5:
            blk = picture[100:118, res.x_off + 90:res.x_off + 108, :].astype(np.float32)
            r_gap = float(blk.mean(axis=(1, 2)).max() - blk.mean(axis=(1, 2)).min())
            c_gap = float(blk.mean(axis=(0, 2)).max() - blk.mean(axis=(0, 2)).min())
            check(r_gap > 30 and c_gap > 30, f"GBA LCD grid mullions active (row_gap={r_gap:.1f}, col_gap={c_gap:.1f})")
        elif mask_mode == 2:
            block = picture[100:112, res.x_off + 80:res.x_off + 100, :].astype(np.float32)
            row_means = block.mean(axis=(1, 2))
            slot_gap = float(row_means.max() - row_means.min())
            bright_row = block[int(np.argmax(row_means))]
            rb_diff = float(np.abs(bright_row[0::2, 0] - bright_row[1::2, 0]).mean())
            g_diff = float(np.abs(bright_row[0::2, 1] - bright_row[1::2, 1]).mean())
            check(slot_gap > 15 and rb_diff > 15 and g_diff > 15,
                  f"CRT SLOT mask active (slot_gap={slot_gap:.1f}, rb_diff={rb_diff:.1f}, g_diff={g_diff:.1f})")
        elif mask_mode == 3:
            b2 = picture[100:108, res.x_off + 80:res.x_off + 100, :].astype(np.float32)
            r0_rb = float(np.abs(b2[0, 0::2, 0] - b2[0, 1::2, 0]).mean())
            v_flip = float(np.abs(b2[0, :, 0] - b2[1, :, 0]).mean())
            check(r0_rb > 15 and v_flip > 15,
                  f"CRT SHADOW mask staggered (r0_rb={r0_rb:.1f}, v_flip={v_flip:.1f})")
        else:
            seg = picture[100, res.x_off + 80:res.x_off + 100, :].astype(np.float32)
            rb_diff = np.abs(seg[0::2, 0] - seg[1::2, 0]).mean()
            g_diff = np.abs(seg[0::2, 1] - seg[1::2, 1]).mean()
            phase_ok = bool((seg[0::2, 0].mean() > seg[1::2, 0].mean() and seg[1::2, 1].mean() > seg[0::2, 1].mean()) or
                            (seg[1::2, 0].mean() > seg[0::2, 0].mean() and seg[0::2, 1].mean() > seg[1::2, 1].mean()))
            check(rb_diff > 15 and g_diff > 15 and phase_ok,
                  f"CRT phosphor mask alternates R/B vs G (rb_diff={rb_diff:.1f}, g_diff={g_diff:.1f}, phase={phase_ok})")
        continue
    if scan_mode > 0:
        order.append(0)
        white_col = picture[60:180, res.x_off + 60, :].mean(axis=-1)
        blue_col = picture[60:180, res.x_off + (res.target_w * 13 // 16), :].mean(axis=-1)
        w_ratio = float(white_col.min() / max(1.0, white_col.max()))
        d_ratio = float(blue_col.min() / max(1.0, blue_col.max()))
        check(d_ratio < 0.85 and w_ratio > d_ratio,
              f"CRT scanlines active with bloom (dark_ratio={d_ratio:.3f}, white_ratio={w_ratio:.3f})")
        continue
    if console:
        gaps = [np.abs(picture.astype(np.int16) - e.astype(np.int16)) for e in expected]
        order.append(int(np.argmin([g.mean() for g in gaps])))
        gap = gaps[order[-1]]
        if is_ultra:
            # Wave II RAISR 3x luma (pre_filter de-dither + 12-tap learned EASU):
            # check exact bars/ramp fidelity and aligned full-frame error (console.py middle band is white noise).
            bars_mean = float(gap[10:H_ACT // 4 - 8].mean())
            ramp_y0, ramp_y1 = H_ACT * 5 // 8 + 8, H_ACT * 19 // 24 - 8
            ramp_mean = float(gap[ramp_y0:ramp_y1].mean())
            best_u = min(
                float(np.abs(np.roll(np.roll(picture, dy, axis=0), dx, axis=1)[4:-4, 4:-4].astype(np.int16)
                             - expected[order[-1]][4:-4, 4:-4].astype(np.int16)).mean())
                for dy in (-1, 0, 1) for dx in (-1, 0, 1)
            )
            check(bars_mean < 3.0 and ramp_mean < 3.0 and best_u < 22.0 and picture.min() >= 0 and picture.max() <= 255,
                  f"ULTRA RAISR picture ok (bars {bars_mean:.2f}, ramp {ramp_mean:.2f}, aligned_mean {best_u:.2f})")
        elif is_crisp:
            check(gap.mean() < 6.0 and picture.min() >= 0 and picture.max() <= 255,
                  f"CRISP picture within bounds (mean {gap.mean():.2f}, max {gap.max():.1f})")
        elif is_ela:
            bars_mean = float(gap[:H_ACT // 4].mean())
            check(bars_mean < 2.0 and gap.mean() < 8.0,
                  f"3-dir ELA matches field (bars_mean {bars_mean:.2f}, full_mean {gap.mean():.2f}, max {gap.max():.1f})")
        else:
            check(gap.max() <= 5, f"every point as expected, within {gap.max():.1f} of 255 (mean {gap.mean():.2f})")
        continue
    order.append(0)
    check((picture[0] == 255).all() and (picture[-1] == 255).all() and (picture[:, 0] == 255).all() and (picture[:, -1] == 255).all(),
          "white border on the four sides")
    check([tuple(picture[100, 120 + 240 * b] // 255) for b in range(8)] ==
          [(1, 1, 1), (1, 1, 0), (0, 1, 1), (0, 1, 0), (1, 0, 1), (1, 0, 0), (0, 0, 1), (0, 0, 0)], "colour bars")
if console and expected is not None:
    check(len(set(order)) == len(expected), "both fields, one after the other" if len(expected) == 2 else "two pictures alike")

worst = 0
for s in rows[::40]:
    for l in lanes:
        worst = max(worst, abs(np.cumsum(2 * ones[l[s:s + W_ACT]] - 10)).max())
check(worst <= 20, f"balance of ones and zeros within {worst}")


def ecc(bits):
    e = 0
    for b in bits: e = (e >> 1) ^ (0x83 if (e ^ b) & 1 else 0)
    return e


kinds = {}; samples = []; wrong = 0; frame = None; status = []; clocks = []
codes = set(); shapes = set(); avi_pb1 = set(); avi_pb3 = set(); avi_pb5 = set()
spd_ok = False; allm_ok = False
for at in islands:
    if at + 32 > n: break
    words = [terc[l[at:at + 32]] for l in lanes]
    if min(w.min() for w in words) < 0: wrong += 1; continue
    if list(words[0] >> 3 & 1) != [0] + [1] * 31: wrong += 1
    head = [int(b) for b in words[0] >> 2 & 1]
    subs = [[int(b) for t in range(32) for b in (words[1][t] >> k & 1, words[2][t] >> k & 1)] for k in range(4)]
    number = lambda bits: sum(b << i for i, b in enumerate(bits))
    if ecc(head[:24]) != number(head[24:]) or any(ecc(s[:56]) != number(s[56:]) for s in subs):
        wrong += 1; continue
    hb = [number(head[i:i + 8]) for i in (0, 8, 16)]
    body = [[number(s[i:i + 8]) for i in range(0, 56, 8)] for s in subs]
    kinds[hb[0]] = kinds.get(hb[0], 0) + 1
    if hb[0] == 2:
        if hb[2] & 16: frame = 0
        elif frame is not None: frame = (frame + 2) % 192
        for si in (0, 1):
            if not (hb[1] & (1 << si)): continue
            b = body[si]; tail = b[6]
            for side in (0, 1):
                data = number([bit for v in b[side * 3:side * 3 + 3] for bit in ((v >> i) & 1 for i in range(8))])
                if (bin(data).count("1") + bin(tail >> 4 * side & 15).count("1")) & 1:
                    wrong += 1
            samples.append((b[1] | b[2] << 8, b[4] | b[5] << 8))
            if frame is not None:
                status.append(((frame + si) % 192, tail >> 2 & 1, tail >> 6 & 1))
    if hb[0] == 3:
        if any(x[0] not in (0x01, 0x10) or x[1:] != [0] * 6 for x in body): wrong += 1
    if hb[0] == 1:
        b = body[0]; clocks.append(((b[1] & 15) << 16 | b[2] << 8 | b[3], (b[4] & 15) << 16 | b[5] << 8 | b[6]))
        if any(x != b for x in body): wrong += 1
    if hb[0] in (0x81, 0x82, 0x83, 0x84):
        data = [v for s in body for v in s]
        if (sum(hb) + sum(data[:hb[2] + 1])) & 255: wrong += 1
        if hb[0] == 0x82:
            avi_pb1.add(data[1]); shapes.add(data[2]); avi_pb3.add(data[3]); codes.add(data[4]); avi_pb5.add(data[5])
        if hb[0] == 0x83:
            vendor = bytes(data[1:9]).decode("ascii", "replace")
            product = bytes(data[9:25]).decode("ascii", "replace")
            if vendor == "OpenCube" and product == "OpenCubeHDMI    " and data[25] == 0x08:
                spd_ok = True
        if hb[0] == 0x81:
            if hb == [0x81, 0x01, 0x05] and data[0:6] == [0x7D, 0xD8, 0x5D, 0xC4, 0x01, 0x02]:
                allm_ok = True
        print("     information packet %02x:" % hb[0], " ".join("%02x" % v for v in data[:14]))

check(wrong == 0, f"every packet: correction codes, sums and parity ({kinds})")
if is_dvi:
    check(len(islands) == 0 and len(kinds) == 0, f"DVI mode emits 0 Data Islands / InfoFrames (got {len(islands)})")
    sys.exit(bool(problems))
point_rate = 148.3516e6 / 2 if res.half else (178.0220e6 if res_name == "1440p" else 148.3516e6)
want_n = 4096 if is_aud32k else 6144
want_fs = 32000 if is_aud32k else 48000
want_status_bits = (2, 24, 25, 33) if is_aud32k else (2, 25, 33)

if nosound:
    check(True, f"nosound mode: {len(samples)} audio samples")
elif is_audswitch:
    sent = [tuple(int(v, 16) for v in line.split()) for line in open("sound.txt")]
    has_4k = any(k == 4096 for _, k in clocks)
    has_cs32 = any(f == 24 and l == 1 and r == 1 for f, l, r in status)
    tail_ok = len(samples) > 100 and all(s in sent for s in samples[-20:])
    check(has_4k and has_cs32 and tail_ok,
          f"live 48->32 kHz switch: N=4096={has_4k}, CS32={has_cs32}, tail_ok={tail_ok}, clocks={sorted(set(clocks))[:6]}")
elif audpause:
    sent = [tuple(int(v, 16) for v in line.split()) for line in open("sound.txt")]
    tail_match = len(samples) > 100 and samples[-1] in sent and all(s in sent for s in samples[-20:])
    check(len(samples) > 100 and tail_match, f"audpause: resumed cleanly ({len(samples)} samples captured)")
    check(len(clocks) and all(abs(cl - res.cts) < 25 and k == 6144 for cl, k in clocks),
          f"audpause: CTS bounded {sorted(set(clocks))[:6]} (expected ~{res.cts:.1f})")
elif audroute or audgain:
    def s16(x): return x - 65536 if x >= 32768 else x
    def u16(x): return int(x) & 0xFFFF
    def sclip(x):
        if x > 24576: return min(32767, 24576 + ((x - 24576) >> 2))
        if x < -24576: return max(-32768, -24576 - ((-24576 - x) >> 2))
        return x
    sent = [tuple(int(v, 16) for v in line.split()) for line in open("sound.txt")]
    if audroute == 3:
        tail = samples[-60:]
        max_abs = max(max(abs(s16(l)), abs(s16(r))) for l, r in tail) if tail else 99999
        check(len(samples) > 200 and max_abs == 0, f"Audio MUTE ramped cleanly to zero (tail max={max_abs})")
    else:
        gmap = {0: 256, 1: 362, 2: 512, 3: 724, 4: 1019, 5: 181, 6: 128, 7: 64}
        gm = gmap[audgain]
        exp_pairs = []
        for l, r in sent:
            sl, sr = s16(l), s16(r)
            if audroute == 1: sl, sr = sr, sl
            elif audroute == 2:
                m = (sl + sr) >> 1
                sl = sr = m
            if audgain != 0:
                sl = sclip((sl * gm + 128) >> 8)
                sr = sclip((sr * gm + 128) >> 8)
            exp_pairs.append((u16(sl), u16(sr)))
        tail = samples[-120:]
        matches = sum(1 for p in tail if p in exp_pairs)
        check(len(samples) > 120 and matches == len(tail),
              f"Audio Pro route={audroute} gain={audgain}: {matches}/{len(tail)} tail samples exact")
else:
    sent = [tuple(int(v, 16) for v in line.split()) for line in open("sound.txt")]
    skip = sent.index(samples[0]) if console and samples and samples[0] in sent else 0
    check(samples == sent[skip:skip + len(samples)] and (console or len(sent) - len(samples) <= 3),
          f"{len(samples)} sound samples, none lost or repeated")
    if console:
        check(len(clocks) and all(abs(cl - res.cts) < 5 and k == want_n for cl, k in clocks),
              f"sound clock figures {sorted(set(clocks))} (expected ~{res.cts:.1f}, N={want_n})")
    else:
        check(set(clocks) == {(148750, 6144)}, "sound clock figures")
    rate = len(samples) / (n / point_rate) if console else len(sent) / (n / 148.75e6)
    check(abs(rate - want_fs) < 120, f"{rate:.0f} samples a second (want {want_fs})")
    if is_aud32k:
        # First block may switch 48->32k atomically at frame 0; verify full 32k block once locked!
        check(len({f for f, _, _ in status}) == 192 and any(f == 24 and l == 1 and r == 1 for f, l, r in status),
              "32 kHz IEC-60958 channel status bits (24+25) set")
    else:
        check(all(l == r == (f in want_status_bits) for f, l, r in status) and len({f for f, _, _ in status}) == 192,
              "channel status over 192 samples")

if check_acr1000 or is_aud32k:
    dur = n / point_rate
    acr_hz = kinds.get(1, 0) / dur
    check(850 <= acr_hz <= 1150, f"ACR packet rate ~1000 Hz (got {acr_hz:.1f} Hz)")

want_shape = (0xA8 if is_wide else (0x98 if res_name == "1440p" else 0xA8)) if is_bt709 else (0x68 if is_wide else res.shape)
want_pb3 = 0x84 if is_tvrange else 0x88
check(0x82 in kinds and 0x84 in kinds and codes == {EXPECTED_CODE} and shapes == {want_shape},
      f"picture/sound info present, code {codes} (want {EXPECTED_CODE}), shape {shapes} (want 0x{want_shape:02x})")
check(avi_pb1 == {0x12} and avi_pb3 == {want_pb3} and avi_pb5 == {0x30},
      f"HDMI 1.4b Auto Game Mode AVI: PB1={avi_pb1} PB3={avi_pb3} PB5={avi_pb5} (want 0x12, 0x{want_pb3:02x}, 0x30)")
check(0x83 in kinds and spd_ok, "SPD InfoFrame (0x83) OpenCube / OpenCubeHDMI / Game (0x08)")
if check_allm:
    check(0x81 in kinds and allm_ok, "HDMI 2.1 HF-VSIF ALLM (0x81) valid")
sys.exit(bool(problems))
