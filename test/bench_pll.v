// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
`timescale 1ps/1fs
// The maker's model of the clock block with our settings.
module bench_pll;
    reg clk_50m = 0;
    always #10000 clk_50m = !clk_50m;
    wire clk, clk_x5, locked;
    GSR GSR (.GSRI(1'b1));
    pll dut (clk_50m, clk, clk_x5, locked);
    realtime a, b, slow, fast;
    initial begin
        wait (locked === 1'b1); #1000000;
        @(posedge clk) a = $realtime; repeat (1000) @(posedge clk); b = $realtime; slow = 1e9 / (b - a);
        @(posedge clk_x5) a = $realtime; repeat (1000) @(posedge clk_x5); b = $realtime; fast = 1e9 / (b - a);
        $display("%0s  clocks %0.2f and %0.2f MHz", slow > 148.6 && slow < 148.9 && fast > 743 && fast < 744.5 ? "ok " : "BAD", slow, fast);
        $finish;
    end
    initial begin #400000000 $display("BAD no lock"); $finish; end
endmodule
