// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
// Wave III D4-folded 8-phase (Set B, 2-clk blend) 16-tap 4x4 learned RAISR luma upscaler (0 SDRAM).
// - Exploits D4 dihedral symmetry to fold {0, 1/4, 1/3, 1/2, 2/3, 3/4} into 8 canonical phases
//   inside the exact same 3 x 512x36 pROMs (0 extra BSRAM, 0 extra DSP!).
// - 4 x 3-bit signed power-of-2 CSD corner taps packed in the 12 previously unused pROM[35:32] bits
//   (4x4 16-tap full patch, sum == 128, 0 extra DSP!).
// - 2-stage 4x4 D4 patch permuter before 6 x 16-bit SDPB ring delays (DELAY=8) + 8-stage scalar corner delay.
// - 2-clk shift-only gradient blend (0/1-4/1-2/3-4/1) + registered D4 gradient transform (R2_d4).
// - 0-DSP coherence & 16-angle octant classifier (4-stage restoring ratio_q4 + pipelined shift-add thresholds).
// - 12 x MULT12X12 (6.0 DSP) signed MAC + 4 x 3b CSD corner shift-add folded into R11a with +64 rounding.
// - Strict [min4, max4] anti-ringing clamp (m = 0) and [16, 235] studio-Y clamp.
// - Latency: exactly 19 clocks after (c_d1, fcx_in, fcy_in) = +15 clocks relative to enlarge.v `mixed`.
module raisr_3x (
    input  wire       clk,
    input  wire       enable,           // unused internally (muxed in enlarge.v)
    input  wire       wr_fill,
    input  wire       adv_r0,           // advances[5]: 4-row Y samples arrive aligned
    input  wire       adv_yc,           // advances[13] unregistered
    input  wire       adv_fa,           // advances[18] unregistered
    input  wire [9:0] col_span,         // col_end - col_start
    input  wire [7:0] y_m1,
    input  wire [7:0] y_0,
    input  wire [7:0] y_1,
    input  wire [7:0] y_2,
    input  wire [2:0] fcy_in,           // 0:0, 1:1/4, 2:1/3, 3:1/2, 4:2/3, 5:3/4, 6:1
    input  wire [2:0] fcx_in,           // 0:0, 1:1/4, 2:1/3, 3:1/2, 4:2/3, 5:3/4, 6:1
    input  wire [2:0] fcx_pre,          // 1-cycle-early fcx_in (registers sh_x_r*/flip_x_r* for >200 MHz!)
    output reg  [7:0] y_out
);
    // ------------------------------------------------------------ helpers (0 DSP)
    function [7:0] adiff8(input [7:0] a, input [7:0] b);
        reg [8:0] pq;
        begin
            pq = {1'b0, a} - {1'b0, b};
            adiff8 = pq[8] ? (b - a) : pq[7:0];
        end
    endfunction

    function [7:0] max2_8(input [7:0] a, input [7:0] b);
        max2_8 = (a >= b) ? a : b;
    endfunction

    function [7:0] min2_8(input [7:0] a, input [7:0] b);
        min2_8 = (a <= b) ? a : b;
    endfunction

    // 3-bit signed power-of-2 CSD corner multiply: {0:+0, 1:+2, 2:+4, 3:+8, 4:0, 5:-2, 6:-4, 7:-8}
    function signed [11:0] corner_csd(input [7:0] px, input [2:0] code);
        reg [11:0] mag;
        begin
            case (code[1:0])
                2'd1:    mag = {3'd0, px, 1'd0};
                2'd2:    mag = {2'd0, px, 2'd0};
                2'd3:    mag = {1'd0, px, 3'd0};
                default: mag = 12'd0;
            endcase
            corner_csd = code[2] ? (-$signed(mag)) : $signed(mag);
        end
    endfunction

    // 17-entry LUT: v*v for v in [0..16] -> [0..256] (0 DSP)
    function [8:0] sq4(input [4:0] v);
        case (v)
            5'd0:    sq4 = 9'd0;
            5'd1:    sq4 = 9'd1;
            5'd2:    sq4 = 9'd4;
            5'd3:    sq4 = 9'd9;
            5'd4:    sq4 = 9'd16;
            5'd5:    sq4 = 9'd25;
            5'd6:    sq4 = 9'd36;
            5'd7:    sq4 = 9'd49;
            5'd8:    sq4 = 9'd64;
            5'd9:    sq4 = 9'd81;
            5'd10:   sq4 = 9'd100;
            5'd11:   sq4 = 9'd121;
            5'd12:   sq4 = 9'd144;
            5'd13:   sq4 = 9'd169;
            5'd14:   sq4 = 9'd196;
            5'd15:   sq4 = 9'd225;
            default: sq4 = 9'd256;
        endcase
    endfunction

    // Local fanout-capped copies of adv_yc, adv_fa, and col_span
    reg       adv_yc_c   /* synthesis syn_preserve = 1 */;
    reg       adv_yc_q0  /* synthesis syn_preserve = 1 */;
    reg       adv_yc_q1  /* synthesis syn_preserve = 1 */;
    reg       adv_yc_q2  /* synthesis syn_preserve = 1 */;
    reg       adv_yc_q3  /* synthesis syn_preserve = 1 */;
    reg       adv_yc_q4  /* synthesis syn_preserve = 1 */;
    reg       adv_fa_c   /* synthesis syn_preserve = 1 */;
    reg       adv_fa_m1  /* synthesis syn_preserve = 1 */;
    reg       adv_fa_0   /* synthesis syn_preserve = 1 */;
    reg       adv_fa_1   /* synthesis syn_preserve = 1 */;
    reg       adv_fa_2   /* synthesis syn_preserve = 1 */;
    reg [9:0] col_span_q /* synthesis syn_preserve = 1 */;
    // r_fa_fill of the next clock (declared with the column FIFO below) is 2 or less.
    wire      fa_load_next;
    always @(posedge clk) begin
        col_span_q <= col_span;
        adv_yc_c   <= !wr_fill && adv_yc;
        adv_yc_q0  <= !wr_fill && adv_yc;
        adv_yc_q1  <= !wr_fill && adv_yc;
        adv_yc_q2  <= !wr_fill && adv_yc;
        adv_yc_q3  <= !wr_fill && adv_yc;
        adv_yc_q4  <= !wr_fill && adv_yc;
        adv_fa_c   <= !wr_fill && adv_fa;
        adv_fa_m1  <= !wr_fill && adv_fa && fa_load_next;
        adv_fa_0   <= !wr_fill && adv_fa && fa_load_next;
        adv_fa_1   <= !wr_fill && adv_fa && fa_load_next;
        adv_fa_2   <= !wr_fill && adv_fa && fa_load_next;
    end

    // ------------------------------------------------------------ Section 1: 0-DSP gradient & coherence (adv_r0 -> adv_yc)
    reg [31:0] w0, w1, w2;
    reg        first_r0, in_col_last, in_col_done;
    reg [9:0]  in_col_cnt;

    wire [31:0] cur_in = {y_m1, y_0, y_1, y_2};
    always @(posedge clk) begin
        if (wr_fill) begin
            first_r0    <= 1'b1;
            in_col_cnt  <= 10'd0;
            in_col_last <= 1'b0;
            in_col_done <= 1'b0;
        end else if (adv_r0) begin
            if (first_r0) begin
                first_r0    <= 1'b0;
                in_col_cnt  <= 10'd0;
                in_col_last <= (col_span_q == 10'd0);
            end else if (!in_col_done) begin
                if (in_col_last) begin
                    in_col_done <= 1'b1;
                end else begin
                    in_col_cnt  <= in_col_cnt + 10'd1;
                    in_col_last <= (in_col_cnt + 10'd1) == col_span_q;
                end
            end
        end
    end

    always @(posedge clk) begin
        if (adv_r0) begin
            if (first_r0) begin
                w0 <= cur_in;
                w1 <= cur_in;
                w2 <= cur_in;
            end else if (!in_col_done) begin
                w0 <= w1;
                w1 <= w2;
                w2 <= in_col_last ? w2 : cur_in;
            end
        end
    end

    reg [31:0] ys_p0 /* synthesis syn_srlstyle = "registers" */;
    reg [31:0] ys_p1 /* synthesis syn_srlstyle = "registers" */;
    reg [31:0] ys_p2 /* synthesis syn_srlstyle = "registers" */;
    reg [31:0] ys_p3 /* synthesis syn_srlstyle = "registers" */;
    reg [31:0] ys_p4 /* synthesis syn_srlstyle = "registers" */;
    reg [31:0] ys_p5 /* synthesis syn_srlstyle = "registers" */;
    reg [31:0] ys_p6 /* synthesis syn_srlstyle = "registers" */;
    reg [85:0] bundle_s8;

    wire signed [8:0] gx_s8  [0:1];
    wire signed [8:0] gy_s8  [0:1];
    wire [8:0]        len_s8 [0:1];
    reg  [8:0]        len_s7 [0:1];

    genvar ri;
    generate
        for (ri = 0; ri < 2; ri = ri + 1) begin : grad_row
            wire [7:0] c_val = (ri == 0) ? w1[23:16] : w1[15:8];
            wire [7:0] w_val = (ri == 0) ? w0[23:16] : w0[15:8];
            wire [7:0] e_val = (ri == 0) ? w2[23:16] : w2[15:8];
            wire [7:0] n_val = (ri == 0) ? w1[31:24] : w1[23:16];
            wire [7:0] s_val = (ri == 0) ? w1[15:8]  : w1[7:0];

            reg signed [8:0] gx_1, gy_1;
            reg [7:0] dec_1, dcw_1, dsc_1, dcn_1;
            reg [8:0] agx_2, agy_2;
            reg [7:0] ax_2, ay_2;
            reg [9:0] rx_3, rx_4, rx_5, rx_6;
            reg [7:0] dx_3, dx_4, dx_5, dx_6;
            reg [4:0] qx_3, qx_4, qx_5, qx_6;
            reg       zx_3, fx_3, zx_4, fx_4, zx_5, fx_5, zx_6, fx_6;
            reg [9:0] ry_3, ry_4, ry_5, ry_6;
            reg [7:0] dy_3, dy_4, dy_5, dy_6;
            reg [4:0] qy_3, qy_4, qy_5, qy_6;
            reg       zy_3, fy_3, zy_4, fy_4, zy_5, fy_5, zy_6, fy_6;

            reg [8:0] gx_p0 /* synthesis syn_srlstyle = "registers" */;
            reg [8:0] gx_p1 /* synthesis syn_srlstyle = "registers" */;
            reg [8:0] gx_p2 /* synthesis syn_srlstyle = "registers" */;
            reg [8:0] gx_p3 /* synthesis syn_srlstyle = "registers" */;
            reg [8:0] gx_p4 /* synthesis syn_srlstyle = "registers" */;
            reg [8:0] gx_p5 /* synthesis syn_srlstyle = "registers" */;
            reg [8:0] gy_p0 /* synthesis syn_srlstyle = "registers" */;
            reg [8:0] gy_p1 /* synthesis syn_srlstyle = "registers" */;
            reg [8:0] gy_p2 /* synthesis syn_srlstyle = "registers" */;
            reg [8:0] gy_p3 /* synthesis syn_srlstyle = "registers" */;
            reg [8:0] gy_p4 /* synthesis syn_srlstyle = "registers" */;
            reg [8:0] gy_p5 /* synthesis syn_srlstyle = "registers" */;

            wire [9:0] rx_sh1 = {1'b0, agx_2} << 1;
            wire [9:0] ry_sh1 = {1'b0, agy_2} << 1;
            wire       gx_b3  = rx_sh1 >= {2'd0, ax_2};
            wire       gy_b3  = ry_sh1 >= {2'd0, ay_2};
            wire [9:0] rx2_sh = rx_3 << 1;
            wire [9:0] ry2_sh = ry_3 << 1;
            wire       gx_b2  = rx2_sh >= {2'd0, dx_3};
            wire       gy_b2  = ry2_sh >= {2'd0, dy_3};
            wire [9:0] rx3_sh = rx_4 << 1;
            wire [9:0] ry3_sh = ry_4 << 1;
            wire       gx_b1  = rx3_sh >= {2'd0, dx_4};
            wire       gy_b1  = ry3_sh >= {2'd0, dy_4};
            wire [9:0] rx4_sh = rx_5 << 1;
            wire [9:0] ry4_sh = ry_5 << 1;
            wire       gx_b0  = rx4_sh >= {2'd0, dx_5};
            wire       gy_b0  = ry4_sh >= {2'd0, dy_5};
            wire [4:0] lx_fin = zx_6 ? 5'd0 : fx_6 ? 5'd16 : qx_6;
            wire [4:0] ly_fin = zy_6 ? 5'd0 : fy_6 ? 5'd16 : qy_6;
            wire [9:0] lsum   = {1'b0, sq4(lx_fin)} + {1'b0, sq4(ly_fin)};

            always @(posedge clk) begin
                gx_1  <= $signed({1'b0, e_val}) - $signed({1'b0, w_val});
                gy_1  <= $signed({1'b0, s_val}) - $signed({1'b0, n_val});
                dec_1 <= adiff8(e_val, c_val);
                dcw_1 <= adiff8(c_val, w_val);
                dsc_1 <= adiff8(s_val, c_val);
                dcn_1 <= adiff8(c_val, n_val);

                agx_2 <= gx_1[8] ? (-gx_1) : gx_1;
                agy_2 <= gy_1[8] ? (-gy_1) : gy_1;
                ax_2  <= max2_8(dec_1, dcw_1);
                ay_2  <= max2_8(dsc_1, dcn_1);

                zx_3 <= (ax_2 == 8'd0);
                fx_3 <= (ax_2 != 8'd0) && (agx_2 >= {1'b0, ax_2});
                dx_3 <= ax_2;
                qx_3 <= gx_b3 ? 5'd8 : 5'd0;
                rx_3 <= gx_b3 ? (rx_sh1 - {2'd0, ax_2}) : rx_sh1;
                zy_3 <= (ay_2 == 8'd0);
                fy_3 <= (ay_2 != 8'd0) && (agy_2 >= {1'b0, ay_2});
                dy_3 <= ay_2;
                qy_3 <= gy_b3 ? 5'd8 : 5'd0;
                ry_3 <= gy_b3 ? (ry_sh1 - {2'd0, ay_2}) : ry_sh1;

                zx_4 <= zx_3; fx_4 <= fx_3; dx_4 <= dx_3;
                qx_4 <= gx_b2 ? (qx_3 | 5'd4) : qx_3;
                rx_4 <= gx_b2 ? (rx2_sh - {2'd0, dx_3}) : rx2_sh;
                zy_4 <= zy_3; fy_4 <= fy_3; dy_4 <= dy_3;
                qy_4 <= gy_b2 ? (qy_3 | 5'd4) : qy_3;
                ry_4 <= gy_b2 ? (ry2_sh - {2'd0, dy_3}) : ry2_sh;

                zx_5 <= zx_4; fx_5 <= fx_4; dx_5 <= dx_4;
                qx_5 <= gx_b1 ? (qx_4 | 5'd2) : qx_4;
                rx_5 <= gx_b1 ? (rx3_sh - {2'd0, dx_4}) : rx3_sh;
                zy_5 <= zy_4; fy_5 <= fy_4; dy_5 <= dy_4;
                qy_5 <= gy_b1 ? (qy_4 | 5'd2) : qy_4;
                ry_5 <= gy_b1 ? (ry3_sh - {2'd0, dy_4}) : ry3_sh;

                zx_6 <= zx_5; fx_6 <= fx_5; dx_6 <= dx_5;
                qx_6 <= gx_b0 ? (qx_5 | 5'd1) : qx_5;
                rx_6 <= gx_b0 ? (rx4_sh - {2'd0, dx_5}) : rx4_sh;
                zy_6 <= zy_5; fy_6 <= fy_5; dy_6 <= dy_5;
                qy_6 <= gy_b0 ? (qy_5 | 5'd1) : qy_5;
                ry_6 <= gy_b0 ? (ry4_sh - {2'd0, dy_5}) : ry4_sh;

                len_s7[ri] <= lsum[9] ? 9'd256 : lsum[8:0];

                gx_p0 <= gx_1;  gx_p1 <= gx_p0; gx_p2 <= gx_p1; gx_p3 <= gx_p2;
                gx_p4 <= gx_p3; gx_p5 <= gx_p4;
                gy_p0 <= gy_1;  gy_p1 <= gy_p0; gy_p2 <= gy_p1; gy_p3 <= gy_p2;
                gy_p4 <= gy_p3; gy_p5 <= gy_p4;
            end

            assign gx_s8[ri]  = gx_p5;
            assign gy_s8[ri]  = gy_p5;
            assign len_s8[ri] = len_s7[ri];
        end
    endgenerate

    always @(posedge clk) begin
        ys_p0 <= w1;
        ys_p1 <= ys_p0;
        ys_p2 <= ys_p1;
        ys_p3 <= ys_p2;
        ys_p4 <= ys_p3;
        ys_p5 <= ys_p4;
        ys_p6 <= ys_p5;
        bundle_s8 <= {ys_p6, gx_s8[0], gy_s8[0], len_s8[0], gx_s8[1], gy_s8[1], len_s8[1]};
    end

    // ------------------------------------------------------------ Section 2: Column alignment FIFO (adv_yc -> adv_fa)
    // The load enables and selects below are flip-flops, so that no logic stands before the 86-bit banks:
    // yc_two is 1 from the third column of a line on; adv_fa_m1..2 are only set when their cell really loads
    // (three columns or fewer left to wait), and fa_is2_* tells the last fill load from a normal shift.
    reg        r_yc_seen;
    reg        yc_two_q0    /* synthesis syn_preserve = 1 */;
    reg        yc_two_q1    /* synthesis syn_preserve = 1 */;
    reg        yc_two_q2    /* synthesis syn_preserve = 1 */;
    reg        yc_two_q3    /* synthesis syn_preserve = 1 */;
    reg        fa_is2_m1    /* synthesis syn_preserve = 1 */;
    reg        fa_is2_0     /* synthesis syn_preserve = 1 */;
    reg        fa_is2_1     /* synthesis syn_preserve = 1 */;
    reg [2:0]  r_fa_fill;
    reg [85:0] col_q0, col_q1, col_q2, col_q3, col_q4;
    reg [85:0] cand_d1 /* synthesis syn_srlstyle = "registers" */;
    reg [85:0] cand_d2 /* synthesis syn_srlstyle = "registers" */;
    reg [85:0] cand_d3 /* synthesis syn_srlstyle = "registers" */;
    reg [85:0] cand_d4 /* synthesis syn_srlstyle = "registers" */;
    reg [85:0] cell_m1, cell_0, cell_1, cell_2;
    reg [31:0] cm1_y_d1, c0_y_d1, c1_y_d1, c2_y_d1;
    reg [53:0] c0_g_d1, c1_g_d1;

    assign fa_load_next = (r_fa_fill <= 3'd2) || (r_fa_fill == 3'd3 && adv_fa_c);
    wire fa_is2_next = (r_fa_fill == 3'd2 && !adv_fa_c) || (r_fa_fill == 3'd3 && adv_fa_c);

    always @(posedge clk) begin
        fa_is2_m1 <= fa_is2_next;
        fa_is2_0  <= fa_is2_next;
        fa_is2_1  <= fa_is2_next;
        if (wr_fill) begin
            r_yc_seen <= 1'b0;
            yc_two_q0 <= 1'b0; yc_two_q1 <= 1'b0; yc_two_q2 <= 1'b0; yc_two_q3 <= 1'b0;
            r_fa_fill <= 3'd7;
        end else begin
            if (adv_yc_c) begin
                r_yc_seen <= 1'b1;
                yc_two_q0 <= r_yc_seen; yc_two_q1 <= r_yc_seen;
                yc_two_q2 <= r_yc_seen; yc_two_q3 <= r_yc_seen;
            end
            if (adv_fa_c && (r_fa_fill != 3'd0))
                r_fa_fill <= r_fa_fill - 3'd1;
        end
    end

    always @(posedge clk) begin
        // The first column of a line is also loaded into col_q0..q4 (it is loaded again with the second one,
        // long before any cell reads the bank), so the enables need no state.
        if (adv_yc_q0) col_q0 <= yc_two_q0 ? col_q1 : bundle_s8;
        if (adv_yc_q1) col_q1 <= yc_two_q1 ? col_q2 : bundle_s8;
        if (adv_yc_q2) col_q2 <= yc_two_q2 ? col_q3 : bundle_s8;
        if (adv_yc_q3) col_q3 <= yc_two_q3 ? col_q4 : bundle_s8;
        if (adv_yc_q4) col_q4 <= bundle_s8;

        cand_d1 <= col_q0;
        cand_d2 <= cand_d1;
        cand_d3 <= cand_d2;
        cand_d4 <= cand_d3;

        if (adv_fa_m1) cell_m1 <= fa_is2_m1 ? cand_d4 : cell_0;
        if (adv_fa_0)  cell_0  <= fa_is2_0  ? cand_d4 : cell_1;
        if (adv_fa_1)  cell_1  <= fa_is2_1  ? cand_d4 : cell_2;
        if (adv_fa_2)  cell_2  <= cand_d4;

        cm1_y_d1 <= cell_m1[85:54];
        c0_y_d1  <= cell_0[85:54];
        c1_y_d1  <= cell_1[85:54];
        c2_y_d1  <= cell_2[85:54];
        c0_g_d1  <= cell_0[53:0];
        c1_g_d1  <= cell_1[53:0];
    end

    // ------------------------------------------------------------ Section 3: R1a..R12 (19 clocks from c_d1)
    // D4 Phase Set B canonicalization on 3-bit (fcy_in, fcx_in): 0:0, 1:1/4, 2:1/3, 3:1/2, 4:2/3, 5:3/4, 6:1
    wire       sh_y_c  = (fcy_in == 3'd6);
    wire       sh_x_c  = (fcx_in == 3'd6);
    wire [2:0] fy_e_c  = sh_y_c ? 3'd0 : fcy_in;
    wire [2:0] fx_e_c  = sh_x_c ? 3'd0 : fcx_in;
    wire       is_ctr_c = (fy_e_c == 3'd0) && (fx_e_c == 3'd0);
    wire       flip_y_c = (fy_e_c == 3'd4) || (fy_e_c == 3'd5);
    wire       flip_x_c = (fx_e_c == 3'd4) || (fx_e_c == 3'd5);
    wire [1:0] fy_f_c   = (fy_e_c == 3'd4) ? 2'd2 : (fy_e_c == 3'd5) ? 2'd1 : fy_e_c[1:0];
    wire [1:0] fx_f_c   = (fx_e_c == 3'd4) ? 2'd2 : (fx_e_c == 3'd5) ? 2'd1 : fx_e_c[1:0];
    wire       trans_c  = (fx_f_c > fy_f_c);
    wire [1:0] u_can_c  = trans_c ? fy_f_c : fx_f_c;
    wire [1:0] v_can_c  = trans_c ? fx_f_c : fy_f_c;

    reg [2:0] pidx_c;
    reg [7:0] ctr_val_c;
    always @* begin
        case ({sh_y_c, sh_x_c})
            2'b00:   ctr_val_c = c0_y_d1[23:16];
            2'b01:   ctr_val_c = c1_y_d1[23:16];
            2'b10:   ctr_val_c = c0_y_d1[15:8];
            default: ctr_val_c = c1_y_d1[15:8];
        endcase
        // Phase Set B: (0,1/3),(0,1/2),(0,1/4),(1/3,1/3),(1/3,1/2),(1/4,1/3),(1/4,1/4),(1/4,1/2)
        // Dropped (1/2,1/2) maps to (1/3,1/2) = pidx 4
        case ({u_can_c, v_can_c})
            4'b00_10: pidx_c = 3'd0; // (0, 1/3)
            4'b00_11: pidx_c = 3'd1; // (0, 1/2)
            4'b00_01: pidx_c = 3'd2; // (0, 1/4)
            4'b10_10: pidx_c = 3'd3; // (1/3, 1/3)
            4'b10_11: pidx_c = 3'd4; // (1/3, 1/2)
            4'b11_11: pidx_c = 3'd4; // (1/2, 1/2) -> (1/3, 1/2)
            4'b01_10: pidx_c = 3'd5; // (1/4, 1/3)
            4'b01_01: pidx_c = 3'd6; // (1/4, 1/4)
            4'b01_11: pidx_c = 3'd7; // (1/4, 1/2)
            default:  pidx_c = 3'd0;
        endcase
    end

    wire [31:0] ym_col = sh_x_c ? c0_y_d1 : cm1_y_d1;
    wire [31:0] y0_col = sh_x_c ? c1_y_d1 : c0_y_d1;
    wire [31:0] y1_col = sh_x_c ? c2_y_d1 : c1_y_d1;
    wire [31:0] y2_col = c2_y_d1;

    // Fanout-split registered row-shift & fcx_in-derived controls (breaks fcx_out -> fx*!)
    // Actually register fcx_in is 1-clk early via fcx_pre? Keep 0-cycle using syn_keep local wires!
    // Wait: fcy_in changes during blanking (39+ clks early); fcx_in is registered in enlarge.v!
    // Splitting flip_x_c into per-row syn_keep copies keeps exact 0-clk alignment with low fanout.
    // Registered per-row sh_x_r*, flip_x_r*, sh_y_r*, flip_y_r* (0 combinational delay off fcx_out!)
    reg sh_x_r0   /* synthesis syn_preserve = 1 */;
    reg sh_x_r1   /* synthesis syn_preserve = 1 */;
    reg sh_x_r2   /* synthesis syn_preserve = 1 */;
    reg sh_x_r3   /* synthesis syn_preserve = 1 */;
    reg flip_x_r0 /* synthesis syn_preserve = 1 */;
    reg flip_x_r1 /* synthesis syn_preserve = 1 */;
    reg flip_x_r2 /* synthesis syn_preserve = 1 */;
    reg flip_x_r3 /* synthesis syn_preserve = 1 */;
    reg sh_y_r0   /* synthesis syn_preserve = 1 */;
    reg sh_y_r1   /* synthesis syn_preserve = 1 */;
    reg sh_y_r2   /* synthesis syn_preserve = 1 */;
    reg sh_y_r3   /* synthesis syn_preserve = 1 */;
    reg sh_y_r4   /* synthesis syn_preserve = 1 */;
    reg flip_y_r0 /* synthesis syn_preserve = 1 */;
    reg flip_y_r1 /* synthesis syn_preserve = 1 */;
    reg flip_y_r2 /* synthesis syn_preserve = 1 */;
    reg flip_y_r3 /* synthesis syn_preserve = 1 */;
    always @(posedge clk) begin
        sh_x_r0   <= (fcx_pre == 3'd6);
        sh_x_r1   <= (fcx_pre == 3'd6);
        sh_x_r2   <= (fcx_pre == 3'd6);
        sh_x_r3   <= (fcx_pre == 3'd6);
        flip_x_r0 <= (fcx_pre == 3'd4) || (fcx_pre == 3'd5);
        flip_x_r1 <= (fcx_pre == 3'd4) || (fcx_pre == 3'd5);
        flip_x_r2 <= (fcx_pre == 3'd4) || (fcx_pre == 3'd5);
        flip_x_r3 <= (fcx_pre == 3'd4) || (fcx_pre == 3'd5);
        sh_y_r0   <= (fcy_in == 3'd6);
        sh_y_r1   <= (fcy_in == 3'd6);
        sh_y_r2   <= (fcy_in == 3'd6);
        sh_y_r3   <= (fcy_in == 3'd6);
        sh_y_r4   <= (fcy_in == 3'd6);
        flip_y_r0 <= (fcy_in == 3'd4) || (fcy_in == 3'd5);
        flip_y_r1 <= (fcy_in == 3'd4) || (fcy_in == 3'd5);
        flip_y_r2 <= (fcy_in == 3'd4) || (fcy_in == 3'd5);
        flip_y_r3 <= (fcy_in == 3'd4) || (fcy_in == 3'd5);
    end

    // Per-row col select using split sh_x_r* (fcy_in/flip_y_r* are registered -> 1 LUT level!)
    wire [31:0] ym_col_0 = sh_x_r0 ? c0_y_d1 : cm1_y_d1;
    wire [31:0] y0_col_0 = sh_x_r0 ? c1_y_d1 : c0_y_d1;
    wire [31:0] y1_col_0 = sh_x_r0 ? c2_y_d1 : c1_y_d1;
    wire [31:0] ym_col_1 = sh_x_r1 ? c0_y_d1 : cm1_y_d1;
    wire [31:0] y0_col_1 = sh_x_r1 ? c1_y_d1 : c0_y_d1;
    wire [31:0] y1_col_1 = sh_x_r1 ? c2_y_d1 : c1_y_d1;
    wire [31:0] ym_col_2 = sh_x_r2 ? c0_y_d1 : cm1_y_d1;
    wire [31:0] y0_col_2 = sh_x_r2 ? c1_y_d1 : c0_y_d1;
    wire [31:0] y1_col_2 = sh_x_r2 ? c2_y_d1 : c1_y_d1;
    wire [31:0] ym_col_3 = sh_x_r3 ? c0_y_d1 : cm1_y_d1;
    wire [31:0] y0_col_3 = sh_x_r3 ? c1_y_d1 : c0_y_d1;
    wire [31:0] y1_col_3 = sh_x_r3 ? c2_y_d1 : c1_y_d1;

    // Full 4x4 patch p[r][c] (r=0..3 for dy=-1,0,1,2; c=0..3 for dx=-1,0,1,2)
    wire [7:0] p00 = sh_y_r0 ? ym_col_0[23:16] : ym_col_0[31:24];
    wire [7:0] p01 = sh_y_r0 ? y0_col_0[23:16] : y0_col_0[31:24];
    wire [7:0] p02 = sh_y_r0 ? y1_col_0[23:16] : y1_col_0[31:24];
    wire [7:0] p03 = sh_y_r0 ? y2_col[23:16]   : y2_col[31:24];
    wire [7:0] p10 = sh_y_r1 ? ym_col_1[15:8]  : ym_col_1[23:16];
    wire [7:0] p11 = sh_y_r1 ? y0_col_1[15:8]  : y0_col_1[23:16];
    wire [7:0] p12 = sh_y_r2 ? y1_col_1[15:8]  : y1_col_1[23:16];
    wire [7:0] p13 = sh_y_r2 ? y2_col[15:8]    : y2_col[23:16];
    wire [7:0] p20 = sh_y_r3 ? ym_col_2[7:0]   : ym_col_2[15:8];
    wire [7:0] p21 = sh_y_r3 ? y0_col_2[7:0]   : y0_col_2[15:8];
    wire [7:0] p22 = sh_y_r4 ? y1_col_2[7:0]   : y1_col_2[15:8];
    wire [7:0] p23 = sh_y_r4 ? y2_col[7:0]     : y2_col[15:8];
    wire [7:0] p30 = ym_col_3[7:0];
    wire [7:0] p31 = y0_col_3[7:0];
    wire [7:0] p32 = y1_col_3[7:0];
    wire [7:0] p33 = y2_col[7:0];

    // Stage 1 D4 permuter (edge 1): apply flip_y_r* & flip_x_r*
    wire [7:0] fy_00 = flip_y_r0 ? p30 : p00, fy_01 = flip_y_r0 ? p31 : p01, fy_02 = flip_y_r0 ? p32 : p02, fy_03 = flip_y_r0 ? p33 : p03;
    wire [7:0] fy_10 = flip_y_r1 ? p20 : p10, fy_11 = flip_y_r1 ? p21 : p11, fy_12 = flip_y_r1 ? p22 : p12, fy_13 = flip_y_r1 ? p23 : p13;
    wire [7:0] fy_20 = flip_y_r2 ? p10 : p20, fy_21 = flip_y_r2 ? p11 : p21, fy_22 = flip_y_r2 ? p12 : p22, fy_23 = flip_y_r2 ? p13 : p23;
    wire [7:0] fy_30 = flip_y_r3 ? p00 : p30, fy_31 = flip_y_r3 ? p01 : p31, fy_32 = flip_y_r3 ? p02 : p32, fy_33 = flip_y_r3 ? p03 : p33;

    reg [7:0] fx00, fx01, fx02, fx03;
    reg [7:0] fx10, fx11, fx12, fx13;
    reg [7:0] fx20, fx21, fx22, fx23;
    reg [7:0] fx30, fx31, fx32, fx33;
    reg       trans_r1 /* synthesis syn_preserve = 1 */;

    // Stage 2 D4 permuter (edge 2): apply trans_r1 (swap r <-> c) & register 12 cross taps + 4 corners
    reg [95:0] tap_in_r /* synthesis syn_srlstyle = "registers", syn_preserve = 1 */;
    reg [31:0] cor_in_r /* synthesis syn_srlstyle = "registers", syn_preserve = 1 */;

    wire [7:0] q00 = fx00;
    wire [7:0] q01 = trans_r1 ? fx10 : fx01;
    wire [7:0] q02 = trans_r1 ? fx20 : fx02;
    wire [7:0] q03 = trans_r1 ? fx30 : fx03;
    wire [7:0] q10 = trans_r1 ? fx01 : fx10;
    wire [7:0] q11 = fx11;
    wire [7:0] q12 = trans_r1 ? fx21 : fx12;
    wire [7:0] q13 = trans_r1 ? fx31 : fx13;
    wire [7:0] q20 = trans_r1 ? fx02 : fx20;
    wire [7:0] q21 = trans_r1 ? fx12 : fx21;
    wire [7:0] q22 = fx22;
    wire [7:0] q23 = trans_r1 ? fx32 : fx23;
    wire [7:0] q30 = trans_r1 ? fx03 : fx30;
    wire [7:0] q31 = trans_r1 ? fx13 : fx31;
    wire [7:0] q32 = trans_r1 ? fx23 : fx32;
    wire [7:0] q33 = fx33;

    // 6 x 16-bit SDPB ring delays (DELAY=8 -> outputs tap_in_r delayed 7 edges, sampled at R6 edge 11!)
    wire [95:0] tap_d8;
    sdpb16_delay #(.DELAY(8)) u_tap_d0 (clk, tap_in_r[15:0],  tap_d8[15:0]);
    sdpb16_delay #(.DELAY(8)) u_tap_d1 (clk, tap_in_r[31:16], tap_d8[31:16]);
    sdpb16_delay #(.DELAY(8)) u_tap_d2 (clk, tap_in_r[47:32], tap_d8[47:32]);
    sdpb16_delay #(.DELAY(8)) u_tap_d3 (clk, tap_in_r[63:48], tap_d8[63:48]);
    sdpb16_delay #(.DELAY(8)) u_tap_d4 (clk, tap_in_r[79:64], tap_d8[79:64]);
    sdpb16_delay #(.DELAY(8)) u_tap_d5 (clk, tap_in_r[95:80], tap_d8[95:80]);

    // 4 outer corners delayed via 8 explicit scalar FF stages (0 RAM16, exact match to edge 11!)
    reg [31:0] cor_s0 /* synthesis syn_srlstyle = "registers" */;
    reg [31:0] cor_s1 /* synthesis syn_srlstyle = "registers" */;
    reg [31:0] cor_s2 /* synthesis syn_srlstyle = "registers" */;
    reg [31:0] cor_s3 /* synthesis syn_srlstyle = "registers" */;
    reg [31:0] cor_s4 /* synthesis syn_srlstyle = "registers" */;
    reg [31:0] cor_s5 /* synthesis syn_srlstyle = "registers" */;
    reg [31:0] cor_s6 /* synthesis syn_srlstyle = "registers" */;
    reg [31:0] cor_s7 /* synthesis syn_srlstyle = "registers" */;

    // 2-clock shift-only gradient blends (0/1-4/1-2/3-4/1)
    wire [2:0] fcx_eff = sh_x_c ? 3'd6 : fcx_in;
    wire [2:0] fcy_eff = fcy_in;

    wire signed [10:0] ha_in [0:5];
    wire signed [10:0] hb_in [0:5];
    assign ha_in[0] = {{2{c0_g_d1[53]}}, c0_g_d1[53:45]};
    assign hb_in[0] = {{2{c1_g_d1[53]}}, c1_g_d1[53:45]};
    assign ha_in[1] = {{2{c0_g_d1[44]}}, c0_g_d1[44:36]};
    assign hb_in[1] = {{2{c1_g_d1[44]}}, c1_g_d1[44:36]};
    assign ha_in[2] = {2'b00, c0_g_d1[35:27]};
    assign hb_in[2] = {2'b00, c1_g_d1[35:27]};
    assign ha_in[3] = {{2{c0_g_d1[26]}}, c0_g_d1[26:18]};
    assign hb_in[3] = {{2{c1_g_d1[26]}}, c1_g_d1[26:18]};
    assign ha_in[4] = {{2{c0_g_d1[17]}}, c0_g_d1[17:9]};
    assign hb_in[4] = {{2{c1_g_d1[17]}}, c1_g_d1[17:9]};
    assign ha_in[5] = {2'b00, c0_g_d1[8:0]};
    assign hb_in[5] = {2'b00, c1_g_d1[8:0]};

    reg [2:0] fcy_p0 /* synthesis syn_srlstyle = "registers" */;
    reg [2:0] fcy_p1 /* synthesis syn_srlstyle = "registers" */;
    reg [2:0] d4_p0  /* synthesis syn_srlstyle = "registers" */;
    reg [2:0] d4_p1  /* synthesis syn_srlstyle = "registers" */;
    reg [2:0] d4_p2  /* synthesis syn_srlstyle = "registers" */;
    reg [2:0] d4_p3  /* synthesis syn_srlstyle = "registers" */;
    reg [2:0] pidx_p0 /* synthesis syn_srlstyle = "registers" */;
    reg [2:0] pidx_p1 /* synthesis syn_srlstyle = "registers" */;
    reg [2:0] pidx_p2 /* synthesis syn_srlstyle = "registers" */;
    reg [2:0] pidx_p3 /* synthesis syn_srlstyle = "registers" */;
    reg [2:0] pidx_p4 /* synthesis syn_srlstyle = "registers" */;

    // R1a..R1b: 6 x 2-clock horizontal shift blends
    wire signed [10:0] h_out [0:5];
    genvar hbi;
    generate
        for (hbi = 0; hbi < 6; hbi = hbi + 1) begin : h_blend
            reg signed [10:0] b0, out_r;
            reg signed [11:0] d;
            reg               sh_half, sh_qtr;
            always @(posedge clk) begin
                b0      <= (fcx_eff <= 3'd3) ? ha_in[hbi] : hb_in[hbi];
                d       <= (fcx_eff == 3'd1 || fcx_eff == 3'd2 || fcx_eff == 3'd3)
                         ? ($signed({hb_in[hbi][10], hb_in[hbi]}) - $signed({ha_in[hbi][10], ha_in[hbi]}))
                         : (fcx_eff == 3'd4 || fcx_eff == 3'd5)
                         ? ($signed({ha_in[hbi][10], ha_in[hbi]}) - $signed({hb_in[hbi][10], hb_in[hbi]}))
                         : 12'sd0;
                sh_half <= (fcx_eff == 3'd3);
                sh_qtr  <= (fcx_eff == 3'd1 || fcx_eff == 3'd2 || fcx_eff == 3'd4 || fcx_eff == 3'd5);
                out_r   <= b0 + (sh_half ? (d >>> 1) : sh_qtr ? (d >>> 2) : 12'sd0);
            end
            assign h_out[hbi] = out_r;
        end
    endgenerate

    // R2a..R2b: 3 x 2-clock vertical shift blends {dx, dy, ln}
    wire signed [10:0] v_out [0:2];
    genvar vbi;
    generate
        for (vbi = 0; vbi < 3; vbi = vbi + 1) begin : v_blend
            reg signed [10:0] b0, out_r;
            reg signed [11:0] d;
            reg               sh_half, sh_qtr;
            always @(posedge clk) begin
                b0      <= (fcy_p1 <= 3'd3) ? h_out[vbi] : h_out[vbi + 3];
                d       <= (fcy_p1 == 3'd1 || fcy_p1 == 3'd2 || fcy_p1 == 3'd3)
                         ? ($signed({h_out[vbi + 3][10], h_out[vbi + 3]}) - $signed({h_out[vbi][10], h_out[vbi]}))
                         : (fcy_p1 == 3'd4 || fcy_p1 == 3'd5)
                         ? ($signed({h_out[vbi][10], h_out[vbi]}) - $signed({h_out[vbi + 3][10], h_out[vbi + 3]}))
                         : 12'sd0;
                sh_half <= (fcy_p1 == 3'd3);
                sh_qtr  <= (fcy_p1 == 3'd1 || fcy_p1 == 3'd2 || fcy_p1 == 3'd4 || fcy_p1 == 3'd5);
                out_r   <= b0 + (sh_half ? (d >>> 1) : sh_qtr ? (d >>> 2) : 12'sd0);
            end
            assign v_out[vbi] = out_r;
        end
    endgenerate

    // R2_d4 (edge 5): apply D4 transform to blended (dx, dy)
    reg signed [10:0] dx_d4, dy_d4;
    reg [8:0]         ln_d4;
    wire signed [10:0] dx_fx_w = d4_p3[2] ? (-v_out[0]) : v_out[0];
    wire signed [10:0] dy_fy_w = d4_p3[1] ? (-v_out[1]) : v_out[1];

    // Central 4 taps + center bypass metadata (edges 1..4 -> meta_s0..12 -> edge 17 -> lo_11/hi_11 edge 18!)
    reg        is_ctr_d1, is_ctr_d2, is_ctr_d3, is_ctr_d4;
    reg [7:0]  ctr_d1, ctr_d2, ctr_d3, ctr_d4;
    reg [7:0]  mn_fg1, mx_fg1, mn_jk1, mx_jk1, mn4_1, mx4_1;
    reg [24:0] meta_s0  /* synthesis syn_srlstyle = "registers" */;
    reg [24:0] meta_s1  /* synthesis syn_srlstyle = "registers" */;
    reg [24:0] meta_s2  /* synthesis syn_srlstyle = "registers" */;
    reg [24:0] meta_s3  /* synthesis syn_srlstyle = "registers" */;
    reg [24:0] meta_s4  /* synthesis syn_srlstyle = "registers" */;
    reg [24:0] meta_s5  /* synthesis syn_srlstyle = "registers" */;
    reg [24:0] meta_s6  /* synthesis syn_srlstyle = "registers" */;
    reg [24:0] meta_s7  /* synthesis syn_srlstyle = "registers" */;
    reg [24:0] meta_s8  /* synthesis syn_srlstyle = "registers" */;
    reg [24:0] meta_s9  /* synthesis syn_srlstyle = "registers" */;
    reg [24:0] meta_s10 /* synthesis syn_srlstyle = "registers" */;
    reg [24:0] meta_s11 /* synthesis syn_srlstyle = "registers" */;
    reg [24:0] meta_s12 /* synthesis syn_srlstyle = "registers" */;
    wire [24:0] meta_ctr_out = meta_s12;

    reg        is_ctr_11 /* synthesis syn_preserve = 1 */;
    reg [7:0]  ctr_11    /* synthesis syn_preserve = 1 */;
    reg [7:0]  lo_11     /* synthesis syn_preserve = 1 */;
    reg [7:0]  hi_11     /* synthesis syn_preserve = 1 */;

    // R3a..R4b classifier
    reg [10:0] ax_3a, ay_3a;
    reg        neg_x_3a, zgrad_3a;
    reg [1:0]  lbin_3a;
    reg [2:0]  pidx_3a;
    reg [10:0] mx_3, mn_3;
    reg        neg_x_3, swap_3, zgrad_3;
    reg [1:0]  lbin_3;
    reg [2:0]  pidx_3;
    reg [10:0] mn_4a, t0_4a, t1_4a, t2_4a;
    reg        neg_x_4a, swap_4a, zgrad_4a;
    reg [1:0]  lbin_4a;
    reg [2:0]  pidx_4a;
    reg [8:0]  rom_addr_0 /* synthesis syn_preserve = 1 */;
    reg [8:0]  rom_addr_1 /* synthesis syn_preserve = 1 */;
    reg [8:0]  rom_addr_2 /* synthesis syn_preserve = 1 */;

    // R5: synchronous 3 x 512x36 pROM output (fanout-split address regs!)
    wire [35:0] q_rom0, q_rom1, q_rom2;
    raisr_rom_0 u_rom0 (clk, rom_addr_0, q_rom0);
    raisr_rom_1 u_rom1 (clk, rom_addr_1, q_rom1);
    raisr_rom_2 u_rom2 (clk, rom_addr_2, q_rom2);

    // R6..R8f: 12 x MULT12X12 (6.0 DSP) signed MAC
    wire [95:0] rom_packed = {q_rom2[31:0], q_rom1[31:0], q_rom0[31:0]};
    wire signed [16:0] prod_8 [0:11];
    genvar mi;
    generate
        for (mi = 0; mi < 12; mi = mi + 1) begin : tap_mac
            reg signed [7:0]  w6 /* synthesis syn_preserve = 1 */;
            reg [7:0]         t6;
            reg signed [16:0] p7, p8;
            reg signed [16:0] p8_f /* synthesis syn_preserve = 1 */;
            always @(posedge clk) begin
                w6   <= rom_packed[8*mi +: 8];
                t6   <= tap_d8[8*mi +: 8];
                p7   <= $signed({1'b0, t6}) * w6;
                p8   <= p7;
                p8_f <= p8;
            end
            assign prod_8[mi] = p8_f;
        end
    endgenerate

    // R6..R10: split 4-bit bare FF capture right next to each pROM (R6) -> CSD (R7) -> sum (R8/R8f) -> +64 (R9)
    reg [3:0]         cc6_r0 /* synthesis syn_preserve = 1 */;
    reg [3:0]         cc6_r1 /* synthesis syn_preserve = 1 */;
    reg [3:0]         cc6_r2 /* synthesis syn_preserve = 1 */;
    reg [31:0]        ct6 /* synthesis syn_preserve = 1 */;
    wire [11:0]       cc6_w = {cc6_r2, cc6_r1, cc6_r0};
    reg signed [11:0] cp7_0 /* synthesis syn_preserve = 1 */;
    reg signed [11:0] cp7_1 /* synthesis syn_preserve = 1 */;
    reg signed [11:0] cp7_2 /* synthesis syn_preserve = 1 */;
    reg signed [11:0] cp7_3 /* synthesis syn_preserve = 1 */;
    reg signed [12:0] cs8_0, cs8_1;
    reg signed [13:0] cs8_f, cs9, cs10;

    // R9..R12: preserved pure 2-input signed adder tree + strict [min4,max4] & [16,235] clamp
    reg signed [17:0] s9_0  /* synthesis syn_preserve = 1 */;
    reg signed [17:0] s9_1  /* synthesis syn_preserve = 1 */;
    reg signed [17:0] s9_2  /* synthesis syn_preserve = 1 */;
    reg signed [17:0] s9_3  /* synthesis syn_preserve = 1 */;
    reg signed [17:0] s9_4  /* synthesis syn_preserve = 1 */;
    reg signed [17:0] s9_5  /* synthesis syn_preserve = 1 */;
    reg signed [18:0] s10_0 /* synthesis syn_preserve = 1 */;
    reg signed [18:0] s10_1 /* synthesis syn_preserve = 1 */;
    reg signed [18:0] s10_2 /* synthesis syn_preserve = 1 */;
    reg signed [19:0] s11_0 /* synthesis syn_preserve = 1 */;
    reg signed [19:0] s11_2 /* synthesis syn_preserve = 1 */;
    reg [7:0]         pred_11 /* synthesis syn_preserve = 1 */;

    wire [10:0] ax_abs_w = dx_d4[10] ? (-dx_d4) : dx_d4;
    wire [10:0] ay_abs_w = dy_d4[10] ? (-dy_d4) : dy_d4;
    wire        neg_x_w  = dy_d4[10] ? (!dx_d4[10] && (dx_d4 != 11'sd0)) : ((dy_d4 != 11'sd0) && dx_d4[10]);
    wire        swap_b   = ay_3a > ax_3a;

    wire [18:0] mx_e  = {8'd0, mx_3};
    wire [18:0] t0_w  = (mx_e << 4) + (mx_e << 3) + mx_e;
    wire [18:0] t1_w  = (mx_e << 6) + (mx_e << 3) + (mx_e << 2) + (mx_e << 1);
    wire [18:0] t2_w  = (mx_e << 7) + (mx_e << 3) + mx_e;
    wire        c0_w  = (mn_4a > t0_4a);
    wire        c1_w  = (mn_4a > t1_4a);
    wire        c2_w  = (mn_4a > t2_4a);
    wire [1:0]  sb_c  = c2_w ? 2'd3 : c1_w ? 2'd2 : c0_w ? 2'd1 : 2'd0;
    wire [3:0]  abin_oct = neg_x_4a ? (swap_4a ? (4'd8 + {2'd0, sb_c}) : (4'd15 - {2'd0, sb_c}))
                                    : (swap_4a ? (4'd7 - {2'd0, sb_c}) : {2'd0, sb_c});
    wire [3:0]  abin_w = zgrad_4a ? 4'd0 : abin_oct;

    wire signed [19:0] acc_w = s11_0 + s11_2;
    wire [7:0]  pred_clamped_255 = acc_w[19] ? 8'd0 : (|acc_w[18:15]) ? 8'd255 : acc_w[14:7];
    wire [7:0]  fin_val  = (pred_11 < lo_11) ? lo_11 : (pred_11 > hi_11) ? hi_11 : pred_11;

    always @(posedge clk) begin
        fcy_p0 <= fcy_eff; fcy_p1 <= fcy_p0;
        d4_p0  <= {flip_x_c, flip_y_c, trans_c};
        d4_p1  <= d4_p0; d4_p2 <= d4_p1; d4_p3 <= d4_p2;
        pidx_p0 <= pidx_c;  pidx_p1 <= pidx_p0; pidx_p2 <= pidx_p1; pidx_p3 <= pidx_p2; pidx_p4 <= pidx_p3;

        // 2-stage 4x4 D4 patch permuter (split flip_x_r* per row!)
        fx00 <= flip_x_r0 ? fy_03 : fy_00; fx01 <= flip_x_r0 ? fy_02 : fy_01;
        fx02 <= flip_x_r0 ? fy_01 : fy_02; fx03 <= flip_x_r0 ? fy_00 : fy_03;
        fx10 <= flip_x_r1 ? fy_13 : fy_10; fx11 <= flip_x_r1 ? fy_12 : fy_11;
        fx12 <= flip_x_r1 ? fy_11 : fy_12; fx13 <= flip_x_r1 ? fy_10 : fy_13;
        fx20 <= flip_x_r2 ? fy_23 : fy_20; fx21 <= flip_x_r2 ? fy_22 : fy_21;
        fx22 <= flip_x_r2 ? fy_21 : fy_22; fx23 <= flip_x_r2 ? fy_20 : fy_23;
        fx30 <= flip_x_r3 ? fy_33 : fy_30; fx31 <= flip_x_r3 ? fy_32 : fy_31;
        fx32 <= flip_x_r3 ? fy_31 : fy_32; fx33 <= flip_x_r3 ? fy_30 : fy_33;
        trans_r1 <= trans_c;

        // Exact Wave II tap order: {(-1,0),(-1,1),(0,-1),(0,0),(0,1),(0,2),(1,-1),(1,0),(1,1),(1,2),(2,0),(2,1)}
        tap_in_r <= {q32, q31, q23, q22, q21, q20, q13, q12, q11, q10, q02, q01};
        // Exact corner order: {p[3][3]=(2,2), p[3][0]=(2,-1), p[0][3]=(-1,2), p[0][0]=(-1,-1)}
        cor_in_r <= {q33, q30, q03, q00};

        // 8-stage scalar corner delay (cor_in_r edge 2 -> cor_s7 edge 10 -> cp6 edge 11)
        cor_s0 <= cor_in_r; cor_s1 <= cor_s0; cor_s2 <= cor_s1; cor_s3 <= cor_s2;
        cor_s4 <= cor_s3;   cor_s5 <= cor_s4; cor_s6 <= cor_s5; cor_s7 <= cor_s6;

        // Central 4 taps min/max + center bypass metadata
        is_ctr_d1 <= is_ctr_c; is_ctr_d2 <= is_ctr_d1; is_ctr_d3 <= is_ctr_d2; is_ctr_d4 <= is_ctr_d3;
        ctr_d1    <= ctr_val_c; ctr_d2 <= ctr_d1; ctr_d3 <= ctr_d2; ctr_d4 <= ctr_d3;
        mn_fg1 <= min2_8(tap_in_r[31:24], tap_in_r[39:32]);
        mx_fg1 <= max2_8(tap_in_r[31:24], tap_in_r[39:32]);
        mn_jk1 <= min2_8(tap_in_r[63:56], tap_in_r[71:64]);
        mx_jk1 <= max2_8(tap_in_r[63:56], tap_in_r[71:64]);
        mn4_1  <= min2_8(mn_fg1, mn_jk1);
        mx4_1  <= max2_8(mx_fg1, mx_jk1);

        meta_s0  <= {ctr_d4, is_ctr_d4, mn4_1, mx4_1};
        meta_s1  <= meta_s0;  meta_s2  <= meta_s1;  meta_s3  <= meta_s2;
        meta_s4  <= meta_s3;  meta_s5  <= meta_s4;  meta_s6  <= meta_s5;
        meta_s7  <= meta_s6;  meta_s8  <= meta_s7;  meta_s9  <= meta_s8;
        meta_s10 <= meta_s9;  meta_s11 <= meta_s10; meta_s12 <= meta_s11;

        // R2_d4: D4 transform on blended gradients
        dx_d4 <= d4_p3[0] ? dy_fy_w : dx_fx_w;
        dy_d4 <= d4_p3[0] ? dx_fx_w : dy_fy_w;
        ln_d4 <= v_out[2][10] ? 9'd0 : v_out[2][8:0];

        // R3a
        ax_3a    <= ax_abs_w;
        ay_3a    <= ay_abs_w;
        neg_x_3a <= neg_x_w;
        zgrad_3a <= (dx_d4 == 11'sd0) && (dy_d4 == 11'sd0);
        lbin_3a  <= (ln_d4 < 9'd128) ? 2'd0 : (ln_d4 < 9'd182) ? 2'd1 : (ln_d4 < 9'd222) ? 2'd2 : 2'd3;
        pidx_3a  <= pidx_p4;

        // R3b
        mx_3    <= swap_b ? ay_3a : ax_3a;
        mn_3    <= swap_b ? ax_3a : ay_3a;
        swap_3  <= swap_b;
        neg_x_3 <= neg_x_3a;
        zgrad_3 <= zgrad_3a;
        lbin_3  <= lbin_3a;
        pidx_3  <= pidx_3a;

        // R4a
        mn_4a    <= mn_3;
        t0_4a    <= t0_w[18:8];
        t1_4a    <= t1_w[18:8];
        t2_4a    <= t2_w[18:8];
        neg_x_4a <= neg_x_3;
        swap_4a  <= swap_3;
        zgrad_4a <= zgrad_3;
        lbin_4a  <= lbin_3;
        pidx_4a  <= pidx_3;

        // R4b (replicated per pROM for clean Rev A & Rev B placement)
        rom_addr_0 <= {pidx_4a, abin_w, lbin_4a};
        rom_addr_1 <= {pidx_4a, abin_w, lbin_4a};
        rom_addr_2 <= {pidx_4a, abin_w, lbin_4a};

        // R6 (split bare FFs directly next to each pROM!) -> R7 (CSD) -> R8 -> R8f -> R9 (+64) -> R10
        cc6_r0 <= q_rom0[35:32];
        cc6_r1 <= q_rom1[35:32];
        cc6_r2 <= q_rom2[35:32];
        ct6    <= cor_s7;
        cp7_0  <= corner_csd(ct6[7:0],   cc6_w[2:0]);
        cp7_1  <= corner_csd(ct6[15:8],  cc6_w[5:3]);
        cp7_2  <= corner_csd(ct6[23:16], cc6_w[8:6]);
        cp7_3  <= corner_csd(ct6[31:24], cc6_w[11:9]);
        cs8_0 <= $signed({cp7_0[11], cp7_0}) + $signed({cp7_1[11], cp7_1});
        cs8_1 <= $signed({cp7_2[11], cp7_2}) + $signed({cp7_3[11], cp7_3});
        cs8_f <= $signed({cs8_0[12], cs8_0}) + $signed({cs8_1[12], cs8_1});
        cs9   <= cs8_f + 14'sd64;
        cs10  <= cs9;

        // R9: Pure 2-input adder tree L1
        s9_0 <= $signed({prod_8[0][16], prod_8[0]})  + $signed({prod_8[1][16], prod_8[1]});
        s9_1 <= $signed({prod_8[2][16], prod_8[2]})  + $signed({prod_8[3][16], prod_8[3]});
        s9_2 <= $signed({prod_8[4][16], prod_8[4]})  + $signed({prod_8[5][16], prod_8[5]});
        s9_3 <= $signed({prod_8[6][16], prod_8[6]})  + $signed({prod_8[7][16], prod_8[7]});
        s9_4 <= $signed({prod_8[8][16], prod_8[8]})  + $signed({prod_8[9][16], prod_8[9]});
        s9_5 <= $signed({prod_8[10][16], prod_8[10]}) + $signed({prod_8[11][16], prod_8[11]});

        // R10: Pure 2-input adder tree L2
        s10_0 <= $signed({s9_0[17], s9_0}) + $signed({s9_1[17], s9_1});
        s10_1 <= $signed({s9_2[17], s9_2}) + $signed({s9_3[17], s9_3});
        s10_2 <= $signed({s9_4[17], s9_4}) + $signed({s9_5[17], s9_5});

        // R11a: Pure 2-input adder tree L3 + 4 corners + +64 rounding offset
        s11_0 <= $signed({s10_0[18], s10_0}) + $signed({s10_1[18], s10_1});
        s11_2 <= $signed({s10_2[18], s10_2}) + $signed({{6{cs10[13]}}, cs10});

        // R11b
        pred_11   <= pred_clamped_255;
        ctr_11    <= meta_ctr_out[24:17];
        is_ctr_11 <= meta_ctr_out[16];
        lo_11     <= (meta_ctr_out[15:8] < 8'd16) ? 8'd16 : (meta_ctr_out[15:8] > 8'd235) ? 8'd235 : meta_ctr_out[15:8];
        hi_11     <= (meta_ctr_out[7:0]  < 8'd16) ? 8'd16 : (meta_ctr_out[7:0]  > 8'd235) ? 8'd235 : meta_ctr_out[7:0];

        // R12
        y_out <= is_ctr_11 ? ctr_11 : fin_val;
    end
endmodule

// 16-bit exact fixed-latency ring delay mapped directly to 1 x GW5A SDPB (16-bit = 1 physical BSRAM, 0 SSRAM).
// Requires DELAY >= 4. Output `dout` presents the value sampled on `din` DELAY-1 clocks earlier.
module sdpb16_delay #(
    parameter DELAY = 12
) (
    input  wire        clk,
    input  wire [15:0] din,
    output wire [15:0] dout
);
    localparam [4:0] OFF = DELAY - 3;
    reg [4:0] wr_ptr /* synthesis syn_preserve = 1 */ = 5'd0;
    reg [4:0] rd_ptr /* synthesis syn_preserve = 1 */ = 5'd0 - OFF;
    always @(posedge clk) begin
        wr_ptr <= wr_ptr + 5'd1;
        rd_ptr <= wr_ptr - OFF;
    end
`ifdef VERILATOR
    reg [15:0] mem [0:31];
    reg [15:0] bp_r, pl_r;
    always @(posedge clk) begin
        mem[wr_ptr] <= din;
        bp_r <= mem[rd_ptr];
        pl_r <= bp_r;
    end
    assign dout = pl_r;
`elsif __ICARUS__
    reg [15:0] mem [0:31];
    reg [15:0] bp_r, pl_r;
    always @(posedge clk) begin
        mem[wr_ptr] <= din;
        bp_r <= mem[rd_ptr];
        pl_r <= bp_r;
    end
    assign dout = pl_r;
`else
    wire [31:0] do_full;
    SDPB #(
        .READ_MODE(1'b1),
        .BIT_WIDTH_0(16),
        .BIT_WIDTH_1(16),
        .BLK_SEL_0(3'b000),
        .BLK_SEL_1(3'b000),
        .RESET_MODE("SYNC")
    ) u_mem (
        .DO(do_full),
        .DI({16'd0, din}),
        .BLKSELA(3'b000),
        .BLKSELB(3'b000),
        .ADA({5'd0, wr_ptr, 4'b0011}),
        .ADB({5'd0, rd_ptr, 4'b0000}),
        .CLKA(clk),
        .CLKB(clk),
        .CEA(1'b1),
        .CEB(1'b1),
        .OCE(1'b1),
        .RESET(1'b0)
    );
    assign dout = do_full[15:0];
`endif
endmodule
