// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
`timescale 1ps/1fs
// The whole design with the maker's own model of the serial outputs: do the bits leave in the right order?
// The clocks are exact ones, from here: the maker's model rounds each of the two apart, and they slip.
// bench_pll measures the maker's model of the clock block by itself.
module pll (input wire clk_50m, output reg clk, clk_x5, locked);
    integer n = 0;
    initial begin clk = 0; clk_x5 = 0; locked = 0; #1000000 locked = 1; end
    always begin #672 clk_x5 = 1; if (n % 5 == 0) clk = 1; if (n % 5 == 3) clk = 0; n = n + 1; #672 clk_x5 = 0; end
endmodule

module bench_top;
    reg clk_50m = 0;
    always #10000 clk_50m = !clk_50m;
    wire led, clk_p;
    wire [2:0] p;
    GSR GSR (.GSRI(1'b1));
    top dut (.clk_50m(clk_50m), .button(1'b0), .led(led), .tmds_p(p), .tmds_clk_p(clk_p));

    // A word starts at each rise of the clock pair: its first five bits are ones.
    realtime bit_time = 672.0;
    integer edges = 0, words = 0, wrong = 0, i, d, best = -1, hits[0:15];
    reg [29:0] sent[0:15];
    reg [9:0] got0, got1, got2;
    always @(posedge dut.clk) begin
        for (d = 15; d > 0; d = d - 1) sent[d] = sent[d - 1];
        sent[0] = {dut.word[2], dut.word[1], dut.word[0]};
    end
    initial begin
        for (i = 0; i < 16; i = i + 1) hits[i] = 0;
        wait (dut.locked === 1'b1); wait (dut.reset === 1'b0);
        // The simulator, unlike the chip, starts with unknown values: they are gone after two lines of the picture.
        repeat (4500) @(posedge clk_p);
        repeat (3000) begin
            #(bit_time / 2);
            for (i = 0; i < 10; i = i + 1) begin
                got0[i] = p[0]; got1[i] = p[1]; got2[i] = p[2];
                if (i < 9) #(bit_time);
            end
            for (d = 0; d < 16; d = d + 1) if (sent[d] === {got2, got1, got0}) hits[d] = hits[d] + 1;
            words = words + 1;
            @(posedge clk_p);
        end
        for (d = 0; d < 16; d = d + 1) if (best < 0 || hits[d] > hits[best]) best = d;
        $display("%0s  %0d words of %0d arrive as sent, %0d clocks later", hits[best] == words ? "ok " : "BAD", hits[best], words, best);
        $finish;
    end
    initial begin #400000000 $display("no lock: locked=%b reset=%b", dut.locked, dut.reset); $finish; end
endmodule
