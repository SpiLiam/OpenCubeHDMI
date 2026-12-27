#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 SpiLiam
# SPDX-License-Identifier: CERN-OHL-S-2.0
# Source: https://github.com/SpiLiam/OpenCubeHDMI
"""Generates src/color_lut3d.v: conflict-free 4-bank 9x9x9 x 8-preset 12-bit/ch tetrahedral 3D LUT.
Uses 12 x 512x36 synchronous pROM sub-banks (4 parity banks x 3 blocks = 12 BSRAMs, 0 gowin_add_SDPB).
Presets (preset[2:0]):
  0: OFF       - exact identity (bypassed in enlarge.v for bit-exact legacy checks)
  1: CRT 2.4   - Sony PVM/BVM SMPTE-C -> Rec.709 linear gamut + BT.1886 gamma 2.4/2.2 + gentle soft-knee
  2: JP 9300K  - Japanese Trinitron 9300K cool white balance + NTSC-J phosphor gamut
  3: WARM D55  - warm evening consumer CRT D55 balance + smooth shadow roll-off
  4: GBA / GBP - AGB-001 LCD cross-channel phosphor matrix + gamma 1.32
  5: BOOST     - bright-room lift + skin-tone-safe vibrance + highlight soft-knee (peak white = 255)
  6: VIVID     - perceptual skin-tone-safe vibrance + smooth S-curve (no hue shift)
  7: DMG       - true luminance (0.299R + 0.587G + 0.114B) olive-green monochrome
"""
import math
from pathlib import Path

N = 9
MAX12 = 255 * 16  # 4080 (exact Q8.4 representation of 255.0)
PER_BANK = 183    # 162 (b in 0..7) + 21 (b == 8)


def clamp01(v):
    return 0.0 if v < 0.0 else 1.0 if v > 1.0 else v


def to_lin(v, gamma=2.2):
    return clamp01(v) ** gamma


def from_lin(v, gamma=2.2):
    return clamp01(v) ** (1.0 / gamma)


def mat3_mul(m, rgb):
    r, g, b = rgb
    return (
        m[0][0] * r + m[0][1] * g + m[0][2] * b,
        m[1][0] * r + m[1][1] * g + m[1][2] * b,
        m[2][0] * r + m[2][1] * g + m[2][2] * b,
    )


def soft_knee(v, knee=0.88):
    if v <= knee:
        return v
    if v >= 1.0:
        return 1.0
    t = (v - knee) / (1.0 - knee)
    return knee + (1.0 - knee) * (1.0 - (1.0 - t) ** 1.25)


def vibrance_rgb(r, g, b, amt):
    """Skin-tone-safe perceptual vibrance in normalized RGB [0..1]."""
    mx = max(r, g, b)
    mn = min(r, g, b)
    sat = mx - mn
    # Protect orange/skin hues (R > G > B)
    skin = 1.0
    if r > g and g >= b and sat > 0.01:
        hue_approx = (g - b) / sat  # 0=red, 1=yellow; skin sits around 0.25..0.65
        if 0.15 < hue_approx < 0.72:
            skin = 0.35
    boost = amt * (1.0 - sat) * skin
    lum = 0.299 * r + 0.587 * g + 0.114 * b
    return (
        clamp01(lum + (r - lum) * (1.0 + boost)),
        clamp01(lum + (g - lum) * (1.0 + boost)),
        clamp01(lum + (b - lum) * (1.0 + boost)),
    )


# Subtle, authentic phosphor matrices (keeps colors natural, never garish)
M_SMPTE_C_TO_709 = (
    (1.06, -0.05, -0.01),
    (-0.02, 1.01,  0.01),
    (0.01, -0.03,  1.02),
)
M_NTSCJ_TO_709 = (
    (1.04, -0.03, -0.01),
    (-0.01, 1.00,  0.01),
    (0.00, -0.02,  1.02),
)
M_GBA_LCD = (
    (0.84,  0.14,  0.02),
    (0.06,  0.80,  0.14),
    (0.02,  0.12,  0.86),
)


