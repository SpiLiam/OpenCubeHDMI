// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
`timescale 1ps/1fs
// End-to-end top_cube test with Gowin's OSER10 primitive model, covering both 1080p (148.35 MHz)
// and dynamic menu-triggered switch to 1440p (178.02 MHz). Exact integer 5:1 clocks prevent slip
// (bench_pll_cube verifies Gowin's real 3xPLLA+DCS frequencies separately).
module pll_cube (input wire clk54, input wire fast, output reg clk, output reg clk_x5, output reg locked);
    reg fast_q = 1'b0;
    integer n = 0;
    integer half_bit = 674;             // 148.37 / 741.84 MHz
    initial begin clk = 0; clk_x5 = 0; locked = 0; #1000000 locked = 1; end
    always @(fast) if (fast !== fast_q) begin
        locked = 1'b0;
        fast_q = fast;
        half_bit = fast ? 562 : 674;    // 177.94 / 889.68 MHz or 148.37 / 741.84 MHz
        #1000000 locked = 1'b1;
    end
    always begin
        #(half_bit) clk_x5 = 1'b1;
        if (n % 5 == 0) clk = 1'b1;
        if (n % 5 == 3) clk = 1'b0;
        n = n + 1;
        #(half_bit) clk_x5 = 1'b0;
    end
endmodule

module bench_top_cube;
    reg clk54 = 1'b0;
    always #9259.259 clk54 = !clk54;
    reg [1:0] board = 2'b00;
    wire led, clk_p;
    wire [2:0] p;
    GSR GSR (.GSRI(1'b1));
    top_cube dut (
        .clk54(clk54), .data(8'd0), .csel(1'b0),
        .bit_clock(1'b0), .side(1'b0), .bit_in(1'b0),
        .pad_wire(1'b1), .board(board), .silent(1'b0),
        .uart_rx(1'b1), .uart_tx(),
        .flash_cs_n(), .flash_sclk(), .flash_mosi(), .flash_miso(1'b1),
        .led(led), .tmds_p(p), .tmds_clk_p(clk_p)
    );
    defparam dut.cube.SECOND = 4000;

    integer d;
    reg [29:0] sent [0:15];
    always @(posedge dut.clk) begin
        for (d = 15; d > 0; d = d - 1) sent[d] = sent[d - 1];
        sent[0] = {dut.word[2], dut.word[1], dut.word[0]};
    end

    task press_board(input [1:0] btn);
        begin
            board = btn;
            repeat (40) @(posedge clk54);
            board = 2'b00;
            repeat (40) @(posedge clk54);
        end
    endtask

    task check_stream(input real bit_time, input [127:0] tag);
        integer i, k, words, best, hits [0:15], bad_x;
        reg [9:0] got0, got1, got2;
        begin
            for (i = 0; i < 16; i = i + 1) hits[i] = 0;
            words = 0; bad_x = 0; best = -1;
            wait (dut.locked === 1'b1);
            wait (dut.reset === 1'b0 && dut.oser_reset === 1'b0);
            repeat (500) @(posedge clk_p);
            repeat (3000) begin
                #(bit_time / 2.0);
                for (i = 0; i < 10; i = i + 1) begin
                    if (^p === 1'bx || ^p === 1'bz || clk_p === 1'bx || clk_p === 1'bz) bad_x = bad_x + 1;
                    got0[i] = p[0]; got1[i] = p[1]; got2[i] = p[2];
                    if (i < 9) #(bit_time);
                end
                for (k = 0; k < 16; k = k + 1) if (sent[k] === {got2, got1, got0}) hits[k] = hits[k] + 1;
                words = words + 1;
                @(posedge clk_p);
            end
            for (k = 0; k < 16; k = k + 1) if (best < 0 || hits[k] > hits[best]) best = k;
            $display("%0s  %0s: %0d/%0d words ok (delay %0d, x=%0d, fast=%0d)",
                     (hits[best] == words && bad_x == 0) ? "ok " : "BAD",
                     tag, hits[best], words, best, bad_x, dut.fast_clk);
        end
    endtask

    initial begin
        wait (dut.menu_reset === 1'b0);
        check_stream(674.0, "top_cube 1080p");
        // Navigate board buttons: open menu -> change 1080p->1440p -> 9x down to line 9 (OK) -> apply
        press_board(2'b01);
        press_board(2'b10);
        repeat (9) press_board(2'b01);
        press_board(2'b10);
        wait (dut.fast_clk === 1'b1);
        check_stream(562.0, "top_cube 1440p");
        $finish;
    end
    initial begin #120000000 $display("BAD top_cube timeout locked=%b reset=%b fast=%b", dut.locked, dut.reset, dut.fast_clk); $finish; end
endmodule
