// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
// Wave III Pre-upscale 54 MHz Pre-Filter v2 (`C3_pre` / `c3ab_best`):
// - Checkerboard-selective RGB565 Bayer Y de-dither (strict 4-cardinal + grad-inv Laplacian + iso-dot)
// - Cosited 1D vertical [1, 2, 1] / 4 Bayer chroma de-stripe with exact even-col Y guide
// - Zero-bias tie-break rounding toward center pixel (eliminates +0.5 drift!)
// - Preserves legacy 2D halo-free CAS sharpening when cas_en=1 (CRISP mode)
// - 2 explicit 1024x16 SDPB row buffers (0 extra BSRAM, 0 DSP, net smaller than Wave I soft_res!)
// - When !enable (SHARP / SMOOTH), pure 0-cycle wire bypass guarantees bit-exact legacy modes.
module pre_filter (
    input  wire        clk54,
    input  wire        reset,
    input  wire        enable,          // 1 for CRISP (2) and ULTRA/RAISR (3)
    input  wire        cas_en,          // 1 for CRISP (2); 0 for ULTRA/RAISR (3) to avoid 1x pre-ringing
    input  wire        fast,            // 1 for 480p/576p, 0 for 240p/480i/576i/288p
    input  wire        pal,             // 1 for 576/288 rows, 0 for 480/240 rows
    input  wire        in_write,
    input  wire [5:0]  in_row,          // 0..39 (mod 40)
    input  wire [9:0]  in_col,          // 0..719
    input  wire [15:0] in_point,        // {Y[7:0], C[7:0]}
    input  wire        in_started,
    output wire        out_write,
    output wire [5:0]  out_row,
    output wire [9:0]  out_col,
    output wire [15:0] out_point,
    output wire        out_started
);
    // ------------------------------------------------------------ 2x explicit 1024x16 SDPB row buffers
    reg        rd_en;
    reg [9:0]  rd_col;
    reg        wr_en_b;
    reg [9:0]  wr_col_b;
    reg [15:0] wr_m1_b, wr_m2_b;
    wire [15:0] rd_m1, rd_m2;

    genvar b;
    generate
        for (b = 0; b < 2; b = b + 1) begin : rbuf
            wire [15:0] wd = (b == 0) ? wr_m1_b : wr_m2_b;
`ifdef VERILATOR
            reg [15:0] mem [0:1023];
            reg [15:0] s1, s2;
            always @(posedge clk54) begin
                if (wr_en_b) mem[wr_col_b] <= wd;
                if (rd_en)   s1 <= mem[rd_col];
                s2 <= s1;
            end
            if (b == 0) assign rd_m1 = s2; else assign rd_m2 = s2;
`elsif __ICARUS__
            reg [15:0] mem [0:1023];
            reg [15:0] s1, s2;
            always @(posedge clk54) begin
                if (wr_en_b) mem[wr_col_b] <= wd;
                if (rd_en)   s1 <= mem[rd_col];
                s2 <= s1;
            end
            if (b == 0) assign rd_m1 = s2; else assign rd_m2 = s2;