def eval_preset(preset, r8, g8, b8):
    r, g, b = r8 / 255.0, g8 / 255.0, b8 / 255.0
    if preset == 0:  # OFF (exact identity)
        return r * MAX12, g * MAX12, b * MAX12
    elif preset == 1:  # CRT 2.4 (PVM/BVM SMPTE-C gamut + BT.1886 gamma 2.4/2.2)
        lr, lg, lb = to_lin(r, 2.4), to_lin(g, 2.4), to_lin(b, 2.4)
        lr, lg, lb = mat3_mul(M_SMPTE_C_TO_709, (lr, lg, lb))
        or_, og, ob = from_lin(lr, 2.2), from_lin(lg, 2.2), from_lin(lb, 2.2)
        # Preserve exact white (255,255,255) -> (255,255,255)
        if r8 == 255 and g8 == 255 and b8 == 255:
            return MAX12, MAX12, MAX12
        return clamp01(or_) * MAX12, clamp01(og) * MAX12, clamp01(ob) * MAX12
    elif preset == 2:  # JP 9300K (cool Japanese Trinitron)
        lr, lg, lb = to_lin(r, 2.35), to_lin(g, 2.35), to_lin(b, 2.35)
        lr, lg, lb = mat3_mul(M_NTSCJ_TO_709, (lr, lg, lb))
        or_, og, ob = from_lin(lr, 2.2) * 0.93, from_lin(lg, 2.2) * 0.97, from_lin(lb, 2.2)
        return clamp01(or_) * MAX12, clamp01(og) * MAX12, clamp01(ob) * MAX12
    elif preset == 3:  # WARM D55 (warm evening consumer CRT)
        or_ = clamp01(r ** (2.1 / 2.2)) * 1.00
        og  = clamp01(g ** (2.1 / 2.2)) * 0.95
        ob  = clamp01(b ** (2.1 / 2.2)) * 0.85
        or_, og, ob = vibrance_rgb(or_, og, ob, 0.08)
        return or_ * MAX12, og * MAX12, ob * MAX12
    elif preset == 4:  # GBA / GBP (AGB-001 cross-channel + gamma 1.32)
        lr, lg, lb = to_lin(r, 2.2 * 1.32), to_lin(g, 2.2 * 1.32), to_lin(b, 2.2 * 1.32)
        lr, lg, lb = mat3_mul(M_GBA_LCD, (lr, lg, lb))
        return (
            clamp01(from_lin(lr, 2.2) * 0.97) * MAX12,
            clamp01(from_lin(lg, 2.2) * 0.93) * MAX12,
            clamp01(from_lin(lb, 2.2) * 0.88) * MAX12,
        )
    elif preset == 5:  # BOOST (bright-room lift + skin-safe vibrance, white=255)
        or_ = clamp01(r ** 0.78)
        og  = clamp01(g ** 0.78)
        ob  = clamp01(b ** 0.78)
        or_, og, ob = vibrance_rgb(or_, og, ob, 0.14)
        return soft_knee(or_, 0.90) * MAX12, soft_knee(og, 0.90) * MAX12, soft_knee(ob, 0.90) * MAX12
    elif preset == 6:  # VIVID (perceptual skin-safe vibrance + smooth S-curve)
        def scurve(t):
            return clamp01(t - 0.065 * math.sin(2.0 * math.pi * t))
        or_, og, ob = vibrance_rgb(scurve(r), scurve(g), scurve(b), 0.28)
        return or_ * MAX12, og * MAX12, ob * MAX12
    else:  # 7: DMG (true luminance olive-green Game Boy)
        lum = clamp01(0.299 * r + 0.587 * g + 0.114 * b)
        return (
            clamp01((15.0 + 140.0 * lum) / 255.0) * MAX12,
            clamp01((56.0 + 150.0 * lum) / 255.0) * MAX12,
            clamp01((15.0 + 55.0 * lum) / 255.0) * MAX12,
        )


