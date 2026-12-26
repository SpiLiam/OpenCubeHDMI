// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
// From the wires of the console to the three HDMI words. The two clocks must come from the same source, clk being
// 250/91 of clk54: 2200x1125 points then last exactly as long as the console's picture.
module cube (
    input  wire       clk54,
    input  wire [7:0] data,
    input  wire       csel,
    input  wire       bit_clock, side, bit_in,
    input  wire       clk,
    input  wire       reset,
    input  wire       sound_on,
    input  wire       smooth,
    output wire [9:0] tmds0, tmds1, tmds2,
    output reg        shown
);
    wire        write, started, interlaced, lower;
    wire [4:0]  write_row;
    wire [9:0]  write_column;
    wire [15:0] write_point;
    cube_port port (clk54, data, csel, write, write_row, write_column, write_point, started,
                    interlaced, lower);

    wire [11:0] x;
    wire [10:0] y;
    wire [23:0] rgb;
    enlarge #(.PICTURE_DELAY(4)) enlarge (clk54, write, write_row, write_column, write_point,
                                          clk, shown, smooth, interlaced, lower, x, y, rgb);

    // Our line 0 starts one line after the first two rows are in. Once set, both pictures keep in step by themselves:
    // moving again means that the console changed something. The lower field comes half a line later: it does not count.
    reg [2:0] arrive;
    reg [1:0] lower_in;
    reg       arrived, near, restart, seen;
    always @(posedge clk) begin
        arrive  <= {arrive[1:0], started};
        arrived <= arrive[2] != arrive[1];
        near    <= (y == 11'd1124 && x < 12'd32) || (y == 11'd1123 && x >= 12'd2168);
        lower_in <= {lower_in[0], lower};
        restart <= arrived && !near && !lower_in[1];
        if (reset) begin
            seen <= 1'b0; shown <= 1'b0;
        end else if (arrived)
            seen <= 1'b1;
        else if (y == 11'd1100 && x == 12'd0) begin
            shown <= seen;
            seen  <= 1'b0;
        end
    end

    wire        strobe;
    wire [15:0] left, right;
    wire [19:0] cts;
    cube_sound sound (clk, bit_clock, side, bit_in, strobe, left, right, cts);
    hdmi_tx #(.PICTURE_DELAY(4)) tx (clk, reset, restart, sound_on, x, y, rgb, cts, strobe, left, right, tmds0, tmds1, tmds2);
endmodule
