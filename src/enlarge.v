// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
// 720 points by 576, 480, 288 or 240 rows to 720p (4:3/16:9), 1080p (4:3/16:9), or 1440p (4:3/16:9 AVI).
// Features: 12x 1024x16 SDPB line buffers per half (24 BSRAMs total), windowed 5-direction virtual-midline
// ELA deinterlacing (0 extra DSP/BSRAM), CRISP mode (4-tap Catmull-Rom chroma + halo-free adaptive Y),
// 9-bit BT.601 Full/TV-Limited RGB matrix, phase-locked bloom-preserving CRT scanlines, and BARS/GRID test patterns.
module enlarge #(
    parameter PICTURE_DELAY = 39        // rgb answers this many clocks after x and y: not to be changed
) (
    input  wire        clk54,           // from cube_port
    input  wire        write,
    input  wire [5:0]  write_row,       // 0..39 (mod 40)
    input  wire [9:0]  write_column,
    input  wire [15:0] write_point,

    input  wire        clk,
    input  wire        shown,           // 0: no usable picture, plain dark blue (unless test_pat != 0)
    input  wire        wide,            // 0: 4:3, 1: 16:9 widescreen
    input  wire [1:0]  edge_mode,       // 0: SHARP, 1: SMOOTH, 2: CRISP
    input  wire [1:0]  scan_mode,       // 0: OFF, 1: LOW, 2: MED, 3: HIGH
    input  wire [2:0]  mask_mode,       // 0: OFF, 1: GRILLE, 2: SLOT, 3: SHADOW, 4: RGB 3PX, 5: LCD GRID
    input  wire        deint_ela,       // 0: BOB, 1: 5-dir windowed ELA (480i/576i)
    input  wire        tv_range,        // 0: Full 0-255, 1: TV Limited 16-235
    input  wire        bt709,           // 0: BT.601, 1: BT.709 color matrix
    input  wire [2:0]  color_prof,      // 0: OFF, 1: CRT2.4, 2: 9300K, 3: WARM, 4: GBA, 5: BOOST, 6: VIVID, 7: DMG
    input  wire [2:0]  zoom_mode,       // 0: FIT, 1: INT, 2: CROP640, 3: CROP704, 4: GBP
    input  wire [2:0]  test_pat,        // 0: OFF, 1: BARS, 2: GRID, 3: PLUGE, 4: CHECK
    input  wire        pal, fast, interlaced, lower,    // of the picture that comes in: see cube_port
    input  wire [1:0]  resolution,      // see formats
    input  wire [11:0] h_active,
    input  wire [10:0] v_total,
    input  wire        settle,          // one clock, in the blanking: the next picture's mode is known
    input  wire [11:0] x,
    input  wire [10:0] y,
    input  wire        even, odd,       // see hdmi_tx
    output reg  [23:0] rgb
);
    // ------------------------------------------------------------ memory: 15x 1024x16 SDPB banks per half (30 BSRAMs total, 40 rows)
    reg        wr_en_e, wr_en_o;
    reg [4:0]  wr_row_r;
    reg [9:0]  wr_col_r;
    reg [15:0] wr_data_r;
    always @(posedge clk54) begin
        wr_en_e   <= write && !write_row[0];
        wr_en_o   <= write && write_row[0];
        wr_row_r  <= write_row[5:1];
        wr_col_r  <= write_column;
        wr_data_r <= write_point;
    end

    function [13:0] row_base(input [4:0] r);
        case (r)
            5'd0:    row_base = 14'd0;
            5'd1:    row_base = 14'd720;
            5'd2:    row_base = 14'd1440;
            5'd3:    row_base = 14'd2160;
            5'd4:    row_base = 14'd2880;
            5'd5:    row_base = 14'd3600;
            5'd6:    row_base = 14'd4320;
            5'd7:    row_base = 14'd5040;
            5'd8:    row_base = 14'd5760;
            5'd9:    row_base = 14'd6480;
            5'd10:   row_base = 14'd7200;
            5'd11:   row_base = 14'd7920;
            5'd12:   row_base = 14'd8640;
            5'd13:   row_base = 14'd9360;
            5'd14:   row_base = 14'd10080;
            5'd15:   row_base = 14'd10800;
            5'd16:   row_base = 14'd11520;
            5'd17:   row_base = 14'd12240;
            5'd18:   row_base = 14'd12960;
            default: row_base = 14'd13680;
        endcase
    endfunction

    // 23-entry raised-cosine CRT scanline profile (dist in [0..90] -> dist[6:2] in [0..22])
    function [7:0] scan_prof(input [4:0] idx);
        case (idx)
            5'd0:    scan_prof = 8'd255;
            5'd1:    scan_prof = 8'd254;
            5'd2:    scan_prof = 8'd250;
            5'd3:    scan_prof = 8'd244;
            5'd4:    scan_prof = 8'd235;
            5'd5:    scan_prof = 8'd224;
            5'd6:    scan_prof = 8'd211;
            5'd7:    scan_prof = 8'd197;
            5'd8:    scan_prof = 8'd181;
            5'd9:    scan_prof = 8'd164;
            5'd10:   scan_prof = 8'd146;
            5'd11:   scan_prof = 8'd128;
            5'd12:   scan_prof = 8'd110;
            5'd13:   scan_prof = 8'd92;
            5'd14:   scan_prof = 8'd75;
            5'd15:   scan_prof = 8'd59;
            5'd16:   scan_prof = 8'd45;
            5'd17:   scan_prof = 8'd32;
            5'd18:   scan_prof = 8'd21;
            5'd19:   scan_prof = 8'd12;
            5'd20:   scan_prof = 8'd6;
            5'd21:   scan_prof = 8'd2;
            default: scan_prof = 8'd0;
        endcase
    endfunction

    // ------------------------------------------------------------ which rows, once a line
    reg [9:0]  upper;                   // the upper of the two rows, from -1
    reg [5:0]  upper_m40;               // upper mod 40 odometer (0..39; 0-divider!)
    reg [7:0]  place;                   // how far below it
    reg [8:0]  next_place;
    reg        wrap_en;
    reg [7:0]  wrap_val;
    reg [7:0]  step;
    reg [8:0]  first_place;
    reg [9:0]  last_row;
    reg [4:0]  weight;                  // of the lower row, in 16ths
    reg [5:0]  even_row, odd_row;
    reg [5:0]  even_out_row, odd_out_row;
    reg        upper_is_0, upper_is_m1, upper_is_last_m1;
    reg [2:0]  fcy_raw, fcy_out;
    reg        turn;
    reg        turn_row /* synthesis syn_preserve = 1 */;
    reg        turn_ce  /* synthesis syn_preserve = 1 */;
    reg        turn_co  /* synthesis syn_preserve = 1 */;
    reg        next_first, swap, above_all, below_all, sharp;
    reg [3:0]  now0, now, held;
    reg [1:0]  edge_e   /* synthesis syn_preserve = 1 */;
    reg [1:0]  scan_e   /* synthesis syn_preserve = 1 */;
    reg [2:0]  mask_e   /* synthesis syn_preserve = 1 */;
    reg [2:0]  color_e  /* synthesis syn_preserve = 1 */;
    reg [2:0]  zoom_e   /* synthesis syn_preserve = 1 */;
    reg [2:0]  pat_e    /* synthesis syn_preserve = 1 */;
    reg        sc_or_mk_r /* synthesis syn_preserve = 1 */;
    reg        color_on_r /* synthesis syn_preserve = 1 */;
    reg        pat_on_r   /* synthesis syn_preserve = 1 */;
    reg        wide_e   /* synthesis syn_preserve = 1 */;
    reg        deint_e  /* synthesis syn_preserve = 1 */;
    reg        ela_hi   /* synthesis syn_preserve = 1 */;
    reg        ela_lo   /* synthesis syn_preserve = 1 */;
    reg        ela_on_r /* synthesis syn_preserve = 1 */;
    reg        ela_on_2 /* synthesis syn_preserve = 1 */;
    reg        tv_e     /* synthesis syn_preserve = 1 */;
    reg        bt709_e  /* synthesis syn_preserve = 1 */;
    reg        smooth_e /* synthesis syn_preserve = 1 */;
    reg        crisp_e  /* synthesis syn_preserve = 1 */;
    reg        ultra_e  /* synthesis syn_preserve = 1 */;
    reg        dither_on_r /* synthesis syn_preserve = 1 */;
    reg [1:0]  res_e    /* synthesis syn_preserve = 1 */;
    reg [11:0] h_act_e  /* synthesis syn_preserve = 1 */;
    reg [10:0] v_tot_e  /* synthesis syn_preserve = 1 */;
    reg [10:0] v_tot_m1 /* synthesis syn_preserve = 1 */;
    reg [10:0] v_act_e  /* synthesis syn_preserve = 1 */;
    reg        shown_e  /* synthesis syn_preserve = 1 */;
    reg        active_row_e, v_in_win;
    reg [10:0] v_win_top, v_win_bot, v_win_top_m1;
    reg [9:0]  row_start, col_start, col_end, col_span_r;
    wire       field = held[1];
    reg [7:0]  place_in;
    reg [15:0] by_dist_hi, by_dist_lo;
    reg signed [9:0]  step_half_m90, across, across_r;
    reg signed [20:0] by_share, by_distance, share_sharp, share_smooth;
    reg [9:0]  share_step, share_step_r;
    // Per-line scanline gain parameters (phase-locked to console row `place`)
    reg [7:0]  sc_dist, sc_prof, sc_dark_inv;
    reg [8:0]  g_dark, g_inv;

    always @(posedge clk) begin
        now0     <= {pal, fast, interlaced, lower};
        now      <= now0;
        wide_e   <= wide;
        edge_e   <= edge_mode;
        scan_e     <= scan_mode;
        mask_e     <= mask_mode;
        color_e    <= color_prof;
        zoom_e     <= zoom_mode;
        deint_e    <= deint_ela;
        tv_e       <= tv_range;
        bt709_e    <= bt709;
        pat_e      <= test_pat;
        sc_or_mk_r  <= (scan_mode != 2'd0) || (mask_mode != 3'd0);
        color_on_r  <= color_prof != 3'd0;
        pat_on_r    <= test_pat != 3'd0;
        smooth_e    <= edge_mode == 2'd1;
        crisp_e     <= (edge_mode == 2'd2) || (edge_mode == 2'd3); // CRISP & ULTRA share pre_filter + chroma snap
        ultra_e     <= edge_mode == 2'd3;
        dither_on_r <= (color_prof != 3'd0) || (scan_mode != 2'd0) || (mask_mode != 3'd0) || (edge_mode == 2'd3);
        res_e    <= resolution;
        h_act_e  <= h_active;
        v_tot_e  <= v_total;
        v_tot_m1 <= v_tot_e - 11'd1;
        v_act_e  <= resolution == 2'd0 ? 11'd720 : resolution == 2'd2 ? 11'd1440 : 11'd1080;
        shown_e  <= shown;
        // Vertical window & crop for INT / GBP exact integer scaling
        if (zoom_e == 3'd1 && res_e == 2'd1 && !held[3]) begin
            v_win_top <= 11'd60; v_win_bot <= 11'd1020; row_start <= 10'd0;
        end else if (zoom_e == 3'd4) begin
            row_start <= held[2] ? 10'd80 : 10'd40;
            if (res_e == 2'd0)      begin v_win_top <= 11'd40; v_win_bot <= 11'd680;  end
            else if (res_e == 2'd2) begin v_win_top <= 11'd0;  v_win_bot <= 11'd1440; end
            else                    begin v_win_top <= 11'd60; v_win_bot <= 11'd1020; end
        end else begin
            v_win_top <= 11'd0; v_win_bot <= v_act_e; row_start <= 10'd0;
        end
        v_win_top_m1  <= (v_win_top == 11'd0) ? v_tot_m1 : (v_win_top - 11'd1);
        v_in_win      <= (y_turn >= v_win_top) && (y_turn < v_win_bot);
        active_row_e  <= ((y_turn >= v_win_top) && (y_turn < v_win_bot)) || (y_turn == v_win_top_m1);
        step_half_m90 <= $signed({3'd0, step[7:1]}) - 10'sd90;
        if (settle) held <= now;
        if (zoom_e == 3'd1 && res_e == 2'd1 && !held[3]) begin
            {step, share_step} <= held[2] ? {8'd90, 10'd182} : {8'd45, 10'd364};
        end else if (zoom_e == 3'd4) begin
            case (res_e)
                2'd0:    {step, share_step} <= held[2] ? {8'd90, 10'd182} : {8'd45, 10'd364}; // 4x GBA
                2'd2:    {step, share_step} <= held[2] ? {8'd40, 10'd410} : {8'd20, 10'd819}; // 9x V GBA
                default: {step, share_step} <= held[2] ? {8'd60, 10'd273} : {8'd30, 10'd546}; // 6x GBA
            endcase
        end else case ({res_e, held[3:2]})
            4'b0000: {step, share_step} <= {8'd60,  10'd273};
            4'b0001: {step, share_step} <= {8'd120, 10'd137};
            4'b0010: {step, share_step} <= {8'd72,  10'd228};
            4'b0011: {step, share_step} <= {8'd144, 10'd114};
            4'b1000: {step, share_step} <= {8'd30,  10'd546};
            4'b1001: {step, share_step} <= {8'd60,  10'd273};
            4'b1010: {step, share_step} <= {8'd36,  10'd455};
            4'b1011: {step, share_step} <= {8'd72,  10'd228};
            4'b0101: {step, share_step} <= {8'd80,  10'd205};
            4'b0110: {step, share_step} <= {8'd48,  10'd341};
            4'b0111: {step, share_step} <= {8'd96,  10'd171};
            default: {step, share_step} <= {8'd40,  10'd410};
        endcase
        case (held[3:2])
            2'b00: last_row <= 10'd239;
            2'b01: last_row <= 10'd479;
            2'b10: last_row <= 10'd287;
            2'b11: last_row <= 10'd575;
        endcase
        first_place <= 9'd180 + {2'd0, step[7:1]} - (!field ? 9'd90 : held[0] ? 9'd135 : 9'd45);
        sharp       <= !field && !smooth_e;

        next_first <= y_turn == v_win_top_m1;
        next_place <= {1'b0, place} + {1'b0, step};
        wrap_en    <= next_place >= 9'd180;
        wrap_val   <= next_place[7:0] - 8'd180;
        if (turn_row) begin
            if (next_first) begin
                upper     <= row_start - 10'd1;
                upper_m40 <= 6'd39; // row_start is always a multiple of 40 (0, 40, 80)
                place     <= first_place[7:0];
            end else if (wrap_en) begin
                upper     <= upper + 10'd1;
                upper_m40 <= (upper_m40 == 6'd39) ? 6'd0 : (upper_m40 + 6'd1);
                place     <= wrap_val;
            end else
                place <= next_place[7:0];
        end
        place_in     <= place;
        across       <= $signed({2'b00, place_in}) + step_half_m90;
        across_r     <= across;
        share_step_r <= share_step;
        by_share     <= across_r * $signed({1'b0, share_step_r});
        // 91 = 96 - 5 = (64 + 32) - (4 + 1) split across 2 cycles (saves 1 MULT12X12 DSP)
        by_dist_hi   <= ({8'd0, place_in} << 6) + ({8'd0, place_in} << 5);
        by_dist_lo   <= ({8'd0, place_in} << 2) + {8'd0, place_in};
        by_distance  <= $signed({5'd0, by_dist_hi}) - $signed({5'd0, by_dist_lo});
        share_sharp  <= by_share + 21'sd512;
        share_smooth <= by_distance + 21'sd512;
        above_all    <= upper == 10'd1023;
        below_all    <= upper == last_row;
        upper_is_0       <= upper == 10'd0;
        upper_is_m1      <= upper == 10'd1023;
        upper_is_last_m1 <= upper == (last_row - 10'd1);
        weight       <= above_all ? 5'd16 : below_all ? 5'd0 : !sharp ? share_smooth[14:10]
                      : share_sharp[20] ? 5'd0 : |share_sharp[19:14] ? 5'd16 : share_sharp[14:10];
        ela_hi       <= field && deint_e && (weight > 5'd8);
        ela_lo       <= field && deint_e && (weight <= 5'd8);
        ela_on_r     <= field && deint_e;
        ela_on_2     <= field && deint_e;
        swap         <= upper_m40[0];
        even_row     <= upper_m40[0] ? ((upper_m40 == 6'd39) ? 6'd0 : (upper_m40 + 6'd1)) : upper_m40;
        odd_row      <= upper_m40[0] ? upper_m40 : ((upper_m40 == 6'd39) ? 6'd0 : (upper_m40 + 6'd1));
        // Outer rows for 4-row RAISR read (upper-1 and upper+2 share parity with upper+1 and upper).
        begin : outer_rows
            reg [5:0] rm1, rp2;
            rm1 = (upper_m40 == 6'd0)  ? 6'd39 : (upper_m40 - 6'd1);
            rp2 = (upper_m40 >= 6'd38) ? (upper_m40 - 6'd38) : (upper_m40 + 6'd2);
            even_out_row <= upper_m40[0] ? rm1 : rp2;
            odd_out_row  <= (upper == 10'd1023) ? 6'd1 : (upper_m40[0] ? rp2 : rm1);
        end
        fcy_raw <= (above_all || below_all) ? 3'd0
                 : (place_in <= 8'd22)  ? 3'd0
                 : (place_in <= 8'd52)  ? 3'd1
                 : (place_in <= 8'd75)  ? 3'd2
                 : (place_in <= 8'd104) ? 3'd3
                 : (place_in <= 8'd127) ? 3'd4
                 : (place_in <= 8'd157) ? 3'd5
                 : 3'd6;
        fcy_out <= fcy_raw;

        // Raised-cosine scanline gain per line (0..256; bloom adds back bright luma).
        sc_dist     <= place_in >= 8'd90 ? (place_in - 8'd90) : (8'd90 - place_in);
        sc_prof     <= scan_prof(sc_dist[6:2]);
        sc_dark_inv <= 8'd255 - sc_prof;
        case (scan_e)
            2'd1:    g_dark <= 9'd256 - {3'd0, sc_dark_inv[7:2]};                                        // LOW  (25%)
            2'd2:    g_dark <= 9'd256 - {2'd0, sc_dark_inv[7:1]};                                        // MED  (50%)
            2'd3:    g_dark <= 9'd256 - ({2'd0, sc_dark_inv[7:1]} + {3'd0, sc_dark_inv[7:2]});           // HIGH (75%)
            default: g_dark <= 9'd256;
        endcase
        g_inv <= 9'd256 - g_dark;
    end

    // ------------------------------------------------------------ which columns (4:3 and 16:9 widescreen)
    reg [7:0]  at_left_h, at_right_h;
    reg [11:0] x_turn /* synthesis syn_preserve = 1 */;
    reg [10:0] y_turn /* synthesis syn_preserve = 1 */;
    reg        x_eq_hact /* synthesis syn_preserve = 1 */;
    reg        even_turn /* synthesis syn_preserve = 1 */;
    reg        p_left_go, p_right_go, running;
    reg        run_e /* synthesis syn_preserve = 1 */;
    reg        run_o /* synthesis syn_preserve = 1 */;
    reg        run_p /* synthesis syn_preserve = 1 */;
    reg [3:0]  part, part_step, first_part;
    reg        part_carry_e /* synthesis syn_preserve = 1 */;
    reg        part_carry_o /* synthesis syn_preserve = 1 */;
    reg        part_carry_p /* synthesis syn_preserve = 1 */;
    reg [23:0] wait_rows /* synthesis syn_srlstyle = "registers", syn_preserve = 1 */;
    reg        wr_fill /* synthesis syn_preserve = 1 */;
    reg        wr_yc   /* synthesis syn_preserve = 1 */;
    reg        wr_fa   /* synthesis syn_preserve = 1 */;
    reg [3:0]  filling;
    reg        fill_e /* synthesis syn_preserve = 1 */;
    reg        fill_o /* synthesis syn_preserve = 1 */;
    reg        fill_p /* synthesis syn_preserve = 1 */;
    wire [1:0] h_mode = (res_e == 2'd0 && !wide_e) ? 2'd0   // 960  (720p 4:3,  step 12)
                      : (res_e == 2'd0 &&  wide_e) ? 2'd1   // 1280 (720p 16:9, step 9)
                      : (res_e == 2'd1 && !wide_e) ? 2'd2   // 1440 (1080p 4:3, step 8)
                      :                              2'd3;  // 1920 (1080p wide / 1440p, step 6)
    reg [1:0]  h_mode_r /* synthesis syn_preserve = 1 */;
    wire [4:0] next_part  = {1'b0, part} + {1'b0, part_step};
    wire       next_carry = (h_mode_r == 2'd0) ? (part[3:2] != 2'b01)
                          : (h_mode_r == 2'd1) ? ((part < 4'd7) || (part >= 4'd14))
                          : (h_mode_r == 2'd3) ? ((part >= 4'd4) && (part <= 4'd9))
                          : !part[3];
    wire       advance_e  = fill_e || (run_e && even && part_carry_e);
    wire       advance_o  = fill_o || (run_o && even && part_carry_o);
    wire       advance_p  = fill_p || (run_p && even && part_carry_p);
    reg [4:0]  share;
    reg [1:0]  zoom_div, zcnt;
    reg [1:0]  x_mod3;
    reg [2:0]  x_lcd, y_lcd;
    wire [2:0] lcd_max = (res_e == 2'd0) ? 3'd3 : (res_e == 2'd2) ? 3'd7 : 3'd5;
    wire       lcd_bar = (x_lcd == 3'd0) || (y_lcd == 3'd0);
    always @(posedge clk) begin
        h_mode_r <= h_mode;
        // Horizontal crop & exact integer repeat divisor
        if (zoom_e == 3'd2) begin // CROP640
            col_start <= 10'd40; col_end <= 10'd679; col_span_r <= 10'd639;
            if (h_mode_r == 2'd3)      begin part_step <= 4'd6;  first_part <= 4'd11; at_left_h <= 8'd0;  at_right_h <= 8'd120; zoom_div <= 2'd2; end // 3x=1920
            else if (h_mode_r == 2'd2) begin part_step <= 4'd8;  first_part <= 4'd12; at_left_h <= 8'd20; at_right_h <= 8'd100; zoom_div <= 2'd1; end // 2x=1280
            else if (h_mode_r == 2'd1) begin part_step <= 4'd9;  first_part <= 4'd12; at_left_h <= 8'd0;  at_right_h <= 8'd80;  zoom_div <= 2'd1; end // 2x=1280
            else                       begin part_step <= 4'd12; first_part <= 4'd14; at_left_h <= 8'd10; at_right_h <= 8'd70;  zoom_div <= 2'd0; end
        end else if (zoom_e == 3'd3) begin // CROP704
            col_start <= 10'd8; col_end <= 10'd711; col_span_r <= 10'd703; zoom_div <= 2'd0;
            case (h_mode_r)
                2'd0:    begin part_step <= 4'd12; first_part <= 4'd14; at_left_h <= 8'd10; at_right_h <= 8'd70;  end
                2'd1:    begin part_step <= 4'd9;  first_part <= 4'd12; at_left_h <= 8'd0;  at_right_h <= 8'd80;  end
                2'd3:    begin part_step <= 4'd6;  first_part <= 4'd11; at_left_h <= 8'd0;  at_right_h <= 8'd120; end
                default: begin part_step <= 4'd8;  first_part <= 4'd12; at_left_h <= 8'd15; at_right_h <= 8'd105; end
            endcase
        end else if (zoom_e == 3'd4) begin // GBP 240x160 (480x160/320 double-sampled)
            col_start <= 10'd120; col_end <= 10'd599; col_span_r <= 10'd479;
            if (res_e == 2'd0)      begin part_step <= 4'd8; first_part <= 4'd12; at_left_h <= 8'd10; at_right_h <= 8'd70;  zoom_div <= 2'd1; end // 4x GBA
            else if (res_e == 2'd2) begin part_step <= 4'd4; first_part <= 4'd12; at_left_h <= 8'd0;  at_right_h <= 8'd120; zoom_div <= 2'd3; end // 8x GBA
            else                    begin part_step <= 4'd6; first_part <= 4'd12; at_left_h <= 8'd15; at_right_h <= 8'd105; zoom_div <= 2'd2; end // 6x GBA
        end else begin // FIT / INT
            col_start <= 10'd0; col_end <= 10'd719; col_span_r <= 10'd719; zoom_div <= 2'd0;
            case (h_mode_r)
                2'd0:    begin part_step <= 4'd12; first_part <= 4'd14; at_left_h <= 8'd10; at_right_h <= 8'd70;  end
                2'd1:    begin part_step <= 4'd9;  first_part <= 4'd12; at_left_h <= 8'd0;  at_right_h <= 8'd80;  end
                2'd3:    begin part_step <= 4'd6;  first_part <= 4'd11; at_left_h <= 8'd0;  at_right_h <= 8'd120; end
                default: begin part_step <= 4'd8;  first_part <= 4'd12; at_left_h <= 8'd15; at_right_h <= 8'd105; end
            endcase
        end
        x_turn    <= x;
        y_turn    <= y;
        x_eq_hact <= x == h_act_e;
        even_turn <= even;
        if (x_turn == 12'd0) begin
            x_mod3 <= 2'd0;
            x_lcd  <= 3'd0;
        end else if (even_turn) begin
            x_mod3 <= (x_mod3 == 2'd2) ? 2'd0 : x_mod3 + 2'd1;
            x_lcd  <= (x_lcd == lcd_max) ? 3'd0 : x_lcd + 3'd1;
        end
        if (turn_row) begin
            if (next_first) y_lcd <= 3'd0;
            else            y_lcd <= (y_lcd == lcd_max) ? 3'd0 : y_lcd + 3'd1;
        end
        p_left_go  <= active_row_e && !pat_on_r && (x[11:4] == at_left_h)  && (x[3:0] == 4'd0) && even;
        p_right_go <= (x[11:4] == at_right_h) && (x[3:0] == 4'd0) && even;
        if (p_left_go) begin
            running <= 1'b1; run_e <= 1'b1; run_o <= 1'b1; run_p <= 1'b1;
            part <= first_part; zcnt <= 2'd0;
            part_carry_e <= 1'b1; part_carry_o <= 1'b1; part_carry_p <= 1'b1;
        end else if (p_right_go) begin
            running <= 1'b0; run_e <= 1'b0; run_o <= 1'b0; run_p <= 1'b0;
        end else if (running && even) begin
            part <= next_part[3:0];
            if (zoom_div != 2'd0) begin
                zcnt         <= (zcnt == zoom_div) ? 2'd0 : zcnt + 2'd1;
                part_carry_e <= (zcnt == zoom_div);
                part_carry_o <= (zcnt == zoom_div);
                part_carry_p <= (zcnt == zoom_div);
            end else begin
                part_carry_e <= next_carry;
                part_carry_o <= next_carry;
                part_carry_p <= next_carry;
            end
        end

        turn      <= x_eq_hact && even_turn && shown_e && active_row_e;
        turn_row  <= x_eq_hact && even_turn;
        turn_ce   <= x_eq_hact && even_turn && shown_e && active_row_e;
        turn_co   <= x_eq_hact && even_turn && shown_e && active_row_e;
        wait_rows <= {wait_rows[22:0], turn};
        wr_fill   <= wait_rows[22];
        wr_yc     <= wait_rows[22];
        wr_fa     <= wait_rows[22];
        // 7 prefill advances at 2-clock spacing (14 clocks total) fill ELA + CRISP + column windows.
        if (wr_fill) filling <= 4'd14;
        else if (filling != 4'd0) filling <= filling - 4'd1;
        fill_e <= filling[0];
        fill_o <= filling[0];
        fill_p <= filling[0];

        if (zoom_div != 2'd0) share <= 5'd0;
        else if (smooth_e)    share <= {1'b0, part};
        else case (h_mode_r)
            2'd1: case (part)
                4'd4:    share <= 5'd1;
                4'd5:    share <= 5'd3;
                4'd6:    share <= 5'd4;
                4'd7:    share <= 5'd6;
                4'd8:    share <= 5'd8;
                4'd9:    share <= 5'd10;
                4'd10:   share <= 5'd12;
                4'd11:   share <= 5'd13;
                4'd12:   share <= 5'd15;
                default: share <= part >= 4'd13 ? 5'd16 : 5'd0;
            endcase
            2'd0, 2'd3: case (part)
                4'd7:    share <= h_mode_r == 2'd3 ? 5'd5  : 5'd0;
                4'd6:    share <= h_mode_r == 2'd0 ? 5'd5  : 5'd0;
                4'd9:    share <= h_mode_r == 2'd3 ? 5'd11 : 5'd0;
                4'd10:   share <= h_mode_r == 2'd0 ? 5'd11 : 5'd0;
                default: share <= part >= 4'd11 ? 5'd16 : 5'd0;
            endcase
            default: share <= part >= 4'd11 ? 5'd16 : 5'd0;
        endcase
        fcx_s0 <= (zoom_div != 2'd0) ? 3'd0
                : (part <= 4'd1)     ? 3'd0
                : (part <= 4'd4)     ? 3'd1
                : (part <= 4'd6)     ? 3'd2
                : (part <= 4'd9)     ? 3'd3
                : (part <= 4'd11)    ? 3'd4
                : (part <= 4'd14)    ? 3'd5
                : 3'd6;
    end

    // ------------------------------------------------------------ read two rows, 5-dir ELA, mix them
    reg [9:0]  column_e /* synthesis syn_preserve = 1 */;
    reg [9:0]  column_o /* synthesis syn_preserve = 1 */;
    reg        col_e_719, col_o_719;
    reg [13:0] rd_addr_e, rd_addr_o;
    reg [13:0] rd_addr_eo, rd_addr_oo, rd_addr_eo_lat, rd_addr_oo_lat;
    reg        adv_out_e, adv_out_o;
    wire [13:0] even_base     = row_base(even_row[5:1]);
    wire [13:0] odd_base      = row_base(odd_row[5:1]);
    wire [13:0] even_out_base = row_base(even_out_row[5:1]);
    wire [13:0] odd_out_base  = row_base(odd_out_row[5:1]);
    wire        rd_en_e       = advance_e && shown_e;
    wire        rd_en_o       = advance_o && shown_e;
    wire        rd_en_e_mux   = rd_en_e || adv_out_e;
    wire        rd_en_o_mux   = rd_en_o || adv_out_o;
    wire [13:0] rd_addr_e_mux = rd_en_e ? rd_addr_e : rd_addr_eo_lat;
    wire [13:0] rd_addr_o_mux = rd_en_o ? rd_addr_o : rd_addr_oo_lat;
    wire [15:0] rd_data_e, rd_data_o;
    line_buf even_buf (clk54, wr_en_e, wr_row_r, wr_col_r, wr_data_r, clk, rd_en_e_mux, rd_addr_e_mux[13:10], rd_addr_e_mux[9:0], rd_data_e);
    line_buf odd_buf  (clk54, wr_en_o, wr_row_r, wr_col_r, wr_data_r, clk, rd_en_o_mux, rd_addr_o_mux[13:10], rd_addr_o_mux[9:0], rd_data_o);
    wire [15:0] even2 = rd_data_e;
    wire [15:0] odd2  = rd_data_o;
    reg  [15:0] a3, b3;
    reg  [7:0]  a3_d1, b3_d1, a3_out, b3_out;

    // 5-pixel horizontal shift window for windowed 5-direction virtual-midline ELA
    reg [7:0] u_w0, u_w1, u_w2, u_w3, u_w4;
    reg [7:0] l_w0, l_w1, l_w2, l_w3, l_w4;
    reg [7:0] ac_w0, ac_w1, ac_w2, bc_w0, bc_w1, bc_w2;
    reg       ela_first;
    reg [18:0] advances /* synthesis syn_srlstyle = "registers" */;
    wire       adv_ela = advances[4];
    reg        adv_yc /* synthesis syn_preserve = 1 */;
    reg        adv_fa /* synthesis syn_preserve = 1 */;

    // Parallel sub + sign-bit select avoids a separate 8-bit comparator chain ahead of the mux.
    function [7:0] adiff(input [7:0] p, input [7:0] q);
        reg [8:0] pq;
        reg [7:0] qp;
        begin
            pq = {1'b0, p} - {1'b0, q};
            qp = q - p;
            adiff = pq[8] ? qp : pq[7:0];
        end
    endfunction
    function [6:0] hdiff(input [7:0] p, input [7:0] q);
        reg [7:0] d;
        begin d = adiff(p, q); hdiff = d[7:1]; end
    endfunction
    // 1-LUT 3:2 CSA helper for 4-term SAD add: d + h_a + h_b + 16
    function [9:0] sad_csa(input [7:0] d, input [6:0] ha, input [6:0] hb, input [9:0] k);
        reg [9:0] a, b, c, s, cy;
        begin
            a = {2'b00, d}; b = {3'b000, ha}; c = {3'b000, hb};
            s  = a ^ b ^ c;
            cy = ((a & b) | (b & c) | (a & c)) << 1;
            sad_csa = s + cy + k;
        end
    endfunction

    // ELA stage 1a: individual diffs & midpoints
    reg [7:0] d_c0, d_m1c, d_p1c, d_m2c, d_p2c;
    reg [6:0] h_m1a, h_m1b, h_p1a, h_p1b, h_m2a, h_p2a;
    reg [7:0] m0_1a, mm1_1a, mp1_1a, mm2_1a, mp2_1a;
    reg [7:0] u2_1a /* synthesis syn_srlstyle = "registers" */;
    reg [7:0] l2_1a /* synthesis syn_srlstyle = "registers" */;
    reg [7:0] ac_1a /* synthesis syn_srlstyle = "registers" */;
    reg [7:0] bc_1a /* synthesis syn_srlstyle = "registers" */;
    // ELA stage 1b: 10-bit windowed Y-SADs + min/max
    reg [9:0] sad0_1b, sadm1_1b, sadp1_1b, sadm2_1b, sadp2_1b;
    reg [7:0] m0_1b, mm1_1b, mp1_1b, mm2_1b, mp2_1b;
    reg [7:0] d_min_1b, d_max_1b, abs_c_1b;
    reg [7:0] u2_1b /* synthesis syn_srlstyle = "registers" */;
    reg [7:0] l2_1b /* synthesis syn_srlstyle = "registers" */;
    reg [7:0] ac_1b /* synthesis syn_srlstyle = "registers" */;
    reg [7:0] bc_1b /* synthesis syn_srlstyle = "registers" */;
    // ELA stage 2a: parallel 2-way compares + 8-bit guard bounds + 1-bit abs_c_le24
    reg [9:0] bs_01, bs_22, sadp1_2a;
    reg [7:0] bm_01, bm_22, mp1_2a, m0_2a;
    reg [7:0] u2_2a /* synthesis syn_srlstyle = "registers" */;
    reg [7:0] l2_2a /* synthesis syn_srlstyle = "registers" */;
    reg [7:0] ac_2a /* synthesis syn_srlstyle = "registers" */;
    reg [7:0] bc_2a /* synthesis syn_srlstyle = "registers" */;
    reg       abs_c_le24_2a;
    reg [7:0] guard_lo_2a, guard_hi_2a;
    // ELA stage 2b: single compare (sadp1 vs bs_01) + 1-bit guard flags (mux deferred to 2c)
    reg [9:0] bs_a_2b   /* synthesis syn_preserve = 1 */;
    reg [9:0] bs_22_2b  /* synthesis syn_preserve = 1 */;
    reg [7:0] bm_a_2b, bm_22_2b, m0_2b;
    reg       bm_a_bad_2b, bm_22_bad_2b;
    reg [7:0] u2_2b /* synthesis syn_srlstyle = "registers" */;
    reg [7:0] l2_2b /* synthesis syn_srlstyle = "registers" */;
    reg [7:0] ac_2b /* synthesis syn_srlstyle = "registers" */;
    reg [7:0] bc_2b /* synthesis syn_srlstyle = "registers" */;
    wire      mp1_ok_2a   = (mp1_2a >= guard_lo_2a) && (mp1_2a <= guard_hi_2a);
    wire      bm01_ok_2a  = (bm_01  >= guard_lo_2a) && (bm_01  <= guard_hi_2a);
    wire      bm22_ok_2a  = (bm_22  >= guard_lo_2a) && (bm_22  <= guard_hi_2a);
    wire      pick_p1_a   = sadp1_2a < bs_01;
    wire      pick_p1_b   /* synthesis syn_keep = 1 */ = sadp1_2a < bs_01;
    wire [7:0] bm_a_sel   = pick_p1_b ? mp1_2a : bm_01;
    wire       bm_a_ok    = pick_p1_b ? mp1_ok_2a : bm01_ok_2a;
    // ELA stage 2c: parallel guard muxes + single 2:1 final pick (zero extra latency!)
    reg [7:0] u2_2, l2_2, ac_2, bc_2, mid_y;
    wire       pick_22    = bs_22_2b < bs_a_2b;
    wire [7:0] bm_a_fin  /* synthesis syn_keep = 1 */ = bm_a_bad_2b  ? m0_2b : bm_a_2b;
    wire [7:0] bm_22_fin /* synthesis syn_keep = 1 */ = bm_22_bad_2b ? m0_2b : bm_22_2b;
    wire [7:0] base_y     = ela_hi ? mid_y : u2_2;
    wire [7:0] tgt_y      = ela_lo ? mid_y : l2_2;
    wire [4:0] w_sub      = weight - 5'd8;
    wire [4:0] wy_sel     = !ela_on_r ? weight : (weight <= 5'd8) ? {weight[3:0], 1'b0} : {w_sub[3:0], 1'b0};

    reg [7:0] y_a4 /* synthesis syn_srlstyle = "registers" */;
    reg [7:0] y_a5 /* synthesis syn_srlstyle = "registers" */;
    reg [7:0] y_a6 /* synthesis syn_srlstyle = "registers" */;
    reg [7:0] c_a4 /* synthesis syn_srlstyle = "registers" */;
    reg [7:0] c_a5 /* synthesis syn_srlstyle = "registers" */;
    reg [7:0] c_a6 /* synthesis syn_srlstyle = "registers" */;
    reg signed [8:0]  dy4, dc4;
    reg signed [5:0]  wy, wc;
    reg signed [14:0] py5, pc5, py6, pc6;
    reg [7:0]  y7, c7;
    wire signed [14:0] ysum = $signed({3'b000, y_a6, 4'd8}) + py6;
    wire signed [14:0] csum = $signed({3'b000, c_a6, 4'd8}) + pc6;

    wire [8:0] sm0  = {1'b0, u_w2} + {1'b0, l_w2} + 9'd1;
    wire [8:0] smm1 = {1'b0, u_w3} + {1'b0, l_w1} + 9'd1;
    wire [8:0] smp1 = {1'b0, u_w1} + {1'b0, l_w3} + 9'd1;
    wire [8:0] smm2 = {1'b0, u_w4} + {1'b0, l_w0} + 9'd1;
    wire [8:0] smp2 = {1'b0, u_w0} + {1'b0, l_w4} + 9'd1;

    always @(posedge clk) begin
        col_e_719 <= column_e == col_end;
        col_o_719 <= column_o == col_end;
        adv_out_e      <= rd_en_e && ultra_e && !ela_on_r;
        adv_out_o      <= rd_en_o && ultra_e && !ela_on_r;
        rd_addr_eo_lat <= rd_addr_eo;
        rd_addr_oo_lat <= rd_addr_oo;
        if (turn_ce) begin
            column_e  <= col_start;
            col_e_719 <= 1'b0;
        end else if (advance_e && shown_e) begin
            column_e   <= col_e_719 ? (col_end - 10'd1) : column_e + 10'd1;
            rd_addr_e  <= col_e_719 ? (rd_addr_e - 14'd1) : (rd_addr_e + 14'd1);
            rd_addr_eo <= col_e_719 ? (rd_addr_eo - 14'd1) : (rd_addr_eo + 14'd1);
        end
        if (wr_fill) begin
            rd_addr_e  <= even_base + {4'd0, col_start};
            rd_addr_eo <= even_out_base + {4'd0, col_start};
            ela_first  <= 1'b1;
        end
        if (turn_co) begin
            column_o  <= col_start;
            col_o_719 <= 1'b0;
        end else if (advance_o && shown_e) begin
            column_o   <= col_o_719 ? (col_end - 10'd1) : column_o + 10'd1;
            rd_addr_o  <= col_o_719 ? (rd_addr_o - 14'd1) : (rd_addr_o + 14'd1);
            rd_addr_oo <= col_o_719 ? (rd_addr_oo - 14'd1) : (rd_addr_oo + 14'd1);
        end
        if (wr_fill) begin
            rd_addr_o  <= odd_base + {4'd0, col_start};
            rd_addr_oo <= odd_out_base + {4'd0, col_start};
        end

        a3     <= swap ? odd2 : even2;
        b3     <= swap ? even2 : odd2;
        a3_d1  <= a3[15:8];
        b3_d1  <= b3[15:8];
        a3_out <= swap ? odd2[15:8] : even2[15:8]; // row_p2 (or row 1 when above_all)
        b3_out <= swap ? even2[15:8] : odd2[15:8]; // row_m1

        if (adv_ela) begin
            if (ela_first) begin
                ela_first <= 1'b0;
                u_w0 <= a3[15:8]; u_w1 <= a3[15:8]; u_w2 <= a3[15:8]; u_w3 <= a3[15:8]; u_w4 <= a3[15:8];
                l_w0 <= b3[15:8]; l_w1 <= b3[15:8]; l_w2 <= b3[15:8]; l_w3 <= b3[15:8]; l_w4 <= b3[15:8];
                ac_w0 <= a3[7:0]; ac_w1 <= 8'd128; ac_w2 <= a3[7:0];
                bc_w0 <= b3[7:0]; bc_w1 <= 8'd128; bc_w2 <= b3[7:0];
            end else begin
                u_w0 <= u_w1; u_w1 <= u_w2; u_w2 <= u_w3; u_w3 <= u_w4; u_w4 <= a3[15:8];
                l_w0 <= l_w1; l_w1 <= l_w2; l_w2 <= l_w3; l_w3 <= l_w4; l_w4 <= b3[15:8];
                ac_w0 <= ac_w1; ac_w1 <= ac_w2; ac_w2 <= a3[7:0];
                bc_w0 <= bc_w1; bc_w1 <= bc_w2; bc_w2 <= b3[7:0];
            end
        end

        // ELA stages 1a..2c (power-gated when !ela_on; u2/l2/ac/bc always advance for progressive modes)
        u2_1a <= u_w2; l2_1a <= l_w2; ac_1a <= ac_w0; bc_1a <= bc_w0;
        u2_1b <= u2_1a; l2_1b <= l2_1a; ac_1b <= ac_1a; bc_1b <= bc_1a;
        u2_2a <= u2_1b; l2_2a <= l2_1b; ac_2a <= ac_1b; bc_2a <= bc_1b;
        u2_2b <= u2_2a; l2_2b <= l2_2a; ac_2b <= ac_2a; bc_2b <= bc_2a;
        u2_2  <= u2_2b; l2_2  <= l2_2b; ac_2  <= ac_2b; bc_2  <= bc_2b;
        if (ela_on_r) begin
            // ELA stage 1a: individual diffs & midpoints
            d_c0   <= adiff(u_w2, l_w2);
            d_m1c  <= adiff(u_w3, l_w1); h_m1a <= hdiff(u_w2, l_w0); h_m1b <= hdiff(u_w4, l_w2);
            d_p1c  <= adiff(u_w1, l_w3); h_p1a <= hdiff(u_w0, l_w2); h_p1b <= hdiff(u_w2, l_w4);
            d_m2c  <= adiff(u_w4, l_w0); h_m2a <= hdiff(u_w3, l_w1);
            d_p2c  <= adiff(u_w0, l_w4); h_p2a <= hdiff(u_w1, l_w3);
            m0_1a  <= sm0[8:1];  mm1_1a <= smm1[8:1]; mp1_1a <= smp1[8:1];
            mm2_1a <= smm2[8:1]; mp2_1a <= smp2[8:1];

            // ELA stage 1b: 10-bit SAD sums (3:2 CSA) & min/max
            sad0_1b  <= {2'b00, d_c0};
            sadm1_1b <= sad_csa(d_m1c, h_m1a, h_m1b, 10'd16);
            sadp1_1b <= sad_csa(d_p1c, h_p1a, h_p1b, 10'd16);
            sadm2_1b <= {2'b00, d_m2c} + {3'b000, h_m2a} + 10'd40;
            sadp2_1b <= {2'b00, d_p2c} + {3'b000, h_p2a} + 10'd40;
            d_min_1b <= u2_1a <= l2_1a ? u2_1a : l2_1a;
            d_max_1b <= u2_1a >= l2_1a ? u2_1a : l2_1a;
            m0_1b    <= m0_1a; mm1_1b <= mm1_1a; mp1_1b <= mp1_1a; mm2_1b <= mm2_1a; mp2_1b <= mp2_1a;
            abs_c_1b <= d_c0;
        end
        if (ela_on_2) begin
            // ELA stage 2a: parallel 2-way compares + guard bounds
            bs_01       <= (sadm1_1b < sad0_1b)  ? sadm1_1b : sad0_1b;
            bm_01       <= (sadm1_1b < sad0_1b)  ? mm1_1b   : m0_1b;
            bs_22       <= (sadp2_1b < sadm2_1b) ? sadp2_1b : sadm2_1b;
            bm_22       <= (sadp2_1b < sadm2_1b) ? mp2_1b   : mm2_1b;
            sadp1_2a      <= sadp1_1b; mp1_2a <= mp1_1b;
            guard_lo_2a   <= d_min_1b > 8'd8   ? (d_min_1b - 8'd8) : 8'd0;
            guard_hi_2a   <= d_max_1b < 8'd247 ? (d_max_1b + 8'd8) : 8'd255;
            m0_2a         <= m0_1b;
            abs_c_le24_2a <= abs_c_1b <= 8'd24;

            // ELA stage 2b: single compare + 1-bit guard flags
            bs_a_2b      <= pick_p1_a ? sadp1_2a : bs_01;
            bs_22_2b     <= bs_22;
            bm_a_2b      <= bm_a_sel;
            bm_22_2b     <= bm_22;
            m0_2b        <= m0_2a;
            bm_a_bad_2b  <= abs_c_le24_2a && !bm_a_ok;
            bm_22_bad_2b <= abs_c_le24_2a && !bm22_ok_2a;

            // ELA stage 2c: single 2:1 pick of pre-resolved guard muxes
            mid_y <= pick_22 ? bm_22_fin : bm_a_fin;
        end

        // Vertical mixer (PREG+OREG py5->py6/pc5->pc6; reuses exact same DSPs — 0 extra DSPs & 0 extra latency!)
        dy4   <= {1'b0, tgt_y} - {1'b0, base_y};
        dc4   <= {1'b0, bc_2}  - {1'b0, ac_2};
        wy    <= {1'b0, wy_sel}; wc <= {1'b0, weight};
        y_a4  <= base_y; c_a4 <= ac_2;
        py5   <= dy4 * wy;
        pc5   <= dc4 * wc;
        y_a5  <= y_a4; c_a5 <= c_a4;
        py6   <= py5;
        pc6   <= pc5;
        y_a6  <= y_a5; c_a6 <= c_a5;
        y7    <= ysum[11:4];
        c7    <= csum[11:4];
        // Clear any trailing active-edge pulse when blanking prefill starts (fixes 1440p/wide parity!).
        if (wr_fill) begin
            advances <= 19'd0;
            adv_yc   <= 1'b0;
            adv_fa   <= 1'b0;
        end else begin
            advances <= {advances[17:0], advance_p};
            adv_yc   <= advances[13];
            adv_fa   <= advances[18];
        end
    end

    // ------------------------------------------------------------ 4:2:2 -> 4:4:4 (+ clamped Catmull-Rom & luma-guided chroma snap)
    // Note: 2D isotropic halo-free CAS luma sharpening + Bayer de-dithering now run in pre_filter.v at 54 MHz!
    reg [7:0]  y_0 /* synthesis syn_srlstyle = "registers", syn_preserve = 1 */;
    reg [7:0]  y_1 /* synthesis syn_srlstyle = "registers", syn_preserve = 1 */;
    reg [7:0]  y_2 /* synthesis syn_srlstyle = "registers", syn_preserve = 1 */;
    reg [7:0]  y_3 /* synthesis syn_srlstyle = "registers", syn_preserve = 1 */;
    reg [7:0]  y_4 /* synthesis syn_srlstyle = "registers", syn_preserve = 1 */;
    reg [7:0]  y_5 /* synthesis syn_srlstyle = "registers", syn_preserve = 1 */;
    reg [7:0]  c_m2 /* synthesis syn_srlstyle = "registers", syn_preserve = 1 */;
    reg [7:0]  c_m1 /* synthesis syn_srlstyle = "registers", syn_preserve = 1 */;
    reg [7:0]  c_0  /* synthesis syn_srlstyle = "registers", syn_preserve = 1 */;
    reg [7:0]  c_1  /* synthesis syn_srlstyle = "registers", syn_preserve = 1 */;
    reg [7:0]  c_2  /* synthesis syn_srlstyle = "registers", syn_preserve = 1 */;
    reg [7:0]  c_3  /* synthesis syn_srlstyle = "registers", syn_preserve = 1 */;
    reg [7:0]  c_4  /* synthesis syn_srlstyle = "registers", syn_preserve = 1 */;
    reg [7:0]  c_5  /* synthesis syn_srlstyle = "registers", syn_preserve = 1 */;
    reg        parity;
    reg [2:0]  fill_left;
    reg [9:0]  col_sent;
    reg        col_done /* synthesis syn_preserve = 1 */;
    reg [23:0] full_cand, full_a, full_b;

    wire [8:0] blue_mean = {1'b0, c_0} + {1'b0, c_2} + 9'd1;
    wire [8:0] red_mean  = {1'b0, c_1} + {1'b0, c_3} + 9'd1;
    // Stage yc1: Catmull-Rom pair sums + chroma min/max + luma edge diffs (<= 3 LUT levels)
    reg [8:0]  cb_p_1 /* synthesis syn_preserve = 1 */;
    reg [8:0]  cb_n_1 /* synthesis syn_preserve = 1 */;
    reg [8:0]  cr_p_1 /* synthesis syn_preserve = 1 */;
    reg [8:0]  cr_n_1 /* synthesis syn_preserve = 1 */;
    reg [7:0]  cb_mn_1 /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  cb_mx_1 /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  cr_mn_1 /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  cr_mx_1 /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  cbL_1 /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  cbR_1 /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  crL_1 /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  crR_1 /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  dL_1, dR_1, dLR_1;
    reg [7:0]  y1_1 /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  c1_1 /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  c2_1 /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  bm_1 /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  rm_1 /* synthesis syn_srlstyle = "registers" */;
    reg        par_1;
    // Stage yc2: Catmull-Rom split + luma-guided cross-bilateral snap weights
    reg [7:0]  y1_2 /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  c1_2 /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  c2_2 /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  bm_2 /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  rm_2 /* synthesis syn_srlstyle = "registers" */;
    reg        par_2;
    reg [7:0]  cb_mn_2 /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  cb_mx_2 /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  cr_mn_2 /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  cr_mx_2 /* synthesis syn_srlstyle = "registers" */;
    reg signed [13:0] cb_sum_2 /* synthesis syn_preserve = 1 */;
    reg signed [13:0] cr_sum_2 /* synthesis syn_preserve = 1 */;
    reg        snap_en_2;
    // 2-stage split cross-bilateral chroma snap (0 DSP, 0 divider, strictly bounded in [cL, cR]!)
    function [1:0] snap_code(input [7:0] dL, input [7:0] dR);
        begin
            if      (dL <= (dR >> 2)) snap_code = 2'd0;
            else if (dR <= (dL >> 2)) snap_code = 2'd1;
            else if (dL < dR)         snap_code = 2'd2;
            else                      snap_code = 2'd3;
        end
    endfunction
    function [7:0] snap_mix(input [1:0] code, input [7:0] cl, input [7:0] cr, input [7:0] cmid);
        reg [8:0] acc;
        begin
            case (code)
                2'd0:    snap_mix = cl;
                2'd1:    snap_mix = cr;
                2'd2: begin acc = {1'b0, cl} + {1'b0, cmid} + 9'd1; snap_mix = acc[8:1]; end
                default: begin acc = {1'b0, cr} + {1'b0, cmid} + 9'd1; snap_mix = acc[8:1]; end
            endcase
        end
    endfunction
    reg [1:0]  snap_code_2;
    reg [7:0]  cbL_2 /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  cbR_2 /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  crL_2 /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  crR_2 /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  cb_mid_2, cr_mid_2;
    // Stage yc3: clamped Catmull-Rom + snap select (zero comparators on yc4 -> full_cand!)
    reg [7:0]  cb_cm_3, cr_cm_3;
    reg        snap_en_3;
    reg [7:0]  snap_cb_3, snap_cr_3;
    reg [7:0]  y1_3 /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  c1_3 /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  c2_3 /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  bm_3 /* synthesis syn_srlstyle = "registers" */;
    reg [7:0]  rm_3 /* synthesis syn_srlstyle = "registers" */;
    reg        par_3;
    wire cb_lo_2 = cb_sum_2[13] || (!cb_sum_2[12] && (cb_sum_2[11:4] < cb_mn_2));
    wire cb_hi_2 = !cb_sum_2[13] && (cb_sum_2[12] || (cb_sum_2[11:4] > cb_mx_2));
    wire cr_lo_2 = cr_sum_2[13] || (!cr_sum_2[12] && (cr_sum_2[11:4] < cr_mn_2));
    wire cr_hi_2 = !cr_sum_2[13] && (cr_sum_2[12] || (cr_sum_2[11:4] > cr_mx_2));
    wire [7:0] cb_fin_3 = snap_en_3 ? snap_cb_3 : cb_cm_3;
    wire [7:0] cr_fin_3 = snap_en_3 ? snap_cr_3 : cr_cm_3;

    always @(posedge clk) begin
        if (wr_yc) begin parity <= 1'b1; c_m1 <= c7; c_m2 <= c7; end
        else if (adv_yc) begin
            // Equal 5-shift chains keep y_1 and c_1 100% column-aligned, with c_5..c_m2 registered.
            y_5 <= y7; y_4 <= y_5; y_3 <= y_4; y_2 <= y_3; y_1 <= y_2; y_0 <= y_1;
            c_5 <= c7; c_4 <= c_5; c_3 <= c_4; c_2 <= c_3; c_1 <= c_2; c_0 <= c_1; c_m1 <= c_0; c_m2 <= c_m1;
            parity <= !parity;
        end
        // Stage yc1
        y1_1 <= y_1; c1_1 <= c_1; c2_1 <= c_2; bm_1 <= blue_mean[8:1]; rm_1 <= red_mean[8:1]; par_1 <= parity;
        // Stage yc2
        y1_2 <= y1_1; c1_2 <= c1_1; c2_2 <= c2_1; bm_2 <= bm_1; rm_2 <= rm_1; par_2 <= par_1;
        // Stage yc3
        y1_3 <= y1_2; c1_3 <= c1_2; c2_3 <= c2_2; bm_3 <= bm_2; rm_3 <= rm_2; par_3 <= par_2;
        if (crisp_e) begin
            cb_p_1  <= {1'b0, c_0} + {1'b0, c_2};
            cb_n_1  <= {1'b0, c_m2} + {1'b0, c_4};
            cr_p_1  <= {1'b0, c_1} + {1'b0, c_3};
            cr_n_1  <= {1'b0, c_m1} + {1'b0, c_5};
            cb_mn_1 <= (c_0 <= c_2) ? c_0 : c_2; cb_mx_1 <= (c_0 >= c_2) ? c_0 : c_2;
            cr_mn_1 <= (c_1 <= c_3) ? c_1 : c_3; cr_mx_1 <= (c_1 >= c_3) ? c_1 : c_3;
            cbL_1   <= c_0; cbR_1 <= c_2; crL_1 <= c_1; crR_1 <= c_3;
            dL_1    <= adiff(y_1, y_0);
            dR_1    <= adiff(y_1, y_2);
            dLR_1   <= adiff(y_2, y_0);

            cb_sum_2    <= $signed({2'd0, cb_p_1, 3'b000}) + 14'sd8 + ($signed({5'd0, cb_p_1}) - $signed({5'd0, cb_n_1}));
            cr_sum_2    <= $signed({2'd0, cr_p_1, 3'b000}) + 14'sd8 + ($signed({5'd0, cr_p_1}) - $signed({5'd0, cr_n_1}));
            cb_mn_2     <= cb_mn_1; cb_mx_2 <= cb_mx_1;
            cr_mn_2     <= cr_mn_1; cr_mx_2 <= cr_mx_1;
            snap_en_2   <= (dLR_1 >= 8'd12) && (adiff(dL_1, dR_1) > 8'd6);
            snap_code_2 <= snap_code(dL_1, dR_1);
            cb_mid_2    <= ({1'b0, cbL_1} + {1'b0, cbR_1} + 9'd1) >> 1;
            cr_mid_2    <= ({1'b0, crL_1} + {1'b0, crR_1} + 9'd1) >> 1;
            cbL_2 <= cbL_1; cbR_2 <= cbR_1; crL_2 <= crL_1; crR_2 <= crR_1;

            cb_cm_3   <= cb_lo_2 ? cb_mn_2 : cb_hi_2 ? cb_mx_2 : cb_sum_2[11:4];
            cr_cm_3   <= cr_lo_2 ? cr_mn_2 : cr_hi_2 ? cr_mx_2 : cr_sum_2[11:4];
            snap_en_3 <= snap_en_2;
            snap_cb_3 <= snap_mix(snap_code_2, cbL_2, cbR_2, cb_mid_2);
            snap_cr_3 <= snap_mix(snap_code_2, crL_2, crR_2, cr_mid_2);
        end
        // Stage yc4: Y comes directly from pre_filter.v (2D de-dither + 2D CAS)
        full_cand <= {y1_3,
                      par_3 ? (crisp_e ? cb_fin_3 : bm_3) : c1_3,
                      par_3 ? (crisp_e ? cr_fin_3 : rm_3) : c2_3};

        if (wr_fa) begin fill_left <= 3'd7; col_sent <= 10'd0; col_done <= 1'b0; end
        else if (adv_fa) begin
            if (fill_left != 3'd0) begin
                fill_left <= fill_left - 3'd1;
                full_b    <= full_cand;
                full_a    <= full_cand;
            end else begin
                full_a <= full_b;
                if (!col_done) begin
                    full_b   <= full_cand;
                    col_sent <= col_sent + 10'd1;
                    if (col_sent == 10'd718) col_done <= 1'b1;
                end
            end
        end
    end

    // ------------------------------------------------------------ mix two columns + Wave III RAISR 3x luma
    reg [4:0]  shares [0:19];
    reg [4:0]  share_out /* synthesis syn_preserve = 1 */;
    reg [2:0]  fcx_s0;
    reg [2:0]  fcx_pipe [0:19] /* synthesis syn_srlstyle = "registers" */;
    reg [2:0]  fcx_out /* synthesis syn_preserve = 1 */;
    reg [23:0] full_a1 /* synthesis syn_srlstyle = "registers" */;
    reg [23:0] full_a2 /* synthesis syn_srlstyle = "registers" */;
    reg [23:0] full_a3 /* synthesis syn_srlstyle = "registers" */;
    reg [23:0] full_a4 /* synthesis syn_srlstyle = "registers" */;
    integer    i;
    always @* begin
        shares[0]   = share;
        fcx_pipe[0] = fcx_s0;
    end
    always @(posedge clk) begin
        for (i = 0; i < 19; i = i + 1) begin
            shares[i + 1]   <= shares[i];
            fcx_pipe[i + 1] <= fcx_pipe[i];
        end
        share_out <= shares[19];
        fcx_out   <= fcx_pipe[19];
    end
    always @(posedge clk) begin full_a1 <= full_a; full_a2 <= full_a1; full_a3 <= full_a2; full_a4 <= full_a3; end
    wire [23:0] mixed;
    genvar g;
    generate for (g = 0; g < 3; g = g + 1) begin : part_of
        reg signed [8:0]  d1, d2;
        reg signed [5:0]  w2;
        reg signed [14:0] p3, p4;
        reg [7:0]         m4;
        wire signed [14:0] sum = $signed({3'b000, full_a4[8*g +: 8], 4'd8}) + p4;
        always @(posedge clk) begin
            d1 <= {1'b0, full_b[8*g +: 8]} - {1'b0, full_a[8*g +: 8]};
            d2 <= d1;
            w2 <= {1'b0, share_out};
            p3 <= d2 * w2;
            p4 <= p3;
            m4 <= sum[11:4];
        end
        assign mixed[8*g +: 8] = m4;
    end endgenerate

    // Wave II B1 RAISR 3x luma (3x pROM weight table + 6x 16-bit SDPB ring delays, 6.0 DSP MULT12X12)
    reg        raisr_en_r /* synthesis syn_preserve = 1 */;
    always @(posedge clk) raisr_en_r <= ultra_e && !ela_on_r;
    wire [7:0] r_ym1_w = upper_is_m1 ? b3_d1 : upper_is_0 ? a3_d1 : b3_out;
    wire [7:0] r_y0_w  = upper_is_m1 ? b3_d1 : a3_d1;
    wire [7:0] r_y1_w  = (upper_is_m1 || below_all) ? (upper_is_m1 ? b3_d1 : a3_d1) : b3_d1;
    wire [7:0] r_y2_w  = below_all ? a3_d1 : upper_is_last_m1 ? b3_d1 : a3_out;
    wire [2:0] fcx_pre = fcx_pipe[19];
    wire [7:0] raisr_y;
    raisr_3x u_raisr (
        clk, raisr_en_r, wr_fill, advances[5], advances[13], advances[18], col_span_r,
        r_ym1_w, r_y0_w, r_y1_w, r_y2_w, fcy_out, fcx_out, fcx_pre, raisr_y
    );

    reg [23:0] mix_s0  /* synthesis syn_srlstyle = "registers" */;
    reg [23:0] mix_s1  /* synthesis syn_srlstyle = "registers" */;
    reg [23:0] mix_s2  /* synthesis syn_srlstyle = "registers" */;
    reg [23:0] mix_s3  /* synthesis syn_srlstyle = "registers" */;
    reg [23:0] mix_s4  /* synthesis syn_srlstyle = "registers" */;
    reg [23:0] mix_s5  /* synthesis syn_srlstyle = "registers" */;
    reg [23:0] mix_s6  /* synthesis syn_srlstyle = "registers" */;
    reg [23:0] mix_s7  /* synthesis syn_srlstyle = "registers" */;
    reg [23:0] mix_s8  /* synthesis syn_srlstyle = "registers" */;
    reg [23:0] mix_s9  /* synthesis syn_srlstyle = "registers" */;
    reg [23:0] mix_s10 /* synthesis syn_srlstyle = "registers" */;
    reg [23:0] mix_s11 /* synthesis syn_srlstyle = "registers" */;
    reg [23:0] mix_s12 /* synthesis syn_srlstyle = "registers" */;
    reg [23:0] mix_s13 /* synthesis syn_srlstyle = "registers" */;
    reg [23:0] mix_s14 /* synthesis syn_srlstyle = "registers" */;
    always @(posedge clk) begin
        mix_s0  <= mixed;
        mix_s1  <= mix_s0;  mix_s2  <= mix_s1;
        mix_s3  <= mix_s2;
        mix_s4  <= mix_s3;  mix_s5  <= mix_s4;  mix_s6  <= mix_s5;
        mix_s7  <= mix_s6;  mix_s8  <= mix_s7;  mix_s9  <= mix_s8;
        mix_s10 <= mix_s9;  mix_s11 <= mix_s10; mix_s12 <= mix_s11;
        mix_s13 <= mix_s12; mix_s14 <= mix_s13;
    end
    wire [23:0] mixed_fin = raisr_en_r ? {raisr_y, mix_s14[15:0]} : mix_s14;

    // ------------------------------------------------------------ 9-bit BT.601 / BT.709 matrix (Full / TV Limited)
    reg signed [8:0]  y8 /* synthesis syn_preserve = 1 */;
    reg signed [8:0]  cb8, cr8;
    reg signed [20:0] yy9, rr9, gr9, gb9, bb9, yy10, rr10, g10, bb10, r11, g11, b11;
    function [7:0] clip_rgb(input signed [20:0] v, input lim);
        reg signed [11:0] q;
        begin
            q = v[20:9];
            if (lim)
                clip_rgb = (q < 12'sd16) ? 8'd16 : (q > 12'sd235) ? 8'd235 : q[7:0];
            else
                clip_rgb = q[11] ? 8'd0 : |q[10:8] ? 8'd255 : q[7:0];
        end
    endfunction
    reg [7:0] r12, g12, b12;
    reg [7:0] luma12 /* synthesis syn_preserve = 1 */;
    reg [7:0] luma13, luma14;
    reg [7:0] r13 /* synthesis syn_srlstyle = "registers" */;
    reg [7:0] g13 /* synthesis syn_srlstyle = "registers" */;
    reg [7:0] b13 /* synthesis syn_srlstyle = "registers" */;
    reg [7:0] r14 /* synthesis syn_srlstyle = "registers" */;
    reg [7:0] g14 /* synthesis syn_srlstyle = "registers" */;
    reg [7:0] b14 /* synthesis syn_srlstyle = "registers" */;
    reg [7:0] r14b /* synthesis syn_srlstyle = "registers" */;
    reg [7:0] g14b /* synthesis syn_srlstyle = "registers" */;
    reg [7:0] b14b /* synthesis syn_srlstyle = "registers" */;
    reg [16:0] bloom_p13, bloom_q14;
    reg [8:0] g_scan14 /* synthesis syn_preserve = 1 */;
    reg [6:0] bloom_hi14 /* synthesis syn_preserve = 1 */;
    reg [7:0] r15  /* synthesis syn_srlstyle = "registers" */;
    reg [7:0] g15  /* synthesis syn_srlstyle = "registers" */;
    reg [7:0] b15  /* synthesis syn_srlstyle = "registers" */;
    reg [7:0] r15b /* synthesis syn_srlstyle = "registers" */;
    reg [7:0] g15b /* synthesis syn_srlstyle = "registers" */;
    reg [7:0] b15b /* synthesis syn_srlstyle = "registers" */;
    reg [7:0] r16b /* synthesis syn_srlstyle = "registers" */;
    reg [7:0] g16b /* synthesis syn_srlstyle = "registers" */;
    reg [7:0] b16b /* synthesis syn_srlstyle = "registers" */;
    reg [8:0] g_eff15_r /* synthesis syn_preserve = 1 */;
    reg [8:0] g_eff15_g /* synthesis syn_preserve = 1 */;
    reg [8:0] g_eff15_b /* synthesis syn_preserve = 1 */;
    reg [16:0] r_sc_p, g_sc_p, b_sc_p;
    reg [16:0] r_sc_q, g_sc_q, b_sc_q;
    reg signed [10:0] c_yy, c_rr, c_gr, c_gb;
    reg signed [11:0] c_bb;
    wire [9:0]  g_sum13 = {1'b0, g_dark} + {2'b00, bloom_q14[16:9]};
    // 0-DSP CRT phosphor mask / LCD grid coordinate delay (RAM16 SRL + registered output FF)
    reg [6:0] mask_pipe [0:PICTURE_DELAY-23];
    reg [6:0] mask_tok_r /* synthesis syn_preserve = 1 */;
    reg [2:0] mask_hit14;
    wire       slot_bar = (mask_tok_r[1] ? (mask_tok_r[3:2] == 2'd1) : (mask_tok_r[3:2] == 2'd3));
    wire [9:0] g_dim_raw = {1'b0, g_scan14} >> 1;
    wire [9:0] g_dim_sum = g_dim_raw + {3'b000, bloom_hi14};
    wire [8:0] g_dim_c   = (g_dim_sum >= 10'd256) ? 9'd256 : g_dim_sum[8:0];
    // Conflict-free 9x9x9 x 8-preset 12-bit/ch tetrahedral 3D LUT (+10 clk; RAM16 SRL + registered FF)
    reg [7:0]  pre_r, pre_g, pre_b;
    reg [11:0] pre12_r, pre12_g, pre12_b;
    reg [35:0] pre12_pipe [0:8] /* synthesis syn_srlstyle = "registers" */;
    reg [35:0] pre12_out /* synthesis syn_preserve = 1 */;
    wire [11:0] lut3d_r, lut3d_g, lut3d_b;
    color_lut3d u_lut3d (clk, color_e, pre_r, pre_g, pre_b, lut3d_r, lut3d_g, lut3d_b);
    // 3 explicit zero-function TPDF 12->8-bit dither + post-LUT TV-Limited clamp channels (Verilator/Gowin safe!)
    reg [15:0] lfsr_a = 16'hACE1;
    reg [15:0] lfsr_b = 16'hBEEF;
    reg signed [4:0] tpdf_r, tpdf_g, tpdf_b;
    reg [11:0] sel12_r_r, sel12_g_r, sel12_b_r;
    reg        dith_en_r, tv_d_r, tv_d2_r;
    reg [7:0]  dith1_r, dith1_g, dith1_b;
    wire [7:0] qd_r, qd_g, qd_b;
    genvar tc;
    generate
        for (tc = 0; tc < 3; tc = tc + 1) begin : tpdf_ch
            wire [11:0] vc = (tc == 0) ? sel12_r_r : (tc == 1) ? sel12_g_r : sel12_b_r;
            wire signed [4:0] tn = (tc == 0) ? tpdf_r : (tc == 1) ? tpdf_g : tpdf_b;
            wire signed [13:0] sc = $signed({2'd0, vc}) + {{9{tn[4]}}, tn};
            wire [7:0]  qd = (!dith_en_r || vc == 12'd0 || vc >= 12'd4080) ? vc[11:4]
                           : sc[13] ? 8'd0
                           : (sc[12:4] >= 9'd255) ? 8'd255
                           : sc[11:4];
            if (tc == 0) assign qd_r = qd;
            if (tc == 1) assign qd_g = qd;
            if (tc == 2) assign qd_b = qd;
        end
    endgenerate
    wire [7:0] tv_r = tv_d2_r ? ((dith1_r < 8'd16) ? 8'd16 : (dith1_r > 8'd235) ? 8'd235 : dith1_r) : dith1_r;
    wire [7:0] tv_g = tv_d2_r ? ((dith1_g < 8'd16) ? 8'd16 : (dith1_g > 8'd235) ? 8'd235 : dith1_g) : dith1_g;
    wire [7:0] tv_b = tv_d2_r ? ((dith1_b < 8'd16) ? 8'd16 : (dith1_b > 8'd235) ? 8'd235 : dith1_b) : dith1_b;

    // ------------------------------------------------------------ Built-in BARS / GRID / PLUGE / CHECK patterns
    // Token computed at (x_turn, y_turn) and delayed by PICTURE_DELAY-2 clocks to match rgb stage.
    reg [2:0] pat_bar, pat_bar_r;
    reg [3:0] pat_ramp, pat_ramp_r;
    reg       pat_bot, pat_hi, pat_mid, pat_bot_r, pat_hi_r, pat_mid_r;
    reg [2:0] pat_pluge, pat_pluge_r;
    reg [10:0] v_pluge_end /* synthesis syn_preserve = 1 */;
    reg [11:0] h_act_m1, h_act_m65;
    reg [10:0] v_act_m1, v_act_m49;
    reg        pat_pluge_y_ok;
    reg       pat_chk_o, pat_chk_i, pat_chk_p, pat_chk_or, pat_chk_ir, pat_chk_pr;
    reg [23:0] pat_rgb_r;
    wire [8:0] xt8 = x_turn[11:3];
    always @* begin
        pat_bot = y_turn >= ({1'b0, v_act_e[10:1]} + {2'b00, v_act_e[10:2]}); // bottom 1/4
        if (h_act_e == 12'd1280) begin
            pat_bar  = (xt8 < 9'd20) ? 3'd0 : (xt8 < 9'd40) ? 3'd1 : (xt8 < 9'd60) ? 3'd2
                     : (xt8 < 9'd80) ? 3'd3 : (xt8 < 9'd100) ? 3'd4 : (xt8 < 9'd120) ? 3'd5
                     : (xt8 < 9'd140) ? 3'd6 : 3'd7;
            pat_ramp = x_turn[10] ? 4'd15 : x_turn[9:6];
        end else begin
            pat_bar  = (xt8 < 9'd30) ? 3'd0 : (xt8 < 9'd60) ? 3'd1 : (xt8 < 9'd90) ? 3'd2
                     : (xt8 < 9'd120) ? 3'd3 : (xt8 < 9'd150) ? 3'd4 : (xt8 < 9'd180) ? 3'd5
                     : (xt8 < 9'd210) ? 3'd6 : 3'd7;
            if (xt8 < 9'd120) begin
                if (xt8 < 9'd60)
                    pat_ramp = (xt8 < 9'd30) ? ((xt8 < 9'd15) ? 4'd0 : 4'd1) : ((xt8 < 9'd45) ? 4'd2 : 4'd3);
                else
                    pat_ramp = (xt8 < 9'd90) ? ((xt8 < 9'd75) ? 4'd4 : 4'd5) : ((xt8 < 9'd105) ? 4'd6 : 4'd7);
            end else begin
                if (xt8 < 9'd180)
                    pat_ramp = (xt8 < 9'd150) ? ((xt8 < 9'd135) ? 4'd8 : 4'd9) : ((xt8 < 9'd165) ? 4'd10 : 4'd11);
                else
                    pat_ramp = (xt8 < 9'd210) ? ((xt8 < 9'd195) ? 4'd12 : 4'd13) : ((xt8 < 9'd225) ? 4'd14 : 4'd15);
            end
        end
        pat_hi  = (x_turn == 12'd0) || (x_turn == h_act_m1)
                || (y_turn == 11'd0) || (y_turn == v_act_m1)
                || (x_turn == {1'b0, h_act_e[11:1]}) || (y_turn == {1'b0, v_act_e[10:1]});
        pat_mid = (x_turn[5:0] == 6'd0) || (y_turn[5:0] == 6'd0);
        // PLUGE (vertical calibration bars in central band; scaled cleanly for 720p & 1080p/1440p)
        if (!pat_pluge_y_ok)
            pat_pluge = 3'd0;
        else if (h_act_e == 12'd1280) begin
            if      (x_turn >= 12'd160 && x_turn < 12'd240)  pat_pluge = 3'd1; // sub-black (0)
            else if (x_turn >= 12'd280 && x_turn < 12'd360)  pat_pluge = 3'd2; // ref black (p_lo)
            else if (x_turn >= 12'd400 && x_turn < 12'd480)  pat_pluge = 3'd3; // +2% (p_lo + 6)
            else if (x_turn >= 12'd520 && x_turn < 12'd600)  pat_pluge = 3'd4; // +4% (p_lo + 11)
            else if (x_turn >= 12'd640 && x_turn < 12'd720)  pat_pluge = 3'd5; // +8% (p_lo + 20)
            else if (x_turn >= 12'd840 && x_turn < 12'd1120) pat_pluge = 3'd6; // peak white (p_hi)
            else pat_pluge = 3'd0;
        end else begin
            if      (x_turn >= 12'd200  && x_turn < 12'd320)  pat_pluge = 3'd1; // sub-black (0)
            else if (x_turn >= 12'd400  && x_turn < 12'd520)  pat_pluge = 3'd2; // ref black (p_lo)
            else if (x_turn >= 12'd600  && x_turn < 12'd720)  pat_pluge = 3'd3; // +2% (p_lo + 6)
            else if (x_turn >= 12'd800  && x_turn < 12'd920)  pat_pluge = 3'd4; // +4% (p_lo + 11)
            else if (x_turn >= 12'd1000 && x_turn < 12'd1120) pat_pluge = 3'd5; // +8% (p_lo + 20)
            else if (x_turn >= 12'd1240 && x_turn < 12'd1640) pat_pluge = 3'd6; // peak white (p_hi)
            else pat_pluge = 3'd0;
        end
        // CHECK (1x1 pixel checkerboard + 0% white border + 5% mid-gray safe frame)
        pat_chk_o = (x_turn == 12'd0) || (x_turn == h_act_m1)
                  || (y_turn == 11'd0) || (y_turn == v_act_m1);
        pat_chk_i = (x_turn == 12'd64) || (x_turn == h_act_m65)
                  || (y_turn == 11'd48) || (y_turn == v_act_m49);
        pat_chk_p = x_turn[0] ^ y_turn[0];
    end
    reg [6:0] pat_pipe [0:PICTURE_DELAY-6];
    reg [6:0] pat_now_r /* synthesis syn_preserve = 1 */;
    reg [PICTURE_DELAY-4:0] framed;
    reg [PICTURE_DELAY-4:0] vwin_pipe;
    reg framed_r /* synthesis syn_preserve = 1 */;
    reg framed_g /* synthesis syn_preserve = 1 */;
    reg framed_b /* synthesis syn_preserve = 1 */;
    reg vwin_r   /* synthesis syn_preserve = 1 */;
    reg vwin_g   /* synthesis syn_preserve = 1 */;
    reg vwin_b   /* synthesis syn_preserve = 1 */;
    integer p;
    wire [6:0] pat_now = pat_now_r;
    wire [7:0] p_lo    = tv_e ? 8'd16 : 8'd0;
    wire [7:0] p_hi    = tv_e ? 8'd235 : 8'd255;
    wire [7:0] p_mid   = 8'd120;
    // Pure shift-add *14 (16-2) saves 0.5 DSP & eliminates combinational DSP path
    wire [7:0] p_ramp  = tv_e ? (8'd16 + ({pat_now[3:0], 4'd0} - {3'd0, pat_now[3:0], 1'b0})) : {pat_now[3:0], pat_now[3:0]};
    wire [7:0] p_p2    = p_lo + 8'd6;
    wire [7:0] p_p4    = p_lo + 8'd11;
    wire [7:0] p_p8    = p_lo + 8'd20;
    reg [23:0] pat_rgb;
    always @* begin
        case (pat_e)
            3'd1: begin // BARS
                if (pat_now[4])
                    pat_rgb = {p_ramp, p_ramp, p_ramp};
                else case (pat_now[2:0])
                    3'd0:    pat_rgb = {p_hi, p_hi, p_hi};
                    3'd1:    pat_rgb = {p_hi, p_hi, p_lo};
                    3'd2:    pat_rgb = {p_lo, p_hi, p_hi};
                    3'd3:    pat_rgb = {p_lo, p_hi, p_lo};
                    3'd4:    pat_rgb = {p_hi, p_lo, p_hi};
                    3'd5:    pat_rgb = {p_hi, p_lo, p_lo};
                    3'd6:    pat_rgb = {p_lo, p_lo, p_hi};
                    default: pat_rgb = {p_lo, p_lo, p_lo};
                endcase
            end
            3'd2: pat_rgb = pat_now[6] ? {p_hi, p_hi, p_hi} : pat_now[5] ? {p_mid, p_mid, p_mid} : {p_lo, p_lo, p_lo};
            3'd3: case (pat_now[2:0]) // PLUGE
                3'd1:    pat_rgb = 24'h000000;
                3'd3:    pat_rgb = {p_p2, p_p2, p_p2};
                3'd4:    pat_rgb = {p_p4, p_p4, p_p4};
                3'd5:    pat_rgb = {p_p8, p_p8, p_p8};
                3'd6:    pat_rgb = {p_hi, p_hi, p_hi};
                default: pat_rgb = {p_lo, p_lo, p_lo};
            endcase
            3'd4: pat_rgb = pat_now[6] ? {p_hi, p_hi, p_hi} : pat_now[5] ? {p_mid, p_mid, p_mid}
                          : pat_now[0] ? {p_hi, p_hi, p_hi} : {p_lo, p_lo, p_lo};
            default: pat_rgb = 24'h000000;
        endcase
    end

    // Full 0..255 clip before scanlines/3D LUT; TV-Limited [16..235] clamp runs post-LUT!
    wire [7:0] r12_w = clip_rgb(r11, 1'b0);
    wire [7:0] g12_w = clip_rgb(g11, 1'b0);
    wire [7:0] b12_w = clip_rgb(b11, 1'b0);
    wire [9:0] lm_a = {2'd0, r12_w};
    wire [9:0] lm_b = {1'd0, g12_w, 1'b0};
    wire [9:0] lm_c = {2'd0, b12_w};
    wire [9:0] lm_s = lm_a ^ lm_b ^ lm_c;
    wire [9:0] lm_k = ((lm_a & lm_b) | (lm_b & lm_c) | (lm_a & lm_c)) << 1;
    wire [9:0] luma12_w = lm_s + lm_k;
    wire [12:0] r_sc12_w = (r_sc_q + 17'd8) >> 4;
    wire [12:0] g_sc12_w = (g_sc_q + 17'd8) >> 4;
    wire [12:0] b_sc12_w = (b_sc_q + 17'd8) >> 4;
    wire [16:0] r_sc8_w  = (r_sc_q + 17'd128) >> 8;
    wire [16:0] g_sc8_w  = (g_sc_q + 17'd128) >> 8;
    wire [16:0] b_sc8_w  = (b_sc_q + 17'd128) >> 8;

    always @(posedge clk) begin
        v_pluge_end    <= v_act_e - 11'd120;
        h_act_m1       <= h_act_e - 12'd1;
        h_act_m65      <= h_act_e - 12'd65;
        v_act_m1       <= v_act_e - 11'd1;
        v_act_m49      <= v_act_e - 11'd49;
        pat_pluge_y_ok <= (y >= 11'd120) && (y < v_pluge_end);
        y8   <= {1'b0, mixed_fin[23:16]} - 9'd16;
        cb8  <= {1'b0, mixed_fin[15:8]} - 9'd128;
        cr8  <= {1'b0, mixed_fin[7:0]} - 9'd128;
        // 9-bit BT.601 / BT.709 matrix on DSPs (PREG+OREG -> >200 MHz on Rev A & Rev B!)
        c_yy <= tv_e ? 11'sd512 : 11'sd596;
        c_bb <= bt709_e ? (tv_e ? 12'sd928 : 12'sd1083) : (tv_e ? 12'sd886 : 12'sd1033);
        c_rr <= bt709_e ? (tv_e ? 11'sd787 : 11'sd918) : (tv_e ? 11'sd701 : 11'sd817);
        c_gr <= bt709_e ? (tv_e ? 11'sd234 : 11'sd273) : (tv_e ? 11'sd357 : 11'sd416);
        c_gb <= bt709_e ? (tv_e ? 11'sd93  : 11'sd109) : (tv_e ? 11'sd172 : 11'sd201);
        yy9  <= y8 * c_yy;
        rr9  <= cr8 * c_rr;
        gr9  <= cr8 * c_gr;
        gb9  <= cb8 * c_gb;
        bb9  <= cb8 * c_bb;
        yy10 <= yy9 + (tv_e ? 21'sd8448 : 21'sd256);
        rr10 <= rr9;
        g10  <= gr9 + gb9;
        bb10 <= bb9;
        r11  <= yy10 + rr10;
        g11  <= yy10 - g10;
        b11  <= yy10 + bb10;
        r12    <= r12_w;
        g12    <= g12_w;
        b12    <= b12_w;
        luma12 <= luma12_w[9:2];

        // Scanline & CRT phosphor mask pipeline (exact alignment with r_sc_q -> pre_r)
        r13  <= r12; g13  <= g12; b13  <= b12;
        r14  <= r13;   g14  <= g13;   b14  <= b13;
        r14b <= r14;   g14b <= g14;   b14b <= b14;
        r15  <= r14b;  g15  <= g14b;  b15  <= b14b;
        r15b <= r15;   g15b <= g15;   b15b <= b15;
        r16b <= r15b;  g16b <= g15b;  b16b <= b15b;
        if (sc_or_mk_r) begin
            bloom_p13  <= g_inv * {1'b0, luma12};
            bloom_q14  <= bloom_p13;
            luma13     <= luma12;
            luma14     <= luma13;
            g_scan14   <= (scan_e == 2'd0) ? 9'd256 : (g_sum13 >= 10'd256 ? 9'd256 : g_sum13[8:0]);
            // Decouple CRT mask bloom from g_inv so bright peaks keep subtle lift even when scan_e == 0.
            bloom_hi14 <= {2'b00, luma14[7:3]};
            case (mask_e)
                3'd1:    mask_hit14 <= mask_tok_r[0] ? 3'b010 : 3'b101;                                          // GRILLE 2px MG
                3'd2:    mask_hit14 <= slot_bar ? 3'b000 : ((mask_tok_r[0] ^ mask_tok_r[3]) ? 3'b010 : 3'b101);  // SLOT
                3'd3:    mask_hit14 <= (mask_tok_r[0] ^ mask_tok_r[2]) ? 3'b010 : 3'b101;                        // SHADOW
                3'd4:    mask_hit14 <= (mask_tok_r[5:4] == 2'd0) ? 3'b100 : (mask_tok_r[5:4] == 2'd1) ? 3'b010 : 3'b001; // RGB 3PX
                3'd5:    mask_hit14 <= mask_tok_r[6] ? 3'b000 : 3'b111;                                          // LCD GRID
                default: mask_hit14 <= 3'b111;
            endcase
            g_eff15_r <= (mask_e == 3'd0 || mask_hit14[2]) ? g_scan14 : g_dim_c;
            g_eff15_g <= (mask_e == 3'd0 || mask_hit14[1]) ? g_scan14 : g_dim_c;
            g_eff15_b <= (mask_e == 3'd0 || mask_hit14[0]) ? g_scan14 : g_dim_c;
            r_sc_p    <= r15 * g_eff15_r;
            g_sc_p    <= g15 * g_eff15_g;
            b_sc_p    <= b15 * g_eff15_b;
            r_sc_q    <= r_sc_p;
            g_sc_q    <= g_sc_p;
            b_sc_q    <= b_sc_p;
            mask_pipe[0] <= {lcd_bar, x_mod3, y_turn[1:0], x_turn[1:0]};
            for (p = 0; p < PICTURE_DELAY - 23; p = p + 1) mask_pipe[p + 1] <= mask_pipe[p];
            mask_tok_r   <= mask_pipe[PICTURE_DELAY - 23];
        end

        if (pat_on_r) begin
            pat_bar_r   <= pat_bar;
            pat_ramp_r  <= pat_ramp;
            pat_bot_r   <= pat_bot;
            pat_hi_r    <= pat_hi;
            pat_mid_r   <= pat_mid;
            pat_pluge_r <= pat_pluge;
            pat_chk_or  <= pat_chk_o;
            pat_chk_ir  <= pat_chk_i;
            pat_chk_pr  <= pat_chk_p;
            pat_pipe[0] <= (pat_e == 3'd3) ? {4'd0, pat_pluge_r}
                         : (pat_e == 3'd4) ? {pat_chk_or, pat_chk_ir, 4'd0, pat_chk_pr}
                         : {pat_hi_r, pat_mid_r, pat_bot_r, pat_bot_r ? pat_ramp_r : {1'b0, pat_bar_r}};
            for (p = 0; p < PICTURE_DELAY - 6; p = p + 1) pat_pipe[p + 1] <= pat_pipe[p];
            pat_now_r   <= pat_pipe[PICTURE_DELAY - 6];
            pat_rgb_r   <= pat_rgb;
        end
        // 12-bit Q8.4 feed + 10-clk 3D tetrahedral LUT + TPDF 12->8 dither + post-LUT TV clamp
        pre_r     <= sc_or_mk_r ? r_sc8_w[7:0]   : r16b;
        pre_g     <= sc_or_mk_r ? g_sc8_w[7:0]   : g16b;
        pre_b     <= sc_or_mk_r ? b_sc8_w[7:0]   : b16b;
        pre12_r   <= sc_or_mk_r ? r_sc12_w[11:0] : {r16b, 4'd0};
        pre12_g   <= sc_or_mk_r ? g_sc12_w[11:0] : {g16b, 4'd0};
        pre12_b   <= sc_or_mk_r ? b_sc12_w[11:0] : {b16b, 4'd0};
        pre12_pipe[0] <= {pre12_r, pre12_g, pre12_b};
        for (p = 0; p < 8; p = p + 1) pre12_pipe[p + 1] <= pre12_pipe[p];
        pre12_out <= pre12_pipe[8];
        sel12_r_r <= color_on_r ? lut3d_r : pre12_out[35:24];
        sel12_g_r <= color_on_r ? lut3d_g : pre12_out[23:12];
        sel12_b_r <= color_on_r ? lut3d_b : pre12_out[11:0];
        tpdf_r    <= $signed({1'b0, lfsr_a[3:0]})  + $signed({1'b0, lfsr_b[3:0]})  - 5'sd7;
        tpdf_g    <= $signed({1'b0, lfsr_a[7:4]})  + $signed({1'b0, lfsr_b[7:4]})  - 5'sd7;
        tpdf_b    <= $signed({1'b0, lfsr_a[11:8]}) + $signed({1'b0, lfsr_b[11:8]}) - 5'sd7;
        dith_en_r <= dither_on_r;
        tv_d_r    <= tv_e;
        dith1_r   <= qd_r;
        dith1_g   <= qd_g;
        dith1_b   <= qd_b;
        tv_d2_r   <= tv_d_r;
        lfsr_a    <= {lfsr_a[14:0], lfsr_a[15] ^ lfsr_a[13] ^ lfsr_a[12] ^ lfsr_a[10]};
        lfsr_b    <= {lfsr_b[14:0], lfsr_b[15] ^ lfsr_b[14] ^ lfsr_b[12] ^ lfsr_b[3]};
        framed    <= {framed[PICTURE_DELAY-5:0], running};
        vwin_pipe <= {vwin_pipe[PICTURE_DELAY-5:0], v_in_win};
        framed_r  <= framed[PICTURE_DELAY-5];
        framed_g  <= framed[PICTURE_DELAY-5];
        framed_b  <= framed[PICTURE_DELAY-5];
        vwin_r    <= vwin_pipe[PICTURE_DELAY-6];
        vwin_g    <= vwin_pipe[PICTURE_DELAY-6];
        vwin_b    <= vwin_pipe[PICTURE_DELAY-6];
        rgb <= pat_on_r ? pat_rgb_r
             : !shown_e ? 24'h101030
             : {(framed_r && vwin_r) ? tv_r : (tv_d2_r ? 8'd16 : 8'd0),
                (framed_g && vwin_g) ? tv_g : (tv_d2_r ? 8'd16 : 8'd0),
                (framed_b && vwin_b) ? tv_b : (tv_d2_r ? 8'd16 : 8'd0)};
    end
endmodule
