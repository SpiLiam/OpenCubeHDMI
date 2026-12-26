// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
`timescale 1ps/1fs
// Tests the dynamic clock switcher (3x PLLA + DCS):
//   fast=0 -> 148.35 / 741.76 MHz
//   fast=1 -> 178.02 / 890.11 MHz
//   fast=0 -> 148.35 / 741.76 MHz
module bench_pll_cube;
    reg clk54 = 0;
    reg fast = 0;
    always #9259.259 clk54 = !clk54;
    wire clk, clk_x5, locked;
    GSR GSR (.GSRI(1'b1));
    pll_cube dut (clk54, fast, clk, clk_x5, locked);
    realtime a, b, slow, fast_f;
    task measure(input real expect_clk, input real expect_x5, input [127:0] tag);
        begin
            wait (locked === 1'b1);
            #1000000;
            @(posedge clk) a = $realtime; repeat (500) @(posedge clk); b = $realtime; slow = 500e6 / (b - a);
            @(posedge clk_x5) a = $realtime; repeat (500) @(posedge clk_x5); b = $realtime; fast_f = 500e6 / (b - a);
            $display("%0s  %0s: %0.2f and %0.2f MHz",
                     (slow > expect_clk - 0.5 && slow < expect_clk + 0.5 &&
                      fast_f > expect_x5 - 2.0 && fast_f < expect_x5 + 2.0) ? "ok " : "BAD",
                     tag, slow, fast_f);
        end
    endtask
    initial begin
        measure(148.35, 741.76, "1080p init");
        fast = 1;
        wait (locked === 1'b0);
        measure(178.02, 890.11, "1440p sw");
        fast = 0;
        wait (locked === 1'b0);
        measure(148.35, 741.76, "1080p back");
        $finish;
    end
    initial begin #1500000000 $display("BAD pll timeout locked=%b", locked); $finish; end
endmodule
