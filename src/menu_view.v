// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
// Draws the 2-page 24 x 14 telemetry menu (768x448 at 1080p/1440p, 384x224 at 720p) with a 4-px outer border,
// GameCube header/selected row tags (`kind`: 0=body, 1=header, 2=selected, 3=border), live OK/NO/48/32 & VU bars,
// and a compact top-left 12x1 mode-change toast HUD when `!open && toast`. Keeps exact DELAY=39 alignment.
module menu_view #(
    parameter DELAY = 39                // `framed`, `ink` and `kind` answer this many clocks after x and y
) (
    input  wire        clk,
    input  wire        half,
    input  wire [11:0] h_active,
    input  wire [10:0] v_active,
    input  wire [11:0] x,
    input  wire [10:0] y,
    input  wire        open, asking, page, toast, flash_saved,
    input  wire [3:0]  line,
    input  wire [1:0]  offered,
    input  wire        wide,
    input  wire [1:0]  edge_mode,
    input  wire [1:0]  scan_mode,
    input  wire [2:0]  mask_mode,
    input  wire        deint_ela,
    input  wire        tv_range,
    input  wire        bt709,
    input  wire [2:0]  color_prof,
    input  wire [2:0]  zoom_mode,
    input  wire [1:0]  hdmi_mode,
    input  wire [2:0]  test_pat,
    input  wire [1:0]  aud_route,
    input  wire [2:0]  aud_gain,
    input  wire        i2s_delay,
    input  wire        auto_prof,
    input  wire [2:0]  preset,
    input  wire [3:0]  seconds,
    input  wire        pal, fast, interlaced, shown,
    input  wire        pad_seen, aud_active, aud_32k,
    input  wire [2:0]  vu_l, vu_r,
    output wire        framed, ink,
    output wire [1:0]  kind             // 0: body, 1: header, 2: selected, 3: border
);
    reg [46:0] state0 /* synthesis syn_srlstyle = "registers" */;
    reg [46:0] state  /* synthesis syn_srlstyle = "registers" */;
    reg [12:0] stat0  /* synthesis syn_srlstyle = "registers" */;
    reg [12:0] stat   /* synthesis syn_srlstyle = "registers" */;
    always @(posedge clk) begin
        state0 <= {open, asking, page, toast, flash_saved, line, offered, wide, edge_mode, scan_mode,
                   mask_mode, deint_ela, tv_range, bt709, color_prof, zoom_mode, hdmi_mode, test_pat,
                   aud_route, aud_gain, i2s_delay, auto_prof, preset, seconds};
        state  <= state0;
        stat0  <= {shown, pal, fast, interlaced, pad_seen, aud_active, aud_32k, vu_l, vu_r};
        stat   <= stat0;
    end
    wire       open_in     = state[46];
    wire       asking_in   = state[45];
    wire       page_in     = state[44];
    wire       toast_in    = state[43];
    wire       saved_in    = state[42];
    wire [3:0] line_in     = state[41:38];
    wire [1:0] offered_in  = state[37:36];
    wire       wide_in     = state[35];
    wire [1:0] edge_in     = state[34:33];
    wire [1:0] scan_in     = state[32:31];
    wire [2:0] mask_in     = state[30:28];
    wire       deint_in    = state[27];
    wire       tv_in       = state[26];
    wire       bt709_in    = state[25];
    wire [2:0] color_in    = state[24:22];
    wire [2:0] zoom_in     = state[21:19];
    wire [1:0] hdmi_in     = state[18:17];
    wire [2:0] pat_in      = state[16:14];
    wire [1:0] aroute_in   = state[13:12];
    wire [2:0] again_in    = state[11:9];
    wire       i2s_in      = state[8];
    wire       aprof_in    = state[7];
    wire [2:0] preset_in   = state[6:4];
    wire [3:0] seconds_in  = state[3:0];

    wire       s_shown     = stat[12];
    wire [2:0] s_mode      = stat[11:9];
    wire       s_pad       = stat[8];
    wire       s_aud       = stat[7];
    wire       s_32k       = stat[6];
    wire [2:0] s_vul       = stat[5:3];
    wire [2:0] s_vur       = stat[2:0];

    // 1: local input regs; 2: centered box offset + top-left toast offset; 3: box coords & 4-px/2-px border.
    reg [11:0] x_mv, left;
    reg [10:0] y_mv, top;
    reg        half_mv /* synthesis syn_preserve = 1 */;
    reg signed [12:0] from_left, t_from_left;
    reg signed [11:0] from_top, t_from_top;
    reg [9:0]  bx, t_bx;
    reg [8:0]  by, t_by;
    reg        in2, t_in2;
    always @(posedge clk) begin
        x_mv        <= x;
        y_mv        <= y;
        half_mv     <= half;
        left        <= {1'b0, h_active[11:1]} - (half ? 12'd192 : 12'd384);
        top         <= {1'b0, v_active[10:1]} - (half ? 11'd112 : 11'd224);
        from_left   <= $signed({1'b0, x_mv}) - $signed({1'b0, left});
        from_top    <= $signed({1'b0, y_mv}) - $signed({1'b0, top});
        t_from_left <= $signed({1'b0, x_mv}) - (half_mv ? 13'sd16 : 13'sd32);
        t_from_top  <= $signed({1'b0, y_mv}) - (half_mv ? 12'sd16 : 12'sd32);
        bx          <= half_mv ? {from_left[8:0], 1'b0}   : from_left[9:0];
        by          <= half_mv ? {from_top[7:0], 1'b0}    : from_top[8:0];
        t_bx        <= half_mv ? {t_from_left[8:0], 1'b0} : t_from_left[9:0];
        t_by        <= half_mv ? {t_from_top[7:0], 1'b0}  : t_from_top[8:0];
        in2         <= open_in && !from_left[12] && !from_top[11]
                       && (half_mv ? (from_left[11:0] < 12'd384 && from_top[10:0] < 11'd224)
                                   : (from_left[11:0] < 12'd768 && from_top[10:0] < 11'd448));
        t_in2       <= !open_in && toast_in && !t_from_left[12] && !t_from_top[11]
                       && (half_mv ? (t_from_left[11:0] < 12'd192 && t_from_top[10:0] < 11'd16)
                                   : (t_from_left[11:0] < 12'd384 && t_from_top[10:0] < 11'd32));
    end

    // 4: which text row, bank & style tag (shared exact pipeline for main box AND toast HUD)
    reg [5:0]  left_text, right_text;
    reg        right_bank1, is_toast3, blank3;
    reg [1:0]  row_kind3;
    reg [10:0] at3;
    reg [2:0]  dot_x3, dot_y3;
    reg        in3, border3;
    wire [3:0] row_idx = by[8:5];
    wire [4:0] by_sub   = by[4:0] - 5'd2;
    wire [4:0] t_by_sub = t_by[4:0] - 5'd2;
    wire [5:0] mask_row = (mask_in == 3'd4) ? 6'd17 : (mask_in == 3'd5) ? 6'd18 : (6'd52 + {4'd0, mask_in[1:0]});
    wire [5:0] mode_row = !s_shown ? 6'd35 : (6'd32 + {3'd0, s_mode});
    always @(posedge clk) begin
        right_bank1 <= 1'b0;
        is_toast3   <= 1'b0;
        blank3      <= 1'b0;
        if (!open_in) begin
            // Compact top-left 12-char mode toast HUD
            left_text   <= 6'd0;
            right_text  <= mode_row;
            row_kind3   <= 2'd1;
            is_toast3   <= t_in2;
            at3         <= {6'd0, t_bx[9:5]};
            dot_x3      <= t_bx[4:2];
            dot_y3      <= (t_by[4:0] < 5'd2 || t_by[4:0] >= 5'd30) ? 3'd7 : t_by_sub[4:2];
            in3         <= t_in2;
            border3     <= t_bx < 10'd2 || t_bx >= 10'd382 || t_by < 9'd2 || t_by >= 9'd30;
        end else begin
            left_text  <= {1'b0, asking_in, row_idx};
            right_text <= {1'b0, asking_in, row_idx};
            row_kind3  <= (row_idx == 4'd0) ? 2'd1 : 2'd0;
            if (asking_in) begin
                // Mask packed Bank 0 / Page 1 strings behind the 15 s confirmation prompt.
                blank3 <= (row_idx != 4'd0) && (row_idx != 4'd4) && (row_idx != 4'd6) && (row_idx != 4'd8);
            end else begin
                if (!page_in) case (row_idx)
                    4'd1:  right_text <= mode_row;
                    4'd2:  begin right_text <= 6'd40 + {4'd0, offered_in}; if (line_in == 4'd0) row_kind3 <= 2'd2; end
                    4'd3:  begin right_text <= 6'd43 + {5'd0, wide_in};    if (line_in == 4'd1) row_kind3 <= 2'd2; end
                    4'd4:  begin right_text <= (edge_in == 2'd3) ? 6'd9 : (6'd45 + {4'd0, edge_in}); if (line_in == 4'd2) row_kind3 <= 2'd2; end
                    4'd5:  begin right_text <= 6'd48 + {4'd0, scan_in};    if (line_in == 4'd3) row_kind3 <= 2'd2; end
                    4'd6:  begin right_text <= mask_row;                   if (line_in == 4'd4) row_kind3 <= 2'd2; end
                    4'd7:  begin right_text <= 6'd56 + {5'd0, deint_in};   if (line_in == 4'd5) row_kind3 <= 2'd2; end
                    4'd8:  begin right_text <= 6'd58 + {5'd0, tv_in};      if (line_in == 4'd6) row_kind3 <= 2'd2; end
                    4'd9:  begin right_text <= 6'd60 + {4'd0, hdmi_in};    if (line_in == 4'd7) row_kind3 <= 2'd2; end
                    4'd10: begin right_text <= 6'd26 + {3'd0, pat_in};     if (line_in == 4'd8) row_kind3 <= 2'd2; end
                    4'd11: if (line_in == 4'd9) row_kind3 <= 2'd2;
                    default: ;
                endcase else case (row_idx)
                    4'd0:  begin left_text <= 6'd14; right_text <= 6'd14; end // Page 1 header [2/2]
                    4'd1:  begin left_text <= 6'd1;  right_text <= mode_row; end
                    4'd2:  begin left_text <= 6'd26; right_text <= 6'd1 + {3'd0, preset_in};                       if (line_in == 4'd0) row_kind3 <= 2'd2; end
                    4'd3:  begin left_text <= 6'd27; right_text <= 6'd36 + {3'd0, color_in};  right_bank1 <= 1'b1; if (line_in == 4'd1) row_kind3 <= 2'd2; end
                    4'd4:  begin left_text <= 6'd28; right_text <= 6'd44 + {3'd0, zoom_in};   right_bank1 <= 1'b1; if (line_in == 4'd2) row_kind3 <= 2'd2; end
                    4'd5:  begin left_text <= 6'd29; right_text <= bt709_in ? 6'd21 : 6'd19;                       if (line_in == 4'd3) row_kind3 <= 2'd2; end
                    4'd6:  begin left_text <= 6'd30; right_text <= 6'd49 + {4'd0, aroute_in}; right_bank1 <= 1'b1; if (line_in == 4'd4) row_kind3 <= 2'd2; end
                    4'd7:  begin left_text <= 6'd31; right_text <= 6'd53 + {3'd0, again_in};  right_bank1 <= 1'b1; if (line_in == 4'd5) row_kind3 <= 2'd2; end
                    4'd8:  begin left_text <= 6'd32; right_text <= 6'd61 + {5'd0, i2s_in};    right_bank1 <= 1'b1; if (line_in == 4'd6) row_kind3 <= 2'd2; end
                    4'd9:  begin left_text <= 6'd33; right_text <= aprof_in ? 6'd23 : 6'd48;                       if (line_in == 4'd7) row_kind3 <= 2'd2; end
                    4'd10: begin left_text <= 6'd34; right_text <= saved_in ? 6'd31 : 6'd25;                       if (line_in == 4'd8) row_kind3 <= 2'd2; end
                    4'd11: begin left_text <= 6'd35; right_text <= 6'd63;                                          if (line_in == 4'd9) row_kind3 <= 2'd2; end
                    4'd13: begin left_text <= 6'd15; right_text <= 6'd15; end // Page 1 footer
                    default: ;
                endcase
            end
            at3     <= {2'b00, row_idx, bx[9:5]};
            dot_x3  <= bx[4:2];
            dot_y3  <= (by[4:0] < 5'd2 || by[4:0] >= 5'd30) ? 3'd7 : by_sub[4:2];
            in3     <= in2;
            border3 <= bx < 10'd4 || bx >= 10'd764 || by < 9'd2 || by >= 9'd446;
        end
    end

    // 5: letter addr; 6: menu_text ROM; 7: letter5_r; 8: dynamic token subst; 9: font ROM; 10: dots; 11: ink/kind.
    reg  [10:0] at4;
    wire [5:0]  letter5;
    reg  [5:0]  letter6, letter7;
    wire [7:0]  dots8;
    reg  [7:0]  dots9;
    reg  [2:0]  dot_x4 /* synthesis syn_srlstyle = "registers" */;
    reg  [2:0]  dot_x5 /* synthesis syn_srlstyle = "registers" */;
    reg  [2:0]  dot_x6 /* synthesis syn_srlstyle = "registers" */;
    reg  [2:0]  dot_x7 /* synthesis syn_srlstyle = "registers" */;
    reg  [2:0]  dot_x8 /* synthesis syn_srlstyle = "registers" */;
    reg  [2:0]  dot_x9 /* synthesis syn_srlstyle = "registers" */;
    reg  [2:0]  dot_y4 /* synthesis syn_srlstyle = "registers" */;
    reg  [2:0]  dot_y5 /* synthesis syn_srlstyle = "registers" */;
    reg  [2:0]  dot_y6 /* synthesis syn_srlstyle = "registers" */;
    reg  [2:0]  dot_y7 /* synthesis syn_srlstyle = "registers" */;
    reg  [1:0]  kind_p [0:6] /* synthesis syn_srlstyle = "registers" */;
    reg         ink10;
    reg  [10:4] in_pipe /* synthesis syn_srlstyle = "registers" */;
    integer k;
    menu_text text (clk, at4, letter5);
    menu_font font (clk, {letter7, dot_y7}, dots8);

    wire       use_right = at3[4:0] >= 5'd14;
    wire [4:0] col_bank  = right_bank1 ? (at3[4:0] - 5'd14) : at3[4:0];
    wire       toast_mid = at3[4:0] >= 5'd1 && at3[4:0] <= 5'd10;
    // ASCII codes minus 32: 'O'=47, 'K'=43, 'N'=46, '3'=19, '2'=18, '4'=20, '8'=24, '.'=14
    // Tokens: '!'=1, '"'=2 (LOCK), '#'=3, '$'=4 (PAD), '&'=6, '\''=7 (AUD), '('=8 (VU L), ')'=9 (VU R), '^'=62, '_'=63 (seconds)
    always @(posedge clk) begin
        if (in3) begin
            if (blank3)
                at4 <= 11'd0;
            else if (is_toast3)
                at4 <= toast_mid ? {right_text, at3[4:0] + 5'd13} : 11'd0;
            else
                at4 <= {use_right ? right_text : left_text, use_right ? col_bank : at3[4:0]};
        end
        letter6 <= letter5;
        if (in_pipe[6]) case (letter6)
            6'd62:   letter7 <= {5'd8, seconds_in >= 4'd10};
            6'd63:   letter7 <= 6'd16 + {2'd0, seconds_in >= 4'd10 ? seconds_in - 4'd10 : seconds_in};
            6'd1:    letter7 <= s_shown ? 6'd47 : 6'd46; // LOCK char 0: O / N
            6'd2:    letter7 <= s_shown ? 6'd43 : 6'd47; // LOCK char 1: K / O
            6'd3:    letter7 <= s_pad   ? 6'd47 : 6'd46; // PAD  char 0: O / N
            6'd4:    letter7 <= s_pad   ? 6'd43 : 6'd47; // PAD  char 1: K / O
            6'd6:    letter7 <= !s_aud  ? 6'd46 : s_32k ? 6'd19 : 6'd20; // AUD char 0: N / 3 / 4
            6'd7:    letter7 <= !s_aud  ? 6'd47 : s_32k ? 6'd18 : 6'd24; // AUD char 1: O / 2 / 8
            6'd8:    letter7 <= (s_vul == 3'd0) ? 6'd14 : {3'd0, s_vul}; // VU L bargraph (1..7) or '.'
            6'd9:    letter7 <= (s_vur == 3'd0) ? 6'd14 : {3'd0, s_vur}; // VU R bargraph (1..7) or '.'
            default: letter7 <= letter6;
        endcase
        dots9   <= dots8;
        dot_x4  <= dot_x3; dot_y4 <= dot_y3;
        dot_x5  <= dot_x4; dot_y5 <= dot_y4;
        dot_x6  <= dot_x5; dot_y6 <= dot_y5;
        dot_x7  <= dot_x6; dot_y7 <= dot_y6;
        dot_x8  <= dot_x7;
        dot_x9  <= dot_x8;
        kind_p[0] <= border3 ? 2'd3 : row_kind3;
        for (k = 0; k < 6; k = k + 1) kind_p[k + 1] <= kind_p[k];
        ink10   <= dots9[~dot_x9];
        in_pipe <= {in_pipe[9:4], in3};
    end

    reg [DELAY-12:0] ink_wait /* synthesis syn_srlstyle = "registers" */;
    reg [DELAY-12:0] in_wait  /* synthesis syn_srlstyle = "registers" */;
    reg [1:0]        kind_wait [0:DELAY-12] /* synthesis syn_srlstyle = "registers" */;
    integer m;
    always @(posedge clk) begin
        ink_wait     <= {ink_wait[DELAY-13:0], ink10};
        in_wait      <= {in_wait[DELAY-13:0], in_pipe[10]};
        kind_wait[0] <= kind_p[6];
        for (m = 0; m < DELAY - 12; m = m + 1) kind_wait[m + 1] <= kind_wait[m];
    end
    assign ink    = ink_wait[DELAY-12];
    assign framed = in_wait[DELAY-12];
    assign kind   = kind_wait[DELAY-12];
endmodule
