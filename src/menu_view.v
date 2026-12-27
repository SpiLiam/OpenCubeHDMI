// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
// Draws the 24 x 14 telemetry menu (768x448 at 1080p/1440p, 384x224 at 720p) with a 4-px outer border,
// GameCube header/selected row tags (`kind`: 0=body, 1=header, 2=selected, 3=border), and live OK/NO/48/32 tokens.
module menu_view #(
    parameter DELAY = 37                // `framed`, `ink` and `kind` answer this many clocks after x and y
) (
    input  wire        clk,
    input  wire        half,
    input  wire [11:0] h_active,
    input  wire [10:0] v_active,
    input  wire [11:0] x,
    input  wire [10:0] y,
    input  wire        open, asking,
    input  wire [3:0]  line,
    input  wire [1:0]  offered,
    input  wire        wide,
    input  wire [1:0]  edge_mode,
    input  wire [1:0]  scan_mode,
    input  wire [1:0]  mask_mode,
    input  wire        deint_ela,
    input  wire        tv_range,
    input  wire [1:0]  hdmi_mode,
    input  wire [2:0]  test_pat,
    input  wire [3:0]  seconds,
    input  wire        pal, fast, interlaced, shown,
    input  wire        pad_seen, aud_active, aud_32k,
    output wire        framed, ink,
    output wire [1:0]  kind             // 0: body, 1: header, 2: selected, 3: border
);
    reg [25:0] state0, state;
    reg [6:0]  stat0, stat;
    always @(posedge clk) begin
        state0 <= {open, asking, line, offered, wide, edge_mode, scan_mode, mask_mode, deint_ela, tv_range, hdmi_mode, test_pat, seconds};
        state  <= state0;
        stat0  <= {shown, pal, fast, interlaced, pad_seen, aud_active, aud_32k};
        stat   <= stat0;
    end
    wire       open_in    = state[25];
    wire       asking_in  = state[24];
    wire [3:0] line_in    = state[23:20];
    wire [1:0] offered_in = state[19:18];
    wire       wide_in    = state[17];
    wire [1:0] edge_in    = state[16:15];
    wire [1:0] scan_in    = state[14:13];
    wire [1:0] mask_in    = state[12:11];
    wire       deint_in   = state[10];
    wire       tv_in      = state[9];
    wire [1:0] hdmi_in    = state[8:7];
    wire [2:0] pat_in     = state[6:4];
    wire [3:0] seconds_in = state[3:0];
    wire       s_shown    = stat[6];
    wire [2:0] s_mode     = stat[5:3];
    wire       s_pad      = stat[2];
    wire       s_aud      = stat[1];
    wire       s_32k      = stat[0];

    // 1: local input regs; 2: centered box offset (768x448 or 384x224); 3: box coords & 4-px border.
    reg [11:0] x_mv, left;
    reg [10:0] y_mv, top;
    reg        half_mv /* synthesis syn_preserve = 1 */;
    reg signed [12:0] from_left;
    reg signed [11:0] from_top;
    reg [9:0]  bx;
    reg [8:0]  by;
    reg        in2, border2;
    always @(posedge clk) begin
        x_mv      <= x;
        y_mv      <= y;
        half_mv   <= half;
        left      <= {1'b0, h_active[11:1]} - (half ? 12'd192 : 12'd384);
        top       <= {1'b0, v_active[10:1]} - (half ? 11'd112 : 11'd224);
        from_left <= $signed({1'b0, x_mv}) - $signed({1'b0, left});
        from_top  <= $signed({1'b0, y_mv}) - $signed({1'b0, top});
        bx        <= half_mv ? {from_left[8:0], 1'b0} : from_left[9:0];
        by        <= half_mv ? {from_top[7:0], 1'b0}  : from_top[8:0];
        in2       <= open_in && !from_left[12] && !from_top[11]
                     && (half_mv ? (from_left[11:0] < 12'd384 && from_top[10:0] < 11'd224)
                                 : (from_left[11:0] < 12'd768 && from_top[10:0] < 11'd448));
        border2   <= (bx < 10'd4 || bx >= 10'd764 || by < 9'd4 || by >= 9'd444);
    end

    // 4: which text row & style tag
    reg [5:0] left_text, right_text;
    reg [1:0] row_kind3;
    reg [10:0] at3;
    reg [2:0]  dot_x3, dot_y3;
    reg        in3, border3;
    wire [3:0] row_idx = by[8:5];
    always @(posedge clk) begin
        left_text  <= {1'b0, asking_in, row_idx};
        right_text <= {1'b0, asking_in, row_idx};
        row_kind3  <= (row_idx == 4'd0) ? 2'd1 : 2'd0;
        if (!asking_in) case (row_idx)
            4'd1:  right_text <= !s_shown ? 6'd35 : (6'd32 + {3'd0, s_mode});
            4'd2:  begin right_text <= 6'd40 + {4'd0, offered_in}; if (line_in == 4'd0) row_kind3 <= 2'd2; end
            4'd3:  begin right_text <= 6'd43 + {5'd0, wide_in};    if (line_in == 4'd1) row_kind3 <= 2'd2; end
            4'd4:  begin right_text <= 6'd45 + {4'd0, edge_in};    if (line_in == 4'd2) row_kind3 <= 2'd2; end
            4'd5:  begin right_text <= 6'd48 + {4'd0, scan_in};    if (line_in == 4'd3) row_kind3 <= 2'd2; end
            4'd6:  begin right_text <= 6'd52 + {4'd0, mask_in};    if (line_in == 4'd4) row_kind3 <= 2'd2; end
            4'd7:  begin right_text <= 6'd56 + {5'd0, deint_in};   if (line_in == 4'd5) row_kind3 <= 2'd2; end
            4'd8:  begin right_text <= 6'd58 + {5'd0, tv_in};      if (line_in == 4'd6) row_kind3 <= 2'd2; end
            4'd9:  begin right_text <= 6'd60 + {4'd0, hdmi_in};    if (line_in == 4'd7) row_kind3 <= 2'd2; end
            4'd10: begin right_text <= 6'd26 + {3'd0, pat_in};     if (line_in == 4'd8) row_kind3 <= 2'd2; end
            4'd11: if (line_in == 4'd9) row_kind3 <= 2'd2;
            default: ;
        endcase
        at3     <= {2'b00, row_idx, bx[9:5]};
        dot_x3  <= bx[4:2];
        dot_y3  <= by[4:2];
        in3     <= in2;
        border3 <= bx < 10'd4 || bx >= 10'd764 || by < 9'd4 || by >= 9'd444;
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
    // ASCII codes minus 32: 'O'=47, 'K'=43, 'N'=46, '3'=19, '2'=18, '4'=20, '8'=24
    // Tokens: '!'=1, '"'=2 (LOCK), '#'=3, '$'=4 (PAD), '&'=6, '\''=7 (AUD), '^'=62, '_'=63 (seconds)
    always @(posedge clk) begin
        at4     <= {at3[4:0] >= 5'd14 ? right_text : left_text, at3[4:0]};
        letter6 <= letter5;
        case (letter6)
            6'd62:   letter7 <= {5'd8, seconds_in >= 4'd10};
            6'd63:   letter7 <= 6'd16 + {2'd0, seconds_in >= 4'd10 ? seconds_in - 4'd10 : seconds_in};
            6'd1:    letter7 <= s_shown ? 6'd47 : 6'd46; // LOCK char 0: O / N
            6'd2:    letter7 <= s_shown ? 6'd43 : 6'd47; // LOCK char 1: K / O
            6'd3:    letter7 <= s_pad   ? 6'd47 : 6'd46; // PAD  char 0: O / N
            6'd4:    letter7 <= s_pad   ? 6'd43 : 6'd47; // PAD  char 1: K / O
            6'd6:    letter7 <= !s_aud  ? 6'd46 : s_32k ? 6'd19 : 6'd20; // AUD char 0: N / 3 / 4
            6'd7:    letter7 <= !s_aud  ? 6'd47 : s_32k ? 6'd18 : 6'd24; // AUD char 1: O / 2 / 8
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
