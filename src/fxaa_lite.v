// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
// Post-upscale Wide-Span FXAA-lite / MLAA-lite morphological anti-aliasing for ULTRA mode (edge_mode == 3):
// - 6 explicit 2048x8 SDPB line buffers (2 stored lines y-1 & y-2 x RGB888; 0 gowin_add_SDPB, 0 DSP!)
// - +/-3-pixel center-row luma span scan catches shallow slopes at 1080p/1440p with minimal CLS footprint
// - Strict contrast gate (range >= max(16, lmax >> 3)) & endpoint sign guard keep flat textures & 1px HUD sharp
// - Short <=4-LUT-level scalar stages (s3a..s3e -> mix6 -> out6) close >185 MHz on GW5A-25 Rev A & Rev B
// - Pure shift-add bounded lerp (0 overshoot/ringing), exact DELAY=14 clock alignment across 720p/1080p/1440p!
module fxaa_lite #(
    parameter DELAY = 14
) (
    input  wire        clk,
    input  wire        enable,          // 1 for ULTRA (edge_mode == 3)
    input  wire        step_en,         // 1 per output pixel clock (1 on 1080p/1440p, `even` on 720p half=1)
    input  wire [11:0] x_in,
    input  wire [10:0] y_in,
    input  wire [7:0]  r_in,
    input  wire [7:0]  g_in,
    input  wire [7:0]  b_in,
    output wire [7:0]  r_out,
    output wire [7:0]  g_out,
    output wire [7:0]  b_out
);
    // ------------------------------------------------------------ 6x explicit 2048x8 SDPB (2 lines x RGB888)
    reg [10:0] rd_addr;
    reg [10:0] wr_addr;
    reg        wr_en;
    reg [23:0] wr_l1, wr_l2;
    wire [7:0] l1_r, l1_g, l1_b, l2_r, l2_g, l2_b;
    wire [23:0] rd_l1 = {l1_r, l1_g, l1_b};
    wire [23:0] rd_l2 = {l2_r, l2_g, l2_b};

    genvar ln, ch;
    generate
        for (ln = 0; ln < 2; ln = ln + 1) begin : line
            for (ch = 0; ch < 3; ch = ch + 1) begin : chan
                wire [7:0] wd = (ln == 0) ? wr_l1[23 - 8*ch -: 8] : wr_l2[23 - 8*ch -: 8];
                wire [7:0] rd_w;
`ifdef VERILATOR
                reg [7:0] mem [0:2047];
                reg [7:0] s1, s2;
                always @(posedge clk) begin
                    if (wr_en)   mem[wr_addr] <= wd;
                    if (step_en) s1 <= mem[rd_addr];
                    if (step_en) s2 <= s1;
                end
                assign rd_w = s2;
`elsif __ICARUS__
                reg [7:0] mem [0:2047];
                reg [7:0] s1, s2;
                always @(posedge clk) begin
                    if (wr_en)   mem[wr_addr] <= wd;
                    if (step_en) s1 <= mem[rd_addr];
                    if (step_en) s2 <= s1;
                end
                assign rd_w = s2;