def node_to_byte(i):
    return 255 if i == 8 else i * 32


def bank_and_addr(r, g, b):
    bank = (r + g + b) & 3
    idx = (r << 3) + r + g  # 9*r + g, 0..80
    addr = (162 + (idx >> 2)) if b == 8 else ((idx << 1) | ((b >> 2) & 1))
    return bank, addr


def build_banks():
    banks = [[0] * (8 * PER_BANK) for _ in range(4)]
    # Verify exact bijection across all 729 nodes
    seen = set()
    for r in range(N):
        for g in range(N):
            for b in range(N):
                bk, ad = bank_and_addr(r, g, b)
                assert 0 <= ad < PER_BANK, f"bad addr {ad}"
                assert (bk, ad) not in seen, f"collision {(bk, ad)}"
                seen.add((bk, ad))
    assert len(seen) == 729

    for p in range(8):
        for r in range(N):
            for g in range(N):
                for b in range(N):
                    bk, ad = bank_and_addr(r, g, b)
                    rv, gv, bv = eval_preset(p, node_to_byte(r), node_to_byte(g), node_to_byte(b))
                    r12 = max(0, min(4080, int(round(rv))))
                    g12 = max(0, min(4080, int(round(gv))))
                    b12 = max(0, min(4080, int(round(bv))))
                    banks[bk][p * PER_BANK + ad] = (r12 << 24) | (g12 << 12) | b12
    return banks


def emit_subrom(mod_name, entries):
    lines = [
        f"module {mod_name} (",
        "    input  wire        clk,",
        "    input  wire [8:0]  addr,",
        "    output reg  [35:0] dout",
        ");",
        "    always @(posedge clk) begin",
        "        case (addr)",
    ]
    for i, val in enumerate(entries):
        if i >= 512:
            break
        lines.append(f"            9'd{i}: dout <= 36'h{val:09x};")
    lines += [
        "            default: dout <= 36'd0;",
        "        endcase",
        "    end",
        "endmodule",
        "",
    ]
    return "\n".join(lines)


