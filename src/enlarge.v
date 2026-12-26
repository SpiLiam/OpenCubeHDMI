// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
// 720 points by 576, 480, 288 or 240 rows to 1440x1080, in the middle of a 1920x1080 picture.
//
// Width: every point twice. Height, for 480 rows: 9 lines out of 4 rows. A line that falls inside one row is that row;
// one that lies across two is their mix, by the share of each (3 lines of 9). `smooth` mixes on every line instead, by
// distance, for smoother edges. A field has every other row: it is always mixed by distance, and the lower field is
// placed half a row lower, so that still pictures stand still.
//
// The rows come in a little faster than they leave: 25 rows of lead at the bottom at most, so 32 rows of memory are
// enough and the picture is late by less than 1 ms.
module enlarge #(
    parameter PICTURE_DELAY = 4         // rgb answers this many clocks after x and y
) (
    input  wire        clk54,           // from cube_port
    input  wire        write,
    input  wire [4:0]  write_row,
    input  wire [9:0]  write_column,
    input  wire [15:0] write_point,

    input  wire        clk,
    input  wire        shown,           // 0: no usable picture, plain dark blue
    input  wire        smooth,
    input  wire        pal, fast, interlaced, lower,    // of the picture that comes in: see cube_port
    input  wire [10:0] v_total,
    input  wire [11:0] x,
    input  wire [10:0] y,
    output reg  [23:0] rgb
);
    localparam LEFT = 240, WIDTH = 1440;
    localparam FETCH = LEFT + PICTURE_DELAY - 19;   // 19 clocks from there to rgb

    // ------------------------------------------------------------ memory: even rows, odd rows
    reg [15:0] even [0:16383];
    reg [15:0] odd  [0:16383];
    reg        write1;
    reg [14:0] write_at;                // {row, column} with the lowest bit of the row first
    reg [15:0] write_data;
    always @(posedge clk54) begin
        write1     <= write;
        write_at   <= {write_row[0], write_row[4:1], write_column};
        write_data <= write_point;
        if (write1 && !write_at[14]) even[write_at[13:0]] <= write_data;
        if (write1 &&  write_at[14]) odd [write_at[13:0]] <= write_data;
    end

    // ------------------------------------------------------------ which rows, once a line
    // Places are counted in rows / 180, from the middle of row 0. A line is 4 x size of them: size is 1/24 of the rows.
    // Row -1 and the row after the last one do not exist: they get no weight.
    reg [9:0]  upper;                   // the upper of the two rows, from -1
    reg [7:0]  place;                   // how far below it
    reg [8:0]  next_place;
    reg [4:0]  size;
    reg [8:0]  first_place;
    reg [9:0]  last_row;
    reg [4:0]  weight;                  // of the lower row, in 16ths
    reg [4:0]  even_row, odd_row;
    reg        turn, next_first, swap, above_all, below_all, sharp;
    reg [3:0]  now0, now, held;         // what comes in, what is being shown
    wire       field = held[1];
    reg signed [9:0]  across;
    reg signed [20:0] by_share, by_distance, share_sharp, share_smooth;
    reg [9:0]  share_size;
    always @(posedge clk) begin
        now0 <= {pal, fast, interlaced, lower};
        now  <= now0;
        if (y == 11'd1100) held <= now;
        case (held[3:2])
            2'b00: begin size <= 5'd10; share_size <= 10'd410; last_row <= 10'd239; end
            2'b01: begin size <= 5'd20; share_size <= 10'd205; last_row <= 10'd479; end
            2'b10: begin size <= 5'd12; share_size <= 10'd341; last_row <= 10'd287; end
            2'b11: begin size <= 5'd24; share_size <= 10'd171; last_row <= 10'd575; end
        endcase
        first_place <= 9'd180 + {3'd0, size, 1'b0} - (!field ? 9'd90 : held[0] ? 9'd135 : 9'd45);
        sharp       <= !field && !smooth;

        turn       <= x == LEFT + WIDTH + 40;
        next_first <= y == v_total - 11'd1;
        next_place <= {1'b0, place} + {2'd0, size, 2'b00};
        if (turn) begin
            if (next_first) begin
                upper <= 10'd1023;
                place <= first_place[7:0];
            end else if (next_place >= 9'd180) begin
                upper <= upper + 10'd1;
                place <= next_place - 9'd180;
            end else
                place <= next_place[7:0];
        end
        // the lower row's share of a line as high as 4 x size, or by distance
        across       <= $signed({2'b00, place}) + $signed({4'd0, size, 1'b0}) - 10'sd90;
        by_share     <= across * $signed({1'b0, share_size});
        by_distance  <= $signed({1'b0, place}) * 8'sd91;
        share_sharp  <= by_share + 21'sd512;
        share_smooth <= by_distance + 21'sd512;
        above_all    <= upper == 10'd1023;
        below_all    <= upper == last_row;
        weight       <= above_all ? 5'd16 : below_all ? 5'd0 : !sharp ? share_smooth[14:10]
                      : share_sharp[20] ? 5'd0 : |share_sharp[19:14] ? 5'd16 : share_sharp[14:10];
        swap         <= upper[0];
        even_row     <= upper[0] ? upper[4:0] + 5'd1 : upper[4:0];
        odd_row      <= upper[0] ? upper[4:0] : upper[4:0] + 5'd1;
    end

    // ------------------------------------------------------------ read two rows, mix them
    // Every column lasts two clocks. After the last one come two more of the same colors.
    reg [9:0]  column;
    reg        half;
    reg [15:0] even1, odd1, even2, odd2, a3, b3, a4, a5;
    reg signed [8:0]  dy4, dc4;
    reg signed [14:0] py5, pc5;
    reg [7:0]  y6, c6;
    reg [5:0]  halves;
    wire signed [5:0]  share = {1'b0, weight};
    wire signed [14:0] ysum = $signed({3'b000, a5[15:8], 4'd8}) + py5;
    wire signed [14:0] csum = $signed({3'b000, a5[7:0],  4'd8}) + pc5;
    always @(posedge clk) begin
        if (x == FETCH) begin column <= 0; half <= 0; end
        else begin
            half <= !half;
            if (half) column <= column == 10'd719 ? 10'd718 : column + 10'd1;
        end
        even1 <= even[{even_row[4:1], column}];
        odd1  <= odd [{odd_row[4:1],  column}];
        even2 <= even1; odd2 <= odd1;
        a3    <= swap ? odd2 : even2;
        b3    <= swap ? even2 : odd2;
        dy4   <= {1'b0, b3[15:8]} - {1'b0, a3[15:8]};
        dc4   <= {1'b0, b3[7:0]}  - {1'b0, a3[7:0]};
        a4    <= a3;
        py5   <= dy4 * share;
        pc5   <= dc4 * share;
        a5    <= a4;
        y6    <= ysum[11:4];
        c6    <= csum[11:4];
        halves <= {halves[4:0], half};
    end

    // ------------------------------------------------------------ a blue and a red for every column
    // Blue comes with even columns, red with odd ones; the missing one is the mean of its neighbours.
    reg [7:0] y_1, y_2, y_3, c_0, c_1, c_2, c_3;
    reg [6:0] odd_column;
    reg [7:0] y7, cb7, cr7;
    reg       odd_out;
    wire [8:0] blue_mean = c_0 + c_2 + 9'd1;
    wire [8:0] red_mean  = c_1 + c_3 + 9'd1;
    always @(posedge clk) begin
        odd_column <= {odd_column[5:0], column[0]};
        if (halves[5]) begin
            y_3 <= y6; y_2 <= y_3; y_1 <= y_2;
            c_3 <= c6; c_2 <= c_3; c_1 <= c_2; c_0 <= c_1;
            odd_out <= odd_column[5];
        end
        y7  <= y_1;
        cb7 <= odd_out ? blue_mean[8:1] : c_1;
        cr7 <= odd_out ? red_mean[8:1]  : c_2;
    end

    // ------------------------------------------------------------ to red, green, blue (BT.601, 16-235 to 0-255)
    reg signed [8:0]  y8, cb8, cr8;
    reg signed [19:0] yy9, rr9, gr9, gb9, bb9, yy10, rr10, g10, bb10, r11, g11, b11;
    function [7:0] clip(input signed [19:0] v);
        clip = v[19] ? 8'd0 : |v[18:16] ? 8'd255 : v[15:8];
    endfunction
    reg [2:0] framed;
    always @(posedge clk) begin
        y8   <= {1'b0, y7} - 9'd16;
        cb8  <= {1'b0, cb7} - 9'd128;
        cr8  <= {1'b0, cr7} - 9'd128;
        yy9  <= y8  * 10'sd298;
        rr9  <= cr8 * 10'sd409;
        gr9  <= cr8 * 10'sd208;
        gb9  <= cb8 * 10'sd100;
        bb9  <= cb8 * 11'sd516;
        yy10 <= yy9 + 20'sd128;
        rr10 <= rr9;
        g10  <= gr9 + gb9;
        bb10 <= bb9;
        r11  <= yy10 + rr10;
        g11  <= yy10 - g10;
        b11  <= yy10 + bb10;
        framed <= {framed[1:0], x >= LEFT && x < LEFT + WIDTH};
        rgb  <= !shown ? 24'h101030 : !framed[2] ? 24'h000000 : {clip(r11), clip(g11), clip(b11)};
    end
endmodule
