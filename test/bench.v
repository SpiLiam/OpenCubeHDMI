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
    wire [11:0] x, x_ext; wire [10:0] y, y_ext; wire [23:0] rgb; wire strobe; wire [15:0] l, r;
    wire [9:0] t0, t1, t2;
    pattern pattern (clk, reset, x, y, rgb, strobe, l, r);
    wire        half, v_neg;
    wire [11:0] h_active, h_total, h_sync, h_sync_end;
    wire [10:0] v_active, v_total, v_sync, v_sync_end;
    wire [4:0]  lines;
    wire [1:0]  stretch;
    wire [7:0]  shape, code;
    formats formats (clk, 2'd1, 3'b000, 1'b0, 1'b0, half, v_neg, h_active, h_total, h_sync, h_sync_end, v_active, v_total, v_sync, v_sync_end,
                     lines, stretch, shape, code);
    wire        even, odd;
    wire [9:0]  t3;
    hdmi_tx tx (clk, reset, half, h_active, h_total, h_sync, h_sync_end, v_active, v_total, v_sync, v_sync_end,
                5'd0, stretch, shape, code, 1'b0, 1'b1, 1'b0, 1'b0, 1'b0, 1'b0, 1'b0, v_neg, x, y, x_ext, y_ext, even, odd, rgb, 20'd148750, strobe, l, r, t0, t1, t2, t3);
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
