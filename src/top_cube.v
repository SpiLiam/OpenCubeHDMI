// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
// The whole chip: console on one side, screen on the other. The pins of the console side are not chosen yet, so this
// only serves to measure speed and room.
module top_cube (
    input  wire       clk54,
    input  wire [7:0] data,
    input  wire       csel, bit_clock, side, bit_in,
    input  wire       smooth, silent,
    output wire       led,
    output wire [2:0] tmds_p,
    output wire       tmds_clk_p
);
    wire clk, clk_x5, locked;
    pll_cube pll (clk54, clk, clk_x5, locked);
    reg [7:0] wait_lock = 0;
    reg       reset = 1;
    always @(posedge clk or negedge locked)
        if (!locked) begin wait_lock <= 0; reset <= 1; end
        else begin
            if (!(&wait_lock)) wait_lock <= wait_lock + 8'd1;
            reset <= !(&wait_lock);
        end
    reg [1:0] smooth_in, silent_in;
    always @(posedge clk) begin smooth_in <= {smooth_in[0], smooth}; silent_in <= {silent_in[0], silent}; end

    wire [9:0] word [0:2];
    cube cube (clk54, data, csel, bit_clock, side, bit_in, clk, reset, !silent_in[1], smooth_in[1],
               word[0], word[1], word[2], led);
    wire [2:0] tmds_n;
    wire       tmds_clk_n;
    genvar i;
    generate
        for (i = 0; i < 3; i = i + 1) begin : lane
            pair pair (clk, clk_x5, reset, word[i], tmds_p[i], tmds_n[i]);
        end
    endgenerate
    pair pair_clk (clk, clk_x5, reset, 10'b0000011111, tmds_clk_p, tmds_clk_n);
endmodule
