// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
// Reads the GameCube digital port, in the console's own 54 MHz clock.
//
// Each picture point is a brightness when `csel` changes, then a color (blue-ish while csel is 0, red-ish while it is 1):
// two bytes in 480p, four in 480i, where the color is the third. A brightness of 0 means blanking, and the color then
// holds flags: bit 4 and bit 5 are the horizontal and vertical syncs, 0 when active; bit 0 is 1 in 480p. Format as
// documented by the GCVideo project.
//
// Two modes, which last equally long: 480p, 858 points by 525 lines, and the fields of 480i, 858 points by 262 1/2
// lines. The 720x480 or 720x240 points that count are found from the syncs, not from the blanking, because games blank
// more or less of the picture.
module cube_port (
    input  wire        clk54,
    input  wire [7:0]  data,
    input  wire        csel,
    output reg         write,
    output reg  [4:0]  write_row,       // the row, modulo 32
    output reg  [9:0]  write_column,
    output reg  [15:0] write_point,     // brightness, color
    output reg         started,         // changes once a good picture or field, when its first two rows are in
    output reg         interlaced,      // these two are set 18 lines before
    output reg         lower            // the field whose rows lie half a row lower
);
    initial started = 0;

    reg [7:0] d0;
    reg       s0, s1;
    always @(posedge clk54) begin d0 <= data; s0 <= csel; s1 <= s0; end

    // ------------------------------------------------------------ bytes to points
    reg [7:0] y_held, c_held;
    reg [2:0] gap;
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
    reg       hs, vs, progressive, seen_vs, regular, good, below;
    wire      blank   = point_y == 8'd0;
    wire      hs_now  = blank ? !point_c[4] : hs;
    wire      vs_now  = blank ? !point_c[5] : vs;
    wire      hs_rise = hs_now && !hs;
    // A field whose vertical sync starts in the middle of a line lies half a row lower.
    wire      middle    = !hs_rise && h >= 10'd214 && h < 10'd643;
    wire      below_now = vs_now && !vs ? middle : below;
    always @(posedge clk54) begin
        last_line <= progressive ? 10'd524 : lower ? 10'd261 : 10'd262;
        if (point) begin
            hs    <= hs_now;
            vs    <= vs_now;
            below <= below_now;
            if (blank) progressive <= point_c[0];
            h     <= hs_rise ? 10'd0 : h != 10'd1023 ? h + 10'd1 : h;   // of the point just before, until the next one
            if (!vs_now) seen_vs <= 1'b0;
            if (progressive ? !point_fast : !point_slow) regular <= 1'b0;
            if (hs_rise) begin
                if (h != 10'd857) regular <= 1'b0;
                if (vs_now && !seen_vs) begin
                    seen_vs    <= 1'b1;
                    line       <= 10'd0;
                    good       <= regular && line == last_line && interlaced == !progressive;
                    regular    <= 1'b1;
                    interlaced <= !progressive;
                    lower      <= !progressive && below_now;
                end else if (line != 10'd1023)
                    line <= line + 10'd1;
            end
        end
    end

    // ------------------------------------------------------------ the rows that count
    // Two points share one blue and one red: a row starts on a blue one.
    reg [9:0] column, row;
    reg       in_row, row_counts, begins;
    always @(posedge clk54) begin
        write      <= 1'b0;
        begins     <= interlaced ? h == 10'd117 || h == 10'd118 : h == 10'd120 || h == 10'd121;  // the point before
        row        <= line - (interlaced ? 10'd18 : 10'd36);
        row_counts <= interlaced ? line >= 10'd18 && line < 10'd258 : line >= 10'd36 && line < 10'd516;
        if (point) begin
            if (hs_rise) in_row <= 1'b0;
            else if (!in_row && begins && point_blue && row_counts) begin
                in_row <= 1'b1; column <= 10'd1;
            end else if (in_row) begin
                column <= column + 10'd1;
                if (column == 10'd719) in_row <= 1'b0;
            end
            write        <= row_counts && !hs_rise && (in_row || (begins && point_blue));
            write_column <= in_row ? column : 10'd0;
            write_row    <= row[4:0];
            write_point  <= blank ? 16'h1080 : {point_y, point_c};
        end
        if (write && good && row == 10'd1 && write_column == 10'd719) started <= !started;
    end
endmodule
