// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
`timescale 1ns/1ps
// Writes what goes on the wire, one line a clock, for check.py.
`ifdef SHORT
`define LENGTH 9000
`else
`define LENGTH (2 * 2200 * 1125 + 5000)
`endif
module bench;
    reg clk = 0, reset = 1;
    always #3.368 clk = !clk;
    wire [11:0] x; wire [10:0] y; wire [23:0] rgb; wire strobe; wire [15:0] l, r;
    wire [9:0] t0, t1, t2;
    pattern pattern (clk, reset, x, y, rgb, strobe, l, r);
    hdmi_tx tx (clk, reset, 12'd2200, 11'd1125, 5'd0, 1'b0, 1'b0, 1'b1, x, y, rgb, 20'd148750, strobe, l, r, t0, t1, t2);
    integer f, s, n;
    initial begin
        f = $fopen("wire.txt"); s = $fopen("sound.txt");
        repeat (10) @(posedge clk);
        reset = 0;
        for (n = 0; n < `LENGTH; n = n + 1) begin
            @(negedge clk);
            $fwrite(f, "%h%h%h\n", t2, t1, t0);
            if (strobe) $fwrite(s, "%h %h\n", l, r);
        end
        $finish;
    end
endmodule