`else
            wire [31:0] do_full;
            SDPB #(
                .READ_MODE(1'b1),
                .BIT_WIDTH_0(16),
                .BIT_WIDTH_1(16),
                .BLK_SEL_0(3'b000),
                .BLK_SEL_1(3'b000),
                .RESET_MODE("SYNC")
            ) mem (
                .DO(do_full),
                .DI({16'd0, wd}),
                .BLKSELA(3'b000),
                .BLKSELB(3'b000),
                .ADA({wr_col_b, 4'b0011}),
                .ADB({rd_col,   4'b0000}),
                .CLKA(clk54),
                .CLKB(clk54),
                .CEA(wr_en_b),
                .CEB(rd_en),
                .OCE(1'b1),
                .RESET(1'b0)
            );
            if (b == 0) assign rd_m1 = do_full[15:0]; else assign rd_m2 = do_full[15:0];
`endif
        end
    endgenerate

    // ------------------------------------------------------------ helper functions (0 DSP)
    function [7:0] adiff(input [7:0] a, input [7:0] b);
        reg [8:0] d;
        begin
            d = {1'b0, a} - {1'b0, b};
            adiff = d[8] ? (b - a) : d[7:0];
        end
    endfunction

    function [7:0] min2(input [7:0] a, input [7:0] b);
        min2 = (a <= b) ? a : b;
    endfunction
    function [7:0] max2(input [7:0] a, input [7:0] b);
        max2 = (a >= b) ? a : b;
    endfunction

    // ------------------------------------------------------------ row/pixel pipeline (clk54)
    reg        v1, v2, v3, is_flush1, is_flush2, is_flush3;
    reg [5:0]  r1, r2, r3, cur_row_idx;
    reg [9:0]  c1, c2, c3;
    reg [15:0] p1, p2, p3;
    reg        first_row_seen;
    reg        flush_pend, flushing;
    reg [9:0]  flush_col;
    reg        flush_tick;
    reg [5:0]  last_m40;
    reg [9:0]  abs_row;
    wire [9:0] last_abs = pal ? (fast ? 10'd575 : 10'd287) : (fast ? 10'd479 : 10'd239);

    // Horizontal 3x4 shift windows aligned to center col = st_col = c3 - 2 (index 1):
    //   yt/ym/yb[0..3] and ct/cm/cb[0..3] (cosited Y guide uses idx 0 on odd col, idx 1 on even col!)
    reg [7:0] yt [0:3], ym [0:3], yb [0:3];
    reg [7:0] ct [0:3], cm [0:3], cb [0:3];
    reg        st_v, st_is6;
    reg [5:0]  st_row, tail_row;
    reg [9:0]  st_col, tail_col;
    reg [1:0]  tail_left;
    reg        tail_active, tail_is6;

    // 3-stage pipelined calc (st -> p1 -> p2 -> f) for >100 MHz on clk54!
    reg        p1_v, p2_v, f_v, p1_is6, p2_is6, f_is6;
    reg [5:0]  p1_row, p2_row, f_row;
    reg [9:0]  p1_col, p2_col, f_col;

    // Stage p1: signed diffs, binomial sum, Laplacian terms, chroma vertical test, CAS stats
    reg        p1_card_pos, p1_card_neg, p1_diag_ge0, p1_diag_le0;
    reg [7:0]  p1_mx_card, p1_mx_diag;
    reg signed [10:0] p1_lh, p1_lv, p1_ld1, p1_ld2;
    reg [11:0] p1_y_sum;
    reg [7:0]  p1_yc, p1_cc;
    reg        p1_c_hit;
    reg [9:0]  p1_c_sum;
    reg [7:0]  p1_mn5, p1_mx5, p1_mnd, p1_mxd;
    reg signed [12:0] p1_lap8;

    // Stage p2: final hit decisions + zero-bias rounded candidates + CAS span/hp8
    reg        p2_y_hit, p2_c_hit;
    reg [7:0]  p2_y_bin, p2_c_v, p2_yc, p2_cc;
    reg [7:0]  p2_mn, p2_mx, p2_span;
    reg signed [12:0] p2_hp8;

    // Stage f: registered filtered outputs
    reg        f_y_hit;
    reg [7:0]  fy_bin, fc_out, fy_cas, f_yc;
    reg        pf_wr, pf_st;
    reg [5:0]  pf_row;
    reg [9:0]  pf_col;
    reg [15:0] pf_pt;
    reg        en_r;

    // Tuned C3_pre thresholds (strictly from sr_dataset_train)
    wire [7:0]  t_chk      = fast ? 8'd10 : 8'd8;
    wire [7:0]  t_diag     = fast ? 8'd4  : 8'd3;
    wire [7:0]  t_iso_amp  = fast ? 8'd8  : 8'd6;
    wire [7:0]  t_iso_span = fast ? 8'd12 : 8'd10;
    wire [10:0] t_lap      = {2'd0, t_chk, 1'b0}; // 2 * t_chk
    wire [7:0]  t_c_amp    = fast ? 8'd8  : 8'd6;
    wire [7:0]  t_y_v      = fast ? 8'd16 : 8'd12;
    wire [7:0]  t_cor      = fast ? 8'd10 : 8'd8;

    // Combinational helpers for st -> p1
    wire signed [8:0] dn_w  = $signed({1'b0, yt[1]}) - $signed({1'b0, ym[1]});
    wire signed [8:0] ds_w  = $signed({1'b0, yb[1]}) - $signed({1'b0, ym[1]});
    wire signed [8:0] dw_w  = $signed({1'b0, ym[0]}) - $signed({1'b0, ym[1]});
    wire signed [8:0] de_w  = $signed({1'b0, ym[2]}) - $signed({1'b0, ym[1]});
    wire signed [8:0] dnw_w = $signed({1'b0, yt[0]}) - $signed({1'b0, ym[1]});
    wire signed [8:0] dne_w = $signed({1'b0, yt[2]}) - $signed({1'b0, ym[1]});
    wire signed [8:0] dsw_w = $signed({1'b0, yb[0]}) - $signed({1'b0, ym[1]});
    wire signed [8:0] dse_w = $signed({1'b0, yb[2]}) - $signed({1'b0, ym[1]});

    wire [7:0] mx_card_w = max2(max2(adiff(yt[1], ym[1]), adiff(yb[1], ym[1])),
                                max2(adiff(ym[0], ym[1]), adiff(ym[2], ym[1])));
    wire [7:0] mx_diag_w = max2(max2(adiff(yt[0], ym[1]), adiff(yt[2], ym[1])),
                                max2(adiff(yb[0], ym[1]), adiff(yb[2], ym[1])));
    wire [11:0] y_sum_w  = ({4'd0, yt[0]} + {4'd0, yt[2]} + {4'd0, yb[0]} + {4'd0, yb[2]})
                         + (({4'd0, yt[1]} + {4'd0, yb[1]} + {4'd0, ym[0]} + {4'd0, ym[2]}) << 1)
                         + {2'd0, ym[1], 2'd0};

    // Cosited blue-first 4:2:2 Y vertical guide: odd col (Cr) uses even col st_col-1 (idx 0)
    wire [7:0] yt_g = st_col[0] ? yt[0] : yt[1];
    wire [7:0] ym_g = st_col[0] ? ym[0] : ym[1];
    wire [7:0] yb_g = st_col[0] ? yb[0] : yb[1];
    wire signed [8:0] cdn_w = $signed({1'b0, ct[1]}) - $signed({1'b0, cm[1]});
    wire signed [8:0] cds_w = $signed({1'b0, cb[1]}) - $signed({1'b0, cm[1]});
    wire       c_same_v = ((cdn_w > 9'sd0) && (cds_w > 9'sd0)) || ((cdn_w < 9'sd0) && (cds_w < 9'sd0));
    wire       c_amp_ok = (adiff(ct[1], cm[1]) <= t_c_amp) && (adiff(cb[1], cm[1]) <= t_c_amp);
    wire       c_y_ok   = (adiff(yt_g, ym_g) <= t_y_v) && (adiff(yb_g, ym_g) <= t_y_v);
    wire [9:0] c_sum_w  = {2'd0, ct[1]} + {1'd0, cm[1], 1'd0} + {2'd0, cb[1]};

    // Combinational helpers for p1 -> p2 (C3a hit decisions & zero-bias rounding)
    wire [7:0] mn9_w  = min2(p1_mn5, p1_mnd);
    wire [7:0] mx9_w  = max2(p1_mx5, p1_mxd);
    wire [7:0] sp9_w  = mx9_w - mn9_w;
    wire [10:0] alh_w = p1_lh[10] ? (-p1_lh) : p1_lh;
    wire [10:0] alv_w = p1_lv[10] ? (-p1_lv) : p1_lv;
    wire [10:0] ald1_w = p1_ld1[10] ? (-p1_ld1) : p1_ld1;
    wire [10:0] ald2_w = p1_ld2[10] ? (-p1_ld2) : p1_ld2;
    wire       lap_same = ((p1_lh > 11'sd0) && (p1_lv > 11'sd0)) || ((p1_lh < 11'sd0) && (p1_lv < 11'sd0));
    wire       hit_chk_w = (p1_card_pos || p1_card_neg) && (p1_mx_card <= t_chk) && (p1_mx_diag <= t_diag);
    wire       hit_lap_w = lap_same && (alh_w >= 11'd2) && (alv_w >= 11'd2)
                         && (alh_w <= t_lap) && (alv_w <= t_lap)
                         && (ald1_w <= {3'd0, t_diag}) && (ald2_w <= {3'd0, t_diag})
                         && ({3'd0, sp9_w} <= t_lap);
    wire       hit_iso_w = ((p1_card_pos && p1_diag_ge0) || (p1_card_neg && p1_diag_le0))
                         && (p1_mx_card <= t_iso_amp) && (p1_mx_diag <= t_iso_amp)
                         && (sp9_w <= t_iso_span);

    wire [11:0] y_bin_acc = (p1_y_sum > {p1_yc, 4'd0}) ? (p1_y_sum + 12'd7) : (p1_y_sum + 12'd8);
    wire [7:0]  y_bin_raw = y_bin_acc[11:4];
    wire [7:0]  y_bin_clp = (y_bin_raw < 8'd16) ? 8'd16 : (y_bin_raw > 8'd235) ? 8'd235 : y_bin_raw;

    wire [9:0]  c_v_acc   = (p1_c_sum > {p1_cc, 2'd0}) ? (p1_c_sum + 10'd1) : (p1_c_sum + 10'd2);
    wire [7:0]  c_v_raw   = c_v_acc[9:2];
    wire [7:0]  c_v_clp   = (c_v_raw < 8'd16) ? 8'd16 : (c_v_raw > 8'd240) ? 8'd240 : c_v_raw;

    wire [7:0] p2_mn_w   = ({1'b0, p1_mn5} + {1'b0, mn9_w}) >> 1;
    wire [7:0] p2_mx_w   = ({1'b0, p1_mx5} + {1'b0, mx9_w}) >> 1;

    // CAS path (p2 -> f, only selected when cas_en=1 and !y_hit)
    wire signed [12:0] delta8_w = (p2_span <= t_cor) ? 13'sd0
                                : (p2_span <= 8'd96) ? p2_hp8
                                : (p2_span <= 8'd160) ? (p2_hp8 >>> 1)
                                :                       (p2_hp8 >>> 2);
    wire signed [10:0] y_sh_s   = $signed({3'd0, p2_yc}) + delta8_w[10:0];
    wire [7:0] y_sh_raw = y_sh_s[10] ? 8'd0 : |y_sh_s[9:8] ? 8'd255 : y_sh_s[7:0];
    wire [7:0] y_sh_c   = (y_sh_raw < p2_mn) ? p2_mn : (y_sh_raw > p2_mx) ? p2_mx : y_sh_raw;

    wire [7:0] m1_y  = (r3 == 6'd0 && !first_row_seen) ? p3[15:8] : rd_m1[15:8];
    wire [7:0] m1_c  = (r3 == 6'd0 && !first_row_seen) ? p3[7:0]  : rd_m1[7:0];
    wire [7:0] m2_y  = (abs_row <= 10'd1) ? m1_y : rd_m2[15:8];
    wire [7:0] m2_c  = (abs_row <= 10'd1) ? m1_c : rd_m2[7:0];
    wire [7:0] bot_y = is_flush3 ? m1_y : p3[15:8];
    wire [7:0] bot_c = is_flush3 ? m1_c : p3[7:0];

    wire       req_flush = flushing && flush_tick;
    wire       fire      = in_write || req_flush;
    wire [5:0] row_m1_w  = (cur_row_idx == 6'd0) ? 6'd39 : (cur_row_idx - 6'd1);

    always @(posedge clk54) begin
        en_r      <= enable;
        rd_en     <= 1'b0;
        wr_en_b   <= 1'b0;
        v1        <= 1'b0;
        v2        <= v1;
        v3        <= v2;
        is_flush1 <= 1'b0;
        is_flush2 <= is_flush1;
        is_flush3 <= is_flush2;
        st_v      <= 1'b0;
        p1_v      <= 1'b0;
        p2_v      <= 1'b0;
        f_v       <= 1'b0;
        pf_wr     <= 1'b0;

        if (reset || !enable) begin
            first_row_seen <= 1'b0;
            flush_pend     <= 1'b0;
            flushing       <= 1'b0;
            flush_col      <= 10'd0;
            flush_tick     <= 1'b0;
            tail_active    <= 1'b0;
            tail_is6       <= 1'b0;
            tail_row       <= 6'd0;
            tail_col       <= 10'd0;
            tail_left      <= 2'd0;
            abs_row        <= 10'd0;
            cur_row_idx    <= 6'd0;
            pf_st          <= in_started;
        end else begin
            // Track flush of the final row (emitted after last active pixel finishes)
            if (flushing) begin
                flush_tick <= !flush_tick;
                if (flush_tick) begin
                    if (flush_col == 10'd719) begin
                        flushing   <= 1'b0;
                        flush_col  <= 10'd0;
                        flush_tick <= 1'b0;
                    end else
                        flush_col <= flush_col + 10'd1;
                end
            end else if (flush_pend && !in_write && !v1 && !v2 && !v3 && !tail_active) begin
                flush_pend <= 1'b0;
                flushing   <= 1'b1;
                flush_col  <= 10'd0;
                flush_tick <= 1'b1;
            end

            // Stage 0: issue read (collision-free: write happens 2 clk later!)
            if (fire) begin
                rd_en     <= 1'b1;
                rd_col    <= req_flush ? flush_col : in_col;
                v1        <= 1'b1;
                is_flush1 <= req_flush;
                r1        <= req_flush ? last_m40 : in_row;
                c1        <= req_flush ? flush_col : in_col;
                p1        <= req_flush ? 16'h1080 : in_point;
                if (in_write) begin
                    if (in_col == 10'd0) begin
                        cur_row_idx <= in_row;
                        if (in_row == 6'd0 && !first_row_seen) begin
                            abs_row        <= 10'd0;
                            first_row_seen <= 1'b1;
                        end else if (in_row == 6'd0 && abs_row >= last_abs - 10'd2) begin
                            abs_row <= 10'd0;
                        end else begin
                            abs_row <= abs_row + 10'd1;
                        end
                    end
                    if (in_col == 10'd719 && abs_row == last_abs) begin
                        flush_pend <= 1'b1;
                        last_m40   <= in_row;
                    end
                end
            end
            r2 <= r1; c2 <= c1; p2 <= p1;
            r3 <= r2; c3 <= c2; p3 <= p2;

            // Stage 3: SDPB read data valid -> write back & shift 3x4 windows
            if (v3) begin
                if (!is_flush3) begin
                    wr_en_b  <= 1'b1;
                    wr_col_b <= c3;
                    wr_m1_b  <= p3;
                    wr_m2_b  <= {m1_y, m1_c};
                end
                if (is_flush3 || abs_row >= 10'd1) begin
                    if (c3 == 10'd0) begin
                        yt[0] <= m2_y; yt[1] <= m2_y; yt[2] <= m2_y; yt[3] <= m2_y;
                        ym[0] <= m1_y; ym[1] <= m1_y; ym[2] <= m1_y; ym[3] <= m1_y;
                        yb[0] <= bot_y; yb[1] <= bot_y; yb[2] <= bot_y; yb[3] <= bot_y;
                        ct[0] <= m2_c; ct[1] <= m2_c; ct[2] <= m2_c; ct[3] <= m2_c;
                        cm[0] <= m1_c; cm[1] <= m1_c; cm[2] <= m1_c; cm[3] <= m1_c;
                        cb[0] <= bot_c; cb[1] <= bot_c; cb[2] <= bot_c; cb[3] <= bot_c;
                        st_v  <= 1'b0;
                    end else begin
                        yt[0] <= yt[1]; yt[1] <= yt[2]; yt[2] <= yt[3]; yt[3] <= m2_y;
                        ym[0] <= ym[1]; ym[1] <= ym[2]; ym[2] <= ym[3]; ym[3] <= m1_y;
                        yb[0] <= yb[1]; yb[1] <= yb[2]; yb[2] <= yb[3]; yb[3] <= bot_y;
                        ct[0] <= ct[1]; ct[1] <= ct[2]; ct[2] <= ct[3]; ct[3] <= m2_c;
                        cm[0] <= cm[1]; cm[1] <= cm[2]; cm[2] <= cm[3]; cm[3] <= m1_c;
                        cb[0] <= cb[1]; cb[1] <= cb[2]; cb[2] <= cb[3]; cb[3] <= bot_c;
                        if (c3 >= 10'd2) begin
                            st_v   <= 1'b1;
                            st_row <= is_flush3 ? last_m40 : row_m1_w;
                            st_is6 <= !is_flush3 && (abs_row == 10'd7);
                            st_col <= c3 - 10'd2;
                        end
                        if (c3 == 10'd719) begin
                            tail_active <= 1'b1;
                            tail_row    <= is_flush3 ? last_m40 : row_m1_w;
                            tail_col    <= 10'd718;
                            tail_is6    <= !is_flush3 && (abs_row == 10'd7);
                            tail_left   <= 2'd2;
                        end
                    end
                end
            end else if (tail_active) begin
                yt[0] <= yt[1]; yt[1] <= yt[2]; yt[2] <= yt[3];
                ym[0] <= ym[1]; ym[1] <= ym[2]; ym[2] <= ym[3];
                yb[0] <= yb[1]; yb[1] <= yb[2]; yb[2] <= yb[3];
                ct[0] <= ct[1]; ct[1] <= ct[2]; ct[2] <= ct[3];
                cm[0] <= cm[1]; cm[1] <= cm[2]; cm[2] <= cm[3];
                cb[0] <= cb[1]; cb[1] <= cb[2]; cb[2] <= cb[3];
                st_v   <= 1'b1;
                st_row <= tail_row;
                st_is6 <= tail_is6;
                st_col <= tail_col;
                if (tail_left == 2'd1) begin
                    tail_active <= 1'b0;
                    tail_left   <= 2'd0;
                end else begin
                    tail_col  <= tail_col + 10'd1;
                    tail_left <= tail_left - 2'd1;
                end
            end

            // Stage 3a (st -> p1): C3a/C3b feature extraction + CAS stats
            if (st_v) begin
                p1_v        <= 1'b1; p1_row <= st_row; p1_col <= st_col; p1_is6 <= st_is6;
                p1_yc       <= ym[1]; p1_cc <= cm[1];
                p1_card_pos <= (dn_w > 9'sd0) && (ds_w > 9'sd0) && (dw_w > 9'sd0) && (de_w > 9'sd0);
                p1_card_neg <= (dn_w < 9'sd0) && (ds_w < 9'sd0) && (dw_w < 9'sd0) && (de_w < 9'sd0);
                p1_diag_ge0 <= (dnw_w >= 9'sd0) && (dne_w >= 9'sd0) && (dsw_w >= 9'sd0) && (dse_w >= 9'sd0);
                p1_diag_le0 <= (dnw_w <= 9'sd0) && (dne_w <= 9'sd0) && (dsw_w <= 9'sd0) && (dse_w <= 9'sd0);
                p1_mx_card  <= mx_card_w;
                p1_mx_diag  <= mx_diag_w;
                p1_lh       <= $signed({2'd0, ym[1], 1'b0}) - $signed({3'd0, ym[0]}) - $signed({3'd0, ym[2]});
                p1_lv       <= $signed({2'd0, ym[1], 1'b0}) - $signed({3'd0, yt[1]}) - $signed({3'd0, yb[1]});
                p1_ld1      <= $signed({2'd0, ym[1], 1'b0}) - $signed({3'd0, yt[0]}) - $signed({3'd0, yb[2]});
                p1_ld2      <= $signed({2'd0, ym[1], 1'b0}) - $signed({3'd0, yt[2]}) - $signed({3'd0, yb[0]});
                p1_y_sum    <= y_sum_w;
                p1_c_hit    <= c_same_v && c_amp_ok && c_y_ok;
                p1_c_sum    <= c_sum_w;
                p1_mn5      <= min2(ym[1], min2(min2(yt[1], yb[1]), min2(ym[0], ym[2])));
                p1_mx5      <= max2(ym[1], max2(max2(yt[1], yb[1]), max2(ym[0], ym[2])));
                p1_mnd      <= min2(min2(yt[0], yt[2]), min2(yb[0], yb[2]));
                p1_mxd      <= max2(max2(yt[0], yt[2]), max2(yb[0], yb[2]));
                p1_lap8     <= ($signed({2'd0, ym[1], 3'd0}) + $signed({3'd0, ym[1], 2'd0}))
                             - (($signed({5'd0, yt[1]}) + $signed({5'd0, yb[1]}) + $signed({5'd0, ym[0]}) + $signed({5'd0, ym[2]})) <<< 1)
                             - ($signed({5'd0, yt[0]}) + $signed({5'd0, yt[2]}) + $signed({5'd0, yb[0]}) + $signed({5'd0, yb[2]}));
            end

            // Stage 3b (p1 -> p2): checkerboard hits + zero-bias rounded values + CAS span/hp8
            if (p1_v) begin
                p2_v     <= 1'b1; p2_row <= p1_row; p2_col <= p1_col; p2_is6 <= p1_is6;
                p2_yc    <= p1_yc; p2_cc <= p1_cc;
                p2_y_hit <= hit_chk_w || hit_lap_w || hit_iso_w;
                p2_c_hit <= p1_c_hit;
                p2_y_bin <= y_bin_clp;
                p2_c_v   <= c_v_clp;
                p2_mn    <= p2_mn_w;
                p2_mx    <= p2_mx_w;
                p2_span  <= p2_mx_w - p2_mn_w;
                p2_hp8   <= p1_lap8 >>> 4;
            end

            // Stage 3c (p2 -> f): register filtered outputs + CAS result
            if (p2_v) begin
                f_v     <= 1'b1;
                f_row   <= p2_row;
                f_col   <= p2_col;
                f_is6   <= p2_is6;
                f_y_hit <= p2_y_hit;
                fy_bin  <= p2_y_bin;
                fc_out  <= p2_c_hit ? p2_c_v : p2_cc;
                fy_cas  <= y_sh_c;
                f_yc    <= p2_yc;
            end

            // Stage 4: emit filtered pixel (checkerboard -> de-dither, else 2D CAS if cas_en else clean Y)
            if (f_v) begin
                pf_wr  <= 1'b1;
                pf_row <= f_row;
                pf_col <= f_col;
                pf_pt  <= {f_y_hit ? fy_bin : (cas_en ? fy_cas : f_yc), fc_out};
                if (f_is6 && f_col == 10'd719) pf_st <= !pf_st;
            end
        end
    end

    // Pure 0-cycle wire pass-through when disabled (guarantees bit-exact SHARP & SMOOTH!)
    assign out_write   = enable ? pf_wr  : in_write;
    assign out_row     = enable ? pf_row : in_row;
    assign out_col     = enable ? pf_col : in_col;
    assign out_point   = enable ? pf_pt  : in_point;
    assign out_started = enable ? pf_st  : in_started;
endmodule