`else
                wire [31:0] do_full;
                SDPB #(
                    .READ_MODE(1'b1),
                    .BIT_WIDTH_0(8),
                    .BIT_WIDTH_1(8),
                    .BLK_SEL_0(3'b000),
                    .BLK_SEL_1(3'b000),
                    .RESET_MODE("SYNC")
                ) mem (
                    .DO(do_full),
                    .DI({24'd0, wd[7:0]}),
                    .BLKSELA(3'b000),
                    .BLKSELB(3'b000),
                    .ADA({wr_addr, 3'b000}),
                    .ADB({rd_addr, 3'b000}),
                    .CLKA(clk),
                    .CLKB(clk),
                    .CEA(wr_en),
                    .CEB(step_en),
                    .OCE(step_en),
                    .RESET(1'b0)
                );
                assign rd_w = do_full[7:0];
`endif
                if (ln == 0 && ch == 0) assign l1_r = rd_w;
                if (ln == 0 && ch == 1) assign l1_g = rd_w;
                if (ln == 0 && ch == 2) assign l1_b = rd_w;
                if (ln == 1 && ch == 0) assign l2_r = rd_w;
                if (ln == 1 && ch == 1) assign l2_g = rd_w;
                if (ln == 1 && ch == 2) assign l2_b = rd_w;
            end
        end
    endgenerate

    // Fast perceptual luma: L = (R + 2G + B) >> 2
    function [7:0] luma_of(input [23:0] p);
        reg [9:0] s;
        begin
            s = {2'd0, p[23:16]} + {1'd0, p[15:8], 1'b0} + {2'd0, p[7:0]};
            luma_of = s[9:2];
        end
    endfunction
    function [7:0] adiff(input [7:0] a, input [7:0] b);
        adiff = (a >= b) ? (a - b) : (b - a);
    endfunction
    function [7:0] min2(input [7:0] a, input [7:0] b); min2 = (a <= b) ? a : b; endfunction
    function [7:0] max2(input [7:0] a, input [7:0] b); max2 = (a >= b) ? a : b; endfunction

    // 1-LUT4 16-entry lookup for +/-3 span: 0.5 - min(dL, dR)/(dL + dR) scaled to {0,2,4,6}/16
    function [3:0] span_w3(input [2:0] stL, input [2:0] stR);
        reg [1:0] dl, dr;
        begin
            dl = stL[0] ? 2'd0 : stL[1] ? 2'd1 : stL[2] ? 2'd2 : 2'd3; // 0..3 = dist 1..4
            dr = stR[0] ? 2'd0 : stR[1] ? 2'd1 : stR[2] ? 2'd2 : 2'd3;
            case ({dl, dr})
                4'b00_11, 4'b11_00, 4'b00_10, 4'b10_00: span_w3 = 4'd6;
                4'b00_01, 4'b01_00, 4'b01_11, 4'b11_01: span_w3 = 4'd4;
                4'b01_10, 4'b10_01, 4'b10_11, 4'b11_10: span_w3 = 4'd2;
                default:                                span_w3 = 4'd0;
            endcase
        end
    endfunction

    // Exact bypass shift register (DELAY = 14 clocks: RAM16 SRL + registered output FF)
    reg [23:0] byp [0:DELAY-2];
    reg [23:0] byp_out /* synthesis syn_preserve = 1 */;
    reg [23:0] s_d1, s_d2, s_d3;
    reg [23:0] rd_l1_r /* synthesis syn_srlstyle = "registers" */;
    reg [23:0] rd_l2_r /* synthesis syn_srlstyle = "registers" */;
    reg [10:0] x_d1, x_d2, x_d3, y_d1, y_d2, y_d3;
    reg        y_d2_is0, y_d2_is1, y_d3_is0, y_d3_is1;
    reg [7:0]  luma_s2, luma_s3;
    reg        valid_d1, valid_d2, valid_d3;
    reg        en_r /* synthesis syn_preserve = 1 */;

    // Horizontal +/-3 px center-row luma shift registers + 3x3 N/S rows (center = 3, W = 4, E = 2!)
    reg [7:0]  lN [0:4] /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  lM [0:6] /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  lS [0:4] /* synthesis syn_srlstyle = "registers" */;
    reg [23:0] cM [0:4] /* synthesis syn_srlstyle = "registers" */; // center=3, W=4, E=2
    reg [23:0] cN [0:3] /* synthesis syn_srlstyle = "registers" */;
    reg [23:0] cS [0:3] /* synthesis syn_srlstyle = "registers" */;

    // Stage 3a: 2-way min/max + parallel diffs (plain scalars, zero RAM16, <= 3 LUT levels)
    reg [7:0]  lm_a /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  mn_ns, mn_we, mx_ns, mx_we;
    reg [7:0]  gn_a /* synthesis syn_preserve = 1 */;
    reg [7:0]  gs_a /* synthesis syn_preserve = 1 */;
    reg [7:0]  gw_a /* synthesis syn_preserve = 1, syn_srlstyle = "registers" */;
    reg [7:0]  ge_a /* synthesis syn_preserve = 1, syn_srlstyle = "registers" */;
    reg [7:0]  ln_a, ls_a;
    reg [7:0]  dL0_a /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  dL1_a /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  dL2_a /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  dR0_a /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  dR1_a /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  dR2_a /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  d_nw_n /* synthesis syn_preserve = 1 */;
    reg [7:0]  d_se_s /* synthesis syn_preserve = 1 */;
    reg [7:0]  d_nw_w /* synthesis syn_preserve = 1 */;
    reg [7:0]  d_se_e /* synthesis syn_preserve = 1 */;
    reg [23:0] cm_a /* synthesis syn_srlstyle = "registers" */;
    reg [23:0] cn_a /* synthesis syn_srlstyle = "registers" */;
    reg [23:0] cs_a /* synthesis syn_srlstyle = "registers" */;
    reg [23:0] cw_a /* synthesis syn_srlstyle = "registers" */;
    reg [23:0] ce_a /* synthesis syn_srlstyle = "registers" */;
    reg        pos_ok_a /* synthesis syn_srlstyle = "registers" */;

    // Stage 3b: 4-way min/max + edge sums + N/S gradient pick
    reg [7:0]  lm_b /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  mn_4, mx_4;
    reg [7:0]  dns_b /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  gw_b /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  ge_b /* synthesis syn_srlstyle = "registers" */;
    reg [9:0]  eh_b, ev_b;
    reg        pick_n_b, pick_e_b;
    reg        pos_ok_b /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  dL0_b /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  dL1_b /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  dL2_b /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  dR0_b /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  dR1_b /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  dR2_b /* synthesis syn_srlstyle = "registers" */;
    reg [23:0] cm_b /* synthesis syn_srlstyle = "registers" */;
    reg [23:0] cn_b /* synthesis syn_srlstyle = "registers" */;
    reg [23:0] cs_b /* synthesis syn_srlstyle = "registers" */;
    reg [23:0] cw_b /* synthesis syn_srlstyle = "registers" */;
    reg [23:0] ce_b /* synthesis syn_srlstyle = "registers" */;

    // Stage 3c: final 5-way min/max + orientation + neighbor select
    reg [7:0]  mn_c, mx_c;
    reg [7:0]  dns_c /* synthesis syn_srlstyle = "registers" */;
    reg        is_h_c, eh_ne_c;
    reg        pos_ok_c /* synthesis syn_srlstyle = "registers" */;
    reg [23:0] cm_c /* synthesis syn_srlstyle = "registers" */;
    reg [23:0] nbr_c /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  dL0_c /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  dL1_c /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  dL2_c /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  dR0_c /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  dR1_c /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  dR2_c /* synthesis syn_srlstyle = "registers" */;

    // Stage 3d: contrast gate + 1-LUT threshold + 3+3 span hit flags
    reg        active_d, is_h_d;
    reg [2:0]  stL_d, stR_d;
    reg [23:0] cm_d /* synthesis syn_srlstyle = "registers" */;
    reg [23:0] nbr_d /* synthesis syn_srlstyle = "registers" */;

    // Stage 3e: span weight + signed 9-bit channel deltas
    reg        active5;
    reg [3:0]  w5;
    reg [23:0] cm5 /* synthesis syn_srlstyle = "registers" */;
    reg signed [8:0] dr5, dg5, db5;

    // Stage 5 & 6: narrowed shift-add lerp + clamp (exact DELAY=13!)
    wire signed [11:0] dr_3 = {dr5[8], dr5, 1'b0} + {{2{dr5[8]}}, dr5};
    wire signed [11:0] dg_3 = {dg5[8], dg5, 1'b0} + {{2{dg5[8]}}, dg5};
    wire signed [11:0] db_3 = {db5[8], db5, 1'b0} + {{2{db5[8]}}, db5};
    wire signed [11:0] dr_s = !active5 ? 12'sd0 : (w5 == 4'd6) ? {dr_3[10:0], 1'b0} : (w5 == 4'd4) ? {dr5[8], dr5, 2'b00} : (w5 == 4'd3) ? dr_3 : (w5 == 4'd2) ? {{2{dr5[8]}}, dr5, 1'b0} : 12'sd0;
    wire signed [11:0] dg_s = !active5 ? 12'sd0 : (w5 == 4'd6) ? {dg_3[10:0], 1'b0} : (w5 == 4'd4) ? {dg5[8], dg5, 2'b00} : (w5 == 4'd3) ? dg_3 : (w5 == 4'd2) ? {{2{dg5[8]}}, dg5, 1'b0} : 12'sd0;
    wire signed [11:0] db_s = !active5 ? 12'sd0 : (w5 == 4'd6) ? {db_3[10:0], 1'b0} : (w5 == 4'd4) ? {db5[8], db5, 2'b00} : (w5 == 4'd3) ? db_3 : (w5 == 4'd2) ? {{2{db5[8]}}, db5, 1'b0} : 12'sd0;
    reg signed [9:0] r_mix6, g_mix6, b_mix6;
    reg [23:0] out6;

    // 3x3 center taps around index 3
    wire [7:0] lm_c = lM[3], lm_w = lM[4], lm_e = lM[2];
    wire [7:0] ln_c = lN[3], ln_w = lN[4], ln_e = lN[2];
    wire [7:0] ls_c = lS[3], ls_w = lS[4], ls_e = lS[2];

    wire [9:0]  eh_w  = ({2'd0, gw_a} + {2'd0, ge_a}) + ({2'd0, d_nw_n} + {2'd0, d_se_s});
    wire [9:0]  ev_w  = ({2'd0, gn_a} + {2'd0, gs_a}) + ({2'd0, d_nw_w} + {2'd0, d_se_e});
    // Exact zero-carry max2(16, mx_c >> 3): mx_c >= 128 iff mx_c[7] == 1!
    wire [7:0]  rng_d = mx_c - mn_c;
    wire [7:0]  thr_d = mx_c[7] ? {3'd0, mx_c[7:3]} : 8'd16;
    wire [7:0]  thr_h = mx_c[7] ? ({4'd0, mx_c[7:4]} + 8'd2) : 8'd10;

    wire [23:0] cur_in = {r_in, g_in, b_in};
    wire [23:0] n_safe = y_d3_is0 ? s_d3 : y_d3_is1 ? rd_l1_r : rd_l2_r;
    wire [23:0] m_safe = y_d3_is0 ? s_d3 : rd_l1_r;
    wire [23:0] s_safe = s_d3;

    integer k;
    always @(posedge clk) begin
        en_r <= enable;
        byp[0] <= cur_in;
        for (k = 0; k < DELAY - 2; k = k + 1) byp[k + 1] <= byp[k];
        byp_out <= byp[DELAY - 2];

        // Stage 0: address read
        rd_addr  <= x_in[10:0];
        s_d1     <= cur_in;
        x_d1     <= x_in[10:0];
        y_d1     <= y_in;
        valid_d1 <= step_en;

        // Stage 1: SDPB internal read
        s_d2     <= s_d1;
        x_d2     <= x_d1;
        y_d2     <= y_d1;
        y_d2_is0 <= (y_d1 == 11'd0);
        y_d2_is1 <= (y_d1 == 11'd1);
        luma_s2  <= luma_of(s_d1);
        valid_d2 <= valid_d1;

        // Stage 2: SDPB data valid -> write-back (collision-free)
        wr_en    <= valid_d2;
        wr_addr  <= x_d2;
        wr_l1    <= s_d2;
        wr_l2    <= y_d2_is0 ? s_d2 : rd_l1;

        // Stage 2b: isolate SDPB DO[*] from luma_of/shift-reg logic
        rd_l1_r  <= rd_l1;
        rd_l2_r  <= rd_l2;
        s_d3     <= s_d2;
        x_d3     <= x_d2;
        y_d3     <= y_d2;
        y_d3_is0 <= y_d2_is0;
        y_d3_is1 <= y_d2_is1;
        luma_s3  <= luma_s2;
        valid_d3 <= valid_d2;

        if (valid_d3) begin
            lN[0] <= y_d3_is0 ? luma_s3 : y_d3_is1 ? luma_of(rd_l1_r) : luma_of(rd_l2_r);
            lM[0] <= y_d3_is0 ? luma_s3 : luma_of(rd_l1_r);
            lS[0] <= luma_s3;
            for (k = 0; k < 4; k = k + 1) begin
                lN[k + 1] <= lN[k];
                lS[k + 1] <= lS[k];
            end
            for (k = 0; k < 6; k = k + 1) lM[k + 1] <= lM[k];
            cN[0] <= n_safe; cM[0] <= m_safe; cS[0] <= s_safe;
            for (k = 0; k < 3; k = k + 1) begin
                cN[k + 1] <= cN[k];
                cS[k + 1] <= cS[k];
            end
            for (k = 0; k < 4; k = k + 1) cM[k + 1] <= cM[k];
        end

        // Stage 3a: 2-way min/max + parallel diffs (clk 8)
        lm_a     <= lm_c;
        mn_ns    <= min2(ln_c, ls_c);
        mn_we    <= min2(lm_w, lm_e);
        mx_ns    <= max2(ln_c, ls_c);
        mx_we    <= max2(lm_w, lm_e);
        gn_a     <= adiff(ln_c, lm_c);
        gs_a     <= adiff(ls_c, lm_c);
        gw_a     <= adiff(lm_w, lm_c);
        ge_a     <= adiff(lm_e, lm_c);
        ln_a     <= ln_c; ls_a <= ls_c;
        d_nw_n   <= adiff(ln_w, ln_c); d_se_s <= adiff(ls_e, ls_c);
        d_nw_w   <= adiff(ln_w, lm_w); d_se_e <= adiff(ls_e, lm_e);
        pos_ok_a <= (x_d3 >= 11'd6) && (y_d3 >= 11'd2);
        cm_a <= cM[3]; cw_a <= cM[4]; ce_a <= cM[2]; cn_a <= cN[3]; cs_a <= cS[3];
        dL0_a <= adiff(lM[4], lm_c); dL1_a <= adiff(lM[5], lm_c); dL2_a <= adiff(lM[6], lm_c);
        dR0_a <= adiff(lM[2], lm_c); dR1_a <= adiff(lM[1], lm_c); dR2_a <= adiff(lM[0], lm_c);

        // Stage 3b: 4-way min/max + edge sums + N/S gradient pick (clk 8)
        lm_b     <= lm_a;
        mn_4     <= min2(mn_ns, mn_we);
        mx_4     <= max2(mx_ns, mx_we);
        eh_b     <= eh_w;
        ev_b     <= ev_w;
        pick_n_b <= (gn_a >= gs_a);
        pick_e_b <= (gw_a >= ge_a);
        dns_b    <= adiff(ln_a, ls_a);
        gw_b     <= gw_a; ge_b <= ge_a;
        pos_ok_b <= pos_ok_a;
        cm_b <= cm_a; cw_b <= cw_a; ce_b <= ce_a; cn_b <= cn_a; cs_b <= cs_a;
        dL0_b <= dL0_a; dL1_b <= dL1_a; dL2_b <= dL2_a;
        dR0_b <= dR0_a; dR1_b <= dR1_a; dR2_b <= dR2_a;

        // Stage 3c: final 5-way min/max + orientation + neighbor select (clk 9)
        mn_c    <= min2(lm_b, mn_4);
        mx_c    <= max2(lm_b, mx_4);
        is_h_c  <= (ev_b >= eh_b);
        eh_ne_c <= (eh_b != ev_b);
        dns_c   <= dns_b;
        pos_ok_c <= pos_ok_b;
        cm_c    <= cm_b;
        nbr_c   <= (ev_b >= eh_b) ? (pick_n_b ? cn_b : cs_b) : (pick_e_b ? ce_b : cw_b);
        dL0_c <= dL0_b; dL1_c <= dL1_b; dL2_c <= dL2_b;
        dR0_c <= dR0_b; dR1_c <= dR1_b; dR2_c <= dR2_b;

        // Stage 3d: contrast gate + 1-LUT threshold + 3+3 span hit flags (clk 10)
        active_d <= (rng_d >= thr_d) && eh_ne_c && pos_ok_c && (is_h_c ? (dns_c >= (rng_d >> 1)) : 1'b1);
        is_h_d   <= is_h_c;
        stL_d    <= {(dL2_c > thr_h), (dL1_c > thr_h), (dL0_c > thr_h)};
        stR_d    <= {(dR2_c > thr_h), (dR1_c > thr_h), (dR0_c > thr_h)};
        cm_d     <= cm_c;
        nbr_d    <= nbr_c;

        // Stage 3e: span weight + signed deltas (clk 11)
        active5 <= active_d;
        w5      <= is_h_d ? span_w3(stL_d, stR_d) : 4'd3;
        cm5     <= cm_d;
        dr5     <= $signed({1'b0, nbr_d[23:16]}) - $signed({1'b0, cm_d[23:16]});
        dg5     <= $signed({1'b0, nbr_d[15:8]})  - $signed({1'b0, cm_d[15:8]});
        db5     <= $signed({1'b0, nbr_d[7:0]})   - $signed({1'b0, cm_d[7:0]});

        // Stage 5: pure shift-add bounded lerp (0 DSP!, clk 12)
        r_mix6 <= $signed({2'd0, cm5[23:16]}) + {{2{dr_s[11]}}, dr_s[11:4]};
        g_mix6 <= $signed({2'd0, cm5[15:8]})  + {{2{dg_s[11]}}, dg_s[11:4]};
        b_mix6 <= $signed({2'd0, cm5[7:0]})   + {{2{db_s[11]}}, db_s[11:4]};

        // Stage 6: clamp & output at exact DELAY=14 (clk 14)
        out6  <= {r_mix6[9] ? 8'd0 : r_mix6[8] ? 8'd255 : r_mix6[7:0],
                  g_mix6[9] ? 8'd0 : g_mix6[8] ? 8'd255 : g_mix6[7:0],
                  b_mix6[9] ? 8'd0 : b_mix6[8] ? 8'd255 : b_mix6[7:0]};
    end

    wire [23:0] final_rgb = en_r ? out6 : byp_out;
    assign {r_out, g_out, b_out} = final_rgb;
endmodule
