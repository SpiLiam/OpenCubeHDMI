// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
// Reads the GameCube digital port, in the console's own 54 MHz clock.
//
// Each picture point is two bytes: brightness when `csel` changes, then color (blue-ish while csel is 0, red-ish while
// it is 1). A brightness of 0 means blanking, and the second byte then holds flags: bit 4 and bit 5 are the horizontal
// and vertical syncs, 0 when active; bit 0 is 1 in progressive modes. Format as documented by the GCVideo project.
//
// Only 480p for now: 858 points by 525 lines. The 720x480 points that count are found from the syncs, not from the
// blanking, because games blank more or less of the picture.
module cube_port (
    input  wire        clk54,
    input  wire [7:0]  data,
    input  wire        csel,
    output reg         write,
    output reg  [4:0]  write_row,       // the row, modulo 32
    output reg  [9:0]  write_column,
    output reg  [15:0] write_point,     // brightness, color
    output reg         started          // changes once a good picture, when its first two rows are in
);
    localparam FIRST_POINT = 122, FIRST_LINE = 36;  // the first line also stands below, in 10 bits
    initial started = 0;

    reg [7:0] d0, d1;
    reg       s0, s1;
    always @(posedge clk54) begin d0 <= data; s0 <= csel; s1 <= s0; end

    // ------------------------------------------------------------ bytes to points
    reg [7:0] y_held, c_held;
    reg [2:0] gap;
    reg       point, point_blue, point_fast;
    reg [7:0] point_y, point_c;
    always @(posedge clk54) begin
        point <= 1'b0;
        if (s0 != s1) begin             // d0 is a brightness: the point before it is complete
            point      <= 1'b1;
            point_y    <= y_held;
            point_c    <= c_held;
            point_blue <= !s1;
            point_fast <= gap == 3'd1;  // two bytes a point: 480p; four in 480i
            y_held     <= d0;
            gap        <= 3'd0;
        end else begin
            if (gap == 3'd0) c_held <= d0;
            if (gap != 3'd7) gap <= gap + 3'd1;
        end
    end

    // ------------------------------------------------------------ where we are
    reg [9:0] h, line;
    reg       hs, vs, progressive, seen_vs, regular, good;
    wire      blank   = point_y == 8'd0;
    wire      hs_now  = blank ? !point_c[4] : hs;
    wire      vs_now  = blank ? !point_c[5] : vs;
    wire      hs_rise = hs_now && !hs;
    always @(posedge clk54) if (point) begin
        hs <= hs_now;
        vs <= vs_now;
        if (blank) progressive <= point_c[0];
        h  <= hs_rise ? 10'd0 : h != 10'd1023 ? h + 10'd1 : h;   // of the point just before, until the next one
        if (!vs_now) seen_vs <= 1'b0;
        if (!point_fast) regular <= 1'b0;
        if (hs_rise) begin
            if (h != 10'd857) regular <= 1'b0;
            if (vs_now && !seen_vs) begin
                seen_vs <= 1'b1;
                line    <= 10'd0;
                good    <= regular && progressive && line == 10'd524;
                regular <= 1'b1;
            end else if (line != 10'd1023)
                line <= line + 10'd1;
        end
    end

    // ------------------------------------------------------------ the rows that count
    // Two points share one blue and one red: a row starts on a blue one.
    reg [9:0] column;
    reg       in_row, row_counts;
    reg [9:0] row;
    wire      begins = h == FIRST_POINT - 1 || h == FIRST_POINT;
    always @(posedge clk54) begin
        write      <= 1'b0;
        row        <= line - 10'd36;
        row_counts <= line >= FIRST_LINE && line < FIRST_LINE + 480;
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
