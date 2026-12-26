// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
// 720x480 to 1440x1080, in the middle of a 1920x1080 picture.
//
// Width: every point twice. Height: 9 lines out of 4 rows. A line that falls inside one row is that row; one that lies
// across two is their mix, by the share of each (3 lines of 9). `smooth` mixes on every line instead, for smoother edges.
//
// The rows come in a little faster than they leave: 24 rows of lead at the bottom, so 32 rows of memory are enough and
// the picture is late by less than 1 ms.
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
    input  wire [11:0] x,
    input  wire [10:0] y,
    output reg  [23:0] rgb
);
    localparam LEFT = 240, WIDTH = 1440, H_TOTAL = 2200, V_TOTAL = 1125;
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
    reg [3:0] phase;                    // line, modulo 9
    reg [4:0] upper;                    // the upper of the two rows; row -1 and row 480 get no weight
    reg [4:0] weight;                   // of the lower row, in 16ths
    reg [4:0] even_row, odd_row;
    reg       turn, next_first, up, swap;
    always @(posedge clk) begin
        turn       <= x == LEFT + WIDTH + 40;
        next_first <= y == V_TOTAL - 1;
        up         <= phase == 0 || phase == 2 || phase == 5 || phase == 7;
        if (turn) begin
            phase <= next_first || phase == 4'd8 ? 4'd0 : phase + 4'd1;
            upper <= next_first ? 5'd31 : upper + {4'd0, up};
        end
        case (phase)
            4'd0:    weight <= smooth && upper != 5'd31 ? 5'd12 : 5'd16;
            4'd1:    weight <= smooth ? 5'd3  : 5'd0;
            4'd2:    weight <= smooth ? 5'd10 : 5'd12;
            4'd3:    weight <= smooth ? 5'd1  : 5'd0;
            4'd4:    weight <= 5'd8;
            4'd5:    weight <= smooth ? 5'd15 : 5'd16;
            4'd6:    weight <= smooth ? 5'd6  : 5'd4;
            4'd7:    weight <= smooth ? 5'd13 : 5'd16;
            default: weight <= smooth && y != 11'd1079 ? 5'd4 : 5'd0;
        endcase
        swap     <= upper[0];
        even_row <= upper[0] ? upper + 5'd1 : upper;
        odd_row  <= upper[0] ? upper : upper + 5'd1;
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