TOP_MODULE = r"""module color_lut3d (
    input  wire        clk,
    input  wire [2:0]  preset,
    input  wire [7:0]  r_in,
    input  wire [7:0]  g_in,
    input  wire [7:0]  b_in,
    output reg  [11:0] r_out,       // Q8.4 unsigned (0..4080)
    output reg  [11:0] g_out,
    output reg  [11:0] b_out
);
    // Exact pipeline depth: 10 clocks (s0_prep -> s0_sort -> s0_pack -> s0_route -> 2 ROM -> crossbar -> DSP -> pair add -> sum/clamp)
    // Stage 0_prep: register grid indices & fractional weights to break pre_r/g/b fanout into s0_sort
    reg [10:0] base_p_p, base_p_a, base_p_b;
    reg [3:0]  r0_p, g0_p, b0_p, r1_p, g1_p, b1_p;
    reg [5:0]  fr_p, fg_p, fb_p;
    reg        cmp_rg_p, cmp_gb_p, cmp_rb_p;
    wire r_is255 = &r_in;
    wire g_is255 = &g_in;
    wire b_is255 = &b_in;
    wire [5:0] fr_w = r_is255 ? 6'd32 : {1'b0, r_in[4:0]};
    wire [5:0] fg_w = g_is255 ? 6'd32 : {1'b0, g_in[4:0]};
    wire [5:0] fb_w = b_is255 ? 6'd32 : {1'b0, b_in[4:0]};
    reg [3:0]  r0_a, g0_a, b0_a, r1_a, g1_a, b1_a, c1r_a, c1g_a, c1b_a, c2r_a, c2g_a, c2b_a;
    reg [5:0]  fa_a, fb_a, fc_a, w0_b, w1_b, w2_b, w3_b;
    reg [1:0]  s0_b, s1_b, s2_b, s3_b;
    reg [7:0]  a0_b, a1_b, a2_b, a3_b;

    reg [1:0]  bk0_s1, bk1_s1, bk2_s1, bk3_s1;
    reg [10:0] ad_b0, ad_b1, ad_b2, ad_b3;
    reg [5:0]  w0_s1, w1_s1, w2_s1, w3_s1;

    function [7:0] pack_addr(input [3:0] r, input [3:0] g, input [3:0] b);
        reg [6:0] idx;
        begin
            idx = ({3'd0, r} << 3) + {3'd0, r} + {3'd0, g}; // 9*r + g, 0..80
            pack_addr = (b == 4'd8) ? (8'd162 + {3'd0, idx[6:2]}) : {idx, b[2]};
        end
    endfunction

    reg [3:0] c1r, c1g, c1b, c2r, c2g, c2b;
    reg [5:0] fa, fb_s, fc;
    reg [10:0] base_p;

    always @* begin
        base_p = ({3'd0, preset} << 7) + ({3'd0, preset} << 5) + ({3'd0, preset} << 4)
               + ({3'd0, preset} << 2) + ({3'd0, preset} << 1) + {8'd0, preset}; // preset * 183
        if (cmp_rg_p) begin
            if (cmp_gb_p)      begin fa = fr_p; fb_s = fg_p; fc = fb_p; c1r = r1_p; c1g = g0_p; c1b = b0_p; c2r = r1_p; c2g = g1_p; c2b = b0_p; end
            else if (cmp_rb_p) begin fa = fr_p; fb_s = fb_p; fc = fg_p; c1r = r1_p; c1g = g0_p; c1b = b0_p; c2r = r1_p; c2g = g0_p; c2b = b1_p; end
            else               begin fa = fb_p; fb_s = fr_p; fc = fg_p; c1r = r0_p; c1g = g0_p; c1b = b1_p; c2r = r1_p; c2g = g0_p; c2b = b1_p; end
        end else begin
            if (cmp_rb_p)      begin fa = fg_p; fb_s = fr_p; fc = fb_p; c1r = r0_p; c1g = g1_p; c1b = b0_p; c2r = r1_p; c2g = g1_p; c2b = b0_p; end
            else if (cmp_gb_p) begin fa = fg_p; fb_s = fb_p; fc = fr_p; c1r = r0_p; c1g = g1_p; c1b = b0_p; c2r = r0_p; c2g = g1_p; c2b = b1_p; end
            else               begin fa = fb_p; fb_s = fg_p; fc = fr_p; c1r = r0_p; c1g = g0_p; c1b = b1_p; c2r = r0_p; c2g = g1_p; c2b = b1_p; end
        end
    end

    function [7:0] route_addr(input [1:0] target, input [1:0] b0, input [1:0] b1, input [1:0] b2, input [1:0] b3,
                              input [7:0] d0, input [7:0] d1, input [7:0] d2, input [7:0] d3);
        if      (b0 == target) route_addr = d0;
        else if (b1 == target) route_addr = d1;
        else if (b2 == target) route_addr = d2;
        else                   route_addr = d3;
    endfunction

    always @(posedge clk) begin
        // Stage 0_prep: isolate grid indices and fractions from tetrahedron compare/mux
        base_p_p <= base_p;
        r0_p <= {1'b0, r_in[7:5]}; g0_p <= {1'b0, g_in[7:5]}; b0_p <= {1'b0, b_in[7:5]};
        r1_p <= {1'b0, r_in[7:5]} + 4'd1; g1_p <= {1'b0, g_in[7:5]} + 4'd1; b1_p <= {1'b0, b_in[7:5]} + 4'd1;
        fr_p <= fr_w;
        fg_p <= fg_w;
        fb_p <= fb_w;
        cmp_rg_p <= r_is255 ? 1'b1 : g_is255 ? 1'b0 : (r_in[4:0] >= g_in[4:0]);
        cmp_gb_p <= g_is255 ? 1'b1 : b_is255 ? 1'b0 : (g_in[4:0] >= b_in[4:0]);
        cmp_rb_p <= r_is255 ? 1'b1 : b_is255 ? 1'b0 : (r_in[4:0] >= b_in[4:0]);

        // Stage 0_sort: register sorted corners, base_p, weights (<= 4 LUT levels!)
        base_p_a <= base_p_p;
        r0_a <= r0_p; g0_a <= g0_p; b0_a <= b0_p;
        r1_a <= r1_p; g1_a <= g1_p; b1_a <= b1_p;
        c1r_a <= c1r; c1g_a <= c1g; c1b_a <= c1b;
        c2r_a <= c2r; c2g_a <= c2g; c2b_a <= c2b;
        fa_a <= fa;
        fb_a <= fb_s;
        fc_a <= fc;

        // Stage 0_pack: register packed bank addresses, parity indices & barycentric weights (<= 4 LUT levels!)
        base_p_b <= base_p_a;
        s0_b <= (r0_a[1:0] + g0_a[1:0] + b0_a[1:0]) & 2'd3;
        s1_b <= (c1r_a[1:0] + c1g_a[1:0] + c1b_a[1:0]) & 2'd3;
        s2_b <= (c2r_a[1:0] + c2g_a[1:0] + c2b_a[1:0]) & 2'd3;
        s3_b <= (r1_a[1:0] + g1_a[1:0] + b1_a[1:0]) & 2'd3;
        a0_b <= pack_addr(r0_a, g0_a, b0_a);
        a1_b <= pack_addr(c1r_a, c1g_a, c1b_a);
        a2_b <= pack_addr(c2r_a, c2g_a, c2b_a);
        a3_b <= pack_addr(r1_a, g1_a, b1_a);
        w0_b <= 6'd32 - fa_a;
        w1_b <= fa_a - fb_a;
        w2_b <= fb_a - fc_a;
        w3_b <= fc_a;

        // Stage 0_route: register routed bank addresses
        ad_b0 <= base_p_b + {3'd0, route_addr(2'd0, s0_b, s1_b, s2_b, s3_b, a0_b, a1_b, a2_b, a3_b)};
        ad_b1 <= base_p_b + {3'd0, route_addr(2'd1, s0_b, s1_b, s2_b, s3_b, a0_b, a1_b, a2_b, a3_b)};
        ad_b2 <= base_p_b + {3'd0, route_addr(2'd2, s0_b, s1_b, s2_b, s3_b, a0_b, a1_b, a2_b, a3_b)};
        ad_b3 <= base_p_b + {3'd0, route_addr(2'd3, s0_b, s1_b, s2_b, s3_b, a0_b, a1_b, a2_b, a3_b)};
        bk0_s1 <= s0_b; bk1_s1 <= s1_b; bk2_s1 <= s2_b; bk3_s1 <= s3_b;
        w0_s1  <= w0_b; w1_s1  <= w1_b; w2_s1  <= w2_b; w3_s1  <= w3_b;
    end

    // Stage 1 -> Stage 2 -> Stage 3: 4 parity banks x 3 explicit 512x36 sub-ROMs (12 pROMX9 total!)
    reg [1:0] bk0_s2, bk1_s2, bk2_s2, bk3_s2, bk0_s3, bk1_s3, bk2_s3, bk3_s3;
    reg [1:0] sel0_s2, sel1_s2, sel2_s2, sel3_s2;
    reg [5:0] w0_s2, w1_s2, w2_s2, w3_s2, w0_s3, w1_s3, w2_s3, w3_s3;
    reg [5:0] w0_s4, w1_s4, w2_s4, w3_s4;
    wire [35:0] q_b0_0, q_b0_1, q_b0_2, q_b1_0, q_b1_1, q_b1_2, q_b2_0, q_b2_1, q_b2_2, q_b3_0, q_b3_1, q_b3_2;

    lut3d_b0_0 u_b0_0 (clk, ad_b0[8:0], q_b0_0);
    lut3d_b0_1 u_b0_1 (clk, ad_b0[8:0], q_b0_1);
    lut3d_b0_2 u_b0_2 (clk, ad_b0[8:0], q_b0_2);
    lut3d_b1_0 u_b1_0 (clk, ad_b1[8:0], q_b1_0);
    lut3d_b1_1 u_b1_1 (clk, ad_b1[8:0], q_b1_1);
    lut3d_b1_2 u_b1_2 (clk, ad_b1[8:0], q_b1_2);
    lut3d_b2_0 u_b2_0 (clk, ad_b2[8:0], q_b2_0);
    lut3d_b2_1 u_b2_1 (clk, ad_b2[8:0], q_b2_1);
    lut3d_b2_2 u_b2_2 (clk, ad_b2[8:0], q_b2_2);
    lut3d_b3_0 u_b3_0 (clk, ad_b3[8:0], q_b3_0);
    lut3d_b3_1 u_b3_1 (clk, ad_b3[8:0], q_b3_1);
    lut3d_b3_2 u_b3_2 (clk, ad_b3[8:0], q_b3_2);

    function [35:0] mux3(input [1:0] sel, input [35:0] x0, input [35:0] x1, input [35:0] x2);
        mux3 = (sel == 2'd0) ? x0 : (sel == 2'd1) ? x1 : x2;
    endfunction
    function [35:0] pick_bank(input [1:0] bk, input [35:0] d0, input [35:0] d1, input [35:0] d2, input [35:0] d3);
        case (bk)
            2'd0:    pick_bank = d0;
            2'd1:    pick_bank = d1;
            2'd2:    pick_bank = d2;
            default: pick_bank = d3;
        endcase
    endfunction

    reg [35:0] rb0_s3, rb1_s3, rb2_s3, rb3_s3;
    reg [35:0] v0_s4, v1_s4, v2_s4, v3_s4;
    // Stage 4 -> Stage 5: 12 unsigned MULT12X12 products (6.0 DSPs, exact fit!)
    reg [17:0] pr0, pr1, pr2, pr3, pg0, pg1, pg2, pg3, pb0, pb1, pb2, pb3;
    reg [18:0] sr_lo, sr_hi, sg_lo, sg_hi, sb_lo, sb_hi;
    wire [19:0] sum_r = {1'd0, sr_lo} + {1'd0, sr_hi};
    wire [19:0] sum_g = {1'd0, sg_lo} + {1'd0, sg_hi};
    wire [19:0] sum_b = {1'd0, sb_lo} + {1'd0, sb_hi};

    always @(posedge clk) begin
        // Stage 2: align ROM internal read
        sel0_s2 <= ad_b0[10:9]; sel1_s2 <= ad_b1[10:9]; sel2_s2 <= ad_b2[10:9]; sel3_s2 <= ad_b3[10:9];
        bk0_s2  <= bk0_s1; bk1_s2 <= bk1_s1; bk2_s2 <= bk2_s1; bk3_s2 <= bk3_s1;
        w0_s2   <= w0_s1;  w1_s2  <= w1_s1;  w2_s2  <= w2_s1;  w3_s2  <= w3_s1;

        // Stage 3: select 1 of 3 sub-blocks per bank
        rb0_s3 <= mux3(sel0_s2, q_b0_0, q_b0_1, q_b0_2);
        rb1_s3 <= mux3(sel1_s2, q_b1_0, q_b1_1, q_b1_2);
        rb2_s3 <= mux3(sel2_s2, q_b2_0, q_b2_1, q_b2_2);
        rb3_s3 <= mux3(sel3_s2, q_b3_0, q_b3_1, q_b3_2);
        bk0_s3 <= bk0_s2; bk1_s3 <= bk1_s2; bk2_s3 <= bk2_s2; bk3_s3 <= bk3_s2;
        w0_s3  <= w0_s2;  w1_s3  <= w1_s2;  w2_s3  <= w2_s2;  w3_s3  <= w3_s2;

        // Stage 4: crossbar un-permute back to tetrahedron corners {v0, v1, v2, v3}
        v0_s4 <= pick_bank(bk0_s3, rb0_s3, rb1_s3, rb2_s3, rb3_s3);
        v1_s4 <= pick_bank(bk1_s3, rb0_s3, rb1_s3, rb2_s3, rb3_s3);
        v2_s4 <= pick_bank(bk2_s3, rb0_s3, rb1_s3, rb2_s3, rb3_s3);
        v3_s4 <= pick_bank(bk3_s3, rb0_s3, rb1_s3, rb2_s3, rb3_s3);
        w0_s4 <= w0_s3; w1_s4 <= w1_s3; w2_s4 <= w2_s3; w3_s4 <= w3_s3;

        // Stage 5: unsigned barycentric multiply (fits MULT12X12 cleanly!)
        pr0 <= w0_s4 * v0_s4[35:24]; pr1 <= w1_s4 * v1_s4[35:24]; pr2 <= w2_s4 * v2_s4[35:24]; pr3 <= w3_s4 * v3_s4[35:24];
        pg0 <= w0_s4 * v0_s4[23:12]; pg1 <= w1_s4 * v1_s4[23:12]; pg2 <= w2_s4 * v2_s4[23:12]; pg3 <= w3_s4 * v3_s4[23:12];
        pb0 <= w0_s4 * v0_s4[11:0];  pb1 <= w1_s4 * v1_s4[11:0];  pb2 <= w2_s4 * v2_s4[11:0];  pb3 <= w3_s4 * v3_s4[11:0];

        // Stage 5b: pairwise partial adds (kills 4-input add + clamp critical path!)
        sr_lo <= {1'd0, pr0} + {1'd0, pr1}; sr_hi <= {1'd0, pr2} + {1'd0, pr3} + 19'd16;
        sg_lo <= {1'd0, pg0} + {1'd0, pg1}; sg_hi <= {1'd0, pg2} + {1'd0, pg3} + 19'd16;
        sb_lo <= {1'd0, pb0} + {1'd0, pb1}; sb_hi <= {1'd0, pb2} + {1'd0, pb3} + 19'd16;

        // Stage 6: final sum, shift >> 5 (bounded <= 4080 by construction: nodes <= 4080, sum(w) == 32!)
        r_out <= sum_r[16:5];
        g_out <= sum_g[16:5];
        b_out <= sum_b[16:5];
    end
endmodule
"""


def main():
    banks = build_banks()
    parts = [
        "// SPDX-FileCopyrightText: 2026 SpiLiam\n"
        "// SPDX-License-Identifier: CERN-OHL-S-2.0\n"
        "// Source: https://github.com/SpiLiam/OpenCubeHDMI\n"
        "// Generated by tools/color_lut3d.py - do not edit by hand.\n"
        "// 9x9x9 x 8-preset 12-bit/ch conflict-free 4-bank tetrahedral 3D LUT (12 x 512x36 pROM, 6.0 DSP).\n\n"
    ]
    for bk in range(4):
        for blk in range(3):
            chunk = banks[bk][blk * 512:(blk + 1) * 512]
            parts.append(emit_subrom(f"lut3d_b{bk}_{blk}", chunk))
    parts.append(TOP_MODULE)
    out = "".join(parts)
    dest = Path(__file__).resolve().parent.parent / "src" / "color_lut3d.v"
    dest.write_text(out, encoding="ascii")
    print(f"Wrote {dest} ({len(out)} bytes, 4x3 = 12 sub-ROMs, 729 nodes verified bijective)")


if __name__ == "__main__":
    main()
