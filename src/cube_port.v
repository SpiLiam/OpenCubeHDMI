// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
// Reads the GameCube digital port, in the console's own 54 MHz clock.
//
// Each picture point is a brightness when `csel` changes, then a color (blue-ish while csel is 0, red-ish while it is
// 1): two bytes in 480p and 576p, four in the other modes, where the color is the third. A brightness of 0 means
// blanking, and the color then holds flags: bit 4 and bit 5 are the horizontal and vertical syncs, 0 when active; bit 0
// is 1 with two bytes a point. Format as documented by the GCVideo project.
//
//   858 points a line:  480p 525 lines    480i 262 1/2 lines a field    240p 263 lines
//   864 points a line:  576p 625 lines    576i 312 1/2 lines a field    288p 312 lines
// The 720 points and the rows that count are found from the syncs, not from the blanking, because games blank more or
// less of the picture. Their places come from the timing tables of libogc2.
module cube_port #(
    parameter NEG_EDGE = 1              // the console changes its wires around the rising edge of its clock (GCVideo
                                        // takes them on the falling one, stable 5 ns before and 7 ns after): 0 for tests only
) (
    input  wire        clk54,
    input  wire [7:0]  data,
    input  wire        csel,
    output reg         write,
    output reg  [5:0]  write_row,       // the row, modulo 40 (matches 40-row line_buf)
    output reg  [9:0]  write_column,
    output reg  [15:0] write_point,     // brightness, color
    output reg         write_first,     // the point is in the first row of its picture or field,
    output reg         write_last,      // or in the last one
    output reg         started,         // changes once a good picture or field, when row 7 is in. Not earlier: pre_filter
                                        // answers one row later, and the place of the picture must not depend on it
    output reg         pal,             // these four are set 18 lines before: 576 or 288 rows, not 480 or 240
    output reg         fast,            // 576 or 480 rows at once
    output reg         interlaced,
    output reg         lower,           // the field whose rows lie half a row lower
    output reg         mode_tog,        // toggles atomically whenever mode flags update
    output reg         short_240p       // 1 for 262-line NTSC 240p (GBI/Swiss 60.054 Hz)
);
    initial begin started = 0; mode_tog = 0; short_240p = 0; end

    reg [7:0] d0;
    reg       s0;
    reg       s1;
    generate
        if (NEG_EDGE) begin : g_neg
            reg [7:0] data_in /* synthesis syn_useioff = 1 */;
            reg       csel_in /* synthesis syn_useioff = 1 */;
            always @(negedge clk54) begin data_in <= data; csel_in <= csel; end
            always @(posedge clk54) begin d0 <= data_in; s0 <= csel_in; end
        end else begin : g_pos
            always @(posedge clk54) begin d0 <= data; s0 <= csel; end
        end
    endgenerate
    always @(posedge clk54) s1 <= s0;

    // ------------------------------------------------------------ bytes to points
    reg [7:0] y_held /* synthesis syn_srlstyle = "registers" */;
    reg [7:0] c_held /* synthesis syn_srlstyle = "registers" */;
    reg [2:0] gap    /* synthesis syn_srlstyle = "registers" */;
    reg       point, point_blue, point_fast, point_slow;
    reg [7:0] point_y, point_c;
    always @(posedge clk54) begin
        point <= 1'b0;
        if (s0 != s1) begin             // d0 is a brightness: the point before it is complete
            point      <= 1'b1;
            point_y    <= y_held;
            point_c    <= c_held;
            point_blue <= !s1;
            point_fast <= gap == 3'd1;
            point_slow <= gap == 3'd3;
            y_held     <= d0;
            gap        <= 3'd0;
        end else begin
            if (gap <= 3'd1) c_held <= d0;
            if (gap != 3'd7) gap <= gap + 3'd1;
        end
    end

    // ------------------------------------------------------------ where we are
    reg [9:0] h, line, last_line;
    reg       hs, vs, progressive, seen_vs, regular, good;
    reg       middle, middle_field;     // the vertical sync starts in the middle of a line: every other time when interlaced
    wire      blank      = point_y == 8'd0;
    wire      hs_now     = blank ? !point_c[4] : hs;
    wire      vs_now     = blank ? !point_c[5] : vs;
    wire      hs_rise    = hs_now && !hs;
    wire      middle_now = vs_now && !vs ? !hs_rise && h >= 10'd214 && h < 10'd646 : middle;
    wire      long_line  = h == 10'd863;
    wire      weave      = !progressive && middle_now != middle_field;
    // Accept 262/263-line NTSC 240p (GBI/Swiss + standard) and 312/313-line PAL 288p regardless of middle_field.
    wire      line_ok    = (line == last_line) || (!progressive && !weave && ((!long_line && (line == 10'd261 || line == 10'd262)) || (long_line && (line == 10'd311 || line == 10'd312))));
    wire      good_next  = regular && line_ok && interlaced == weave && fast == progressive && pal == long_line;
    always @(posedge clk54) begin
        last_line <= fast ? (pal ? 10'd624 : 10'd524) : (pal ? 10'd312 : 10'd262) - {9'd0, middle_field};
        if (point) begin
            hs     <= hs_now;
            vs     <= vs_now;
            middle <= middle_now;
            if (blank) progressive <= point_c[0];
            h      <= hs_rise ? 10'd0 : h != 10'd1023 ? h + 10'd1 : h;  // of the point just before, until the next one
            if (!vs_now) seen_vs <= 1'b0;
            if (progressive ? !point_fast : !point_slow) regular <= 1'b0;
            if (hs_rise) begin
                if (pal ? !long_line : h != 10'd857) regular <= 1'b0;
                if (vs_now && !seen_vs) begin
                    seen_vs      <= 1'b1;
                    line         <= 10'd0;
                    good         <= good_next;
                    regular      <= 1'b1;
                    pal          <= long_line;
                    fast         <= progressive;
                    interlaced   <= weave;
                    middle_field <= middle_now;
                    lower        <= weave && middle_now != long_line;
                    short_240p   <= !long_line && !progressive && !weave && (line == 10'd261);
                    if (good_next) mode_tog <= !mode_tog;
                end else if (line != 10'd1023)
                    line <= line + 10'd1;
            end
        end
    end

    // ------------------------------------------------------------ the rows that count
    // Two points share one blue and one red: a row starts on a blue one.
    reg [9:0] column, row, first_point, first_row, last_row;
    reg [5:0] wr_row40;
    reg       in_row, row_counts, begins;
    always @(posedge clk54) begin
        write       <= 1'b0;
        first_point <= pal ? 10'd132 : fast ? 10'd122 : 10'd119;
        first_row   <= pal ? (fast ? 10'd44 : 10'd22 - {9'd0, middle_field}) : fast ? 10'd36 : 10'd18;
        begins      <= h == first_point - 10'd1 || h == first_point - 10'd2;     // h is still that of the point before
        last_row    <= pal ? (fast ? 10'd575 : 10'd287) : fast ? 10'd479 : 10'd239;
        row         <= line - first_row;
        row_counts  <= row <= last_row;
        if (point) begin
            if (hs_rise) begin
                in_row <= 1'b0;
                if (row_counts)
                    wr_row40 <= (row == 10'd0) ? 6'd1 : (wr_row40 == 6'd39) ? 6'd0 : (wr_row40 + 6'd1);
            end else if (!in_row && begins && point_blue && row_counts) begin
                in_row <= 1'b1; column <= 10'd1;
                if (row == 10'd0) wr_row40 <= 6'd0;
            end else if (in_row) begin
                column <= column + 10'd1;
                if (column == 10'd719) in_row <= 1'b0;
            end
            write        <= good && row_counts && !hs_rise && (in_row || (begins && point_blue));
            write_column <= in_row ? column : 10'd0;
            write_row    <= (row == 10'd0) ? 6'd0 : wr_row40;
            write_first  <= row == 10'd0;
            write_last   <= row == last_row;
            write_point  <= blank ? 16'h1080 : {point_y, point_c};
        end
        if (write && good && row == 10'd7 && write_column == 10'd719) started <= !started;
    end
endmodule
