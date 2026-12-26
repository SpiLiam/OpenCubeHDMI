// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
`timescale 1ps/1fs
// The maker's model of the two chained clock blocks: 54 MHz x 250 / 91, and five times that.
module bench_pll_cube;
    reg clk54 = 0;
    always #9259.259 clk54 = !clk54;
    wire clk, clk_x5, locked;
    GSR GSR (.GSRI(1'b1));
    pll_cube dut (clk54, clk, clk_x5, locked);
    realtime a, b, slow, fast;
    initial begin
        wait (locked === 1'b1); #1000000;
        @(posedge clk) a = $realtime; repeat (1000) @(posedge clk); b = $realtime; slow = 1e9 / (b - a);
        @(posedge clk_x5) a = $realtime; repeat (1000) @(posedge clk_x5); b = $realtime; fast = 1e9 / (b - a);
        $display("%0s  console clocks %0.2f and %0.2f MHz", slow > 148.2 && slow < 148.5 && fast > 741 && fast < 742.6 ? "ok " : "BAD", slow, fast);
        $finish;
    end
    initial begin #900000000 $display("BAD no lock"); $finish; end
endmodule
