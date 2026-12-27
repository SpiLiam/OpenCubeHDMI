// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
`timescale 1fs/1fs
// Verifies gc_synth -> cube locks shown=1 on all 4 synthetic GC modes (480p, 240p, 480i, 240p262)
// and cube_sound locks aud_active=1 with exact 48 kHz (aud_32k=0) and 32 kHz (aud_32k=1).
module bench_synth;
    reg clk54 = 0, clk = 0, reset = 1;
    always #9259250 clk54 = !clk54;
    always #3370367 clk   = !clk; // 148.352 MHz

    reg [1:0] mode_sel = 2'd0;
    reg       aud_32k_sel = 1'b0;
    wire [7:0] gc_data;
    wire       gc_csel, gc_bclk, gc_side, gc_bit;
    gc_synth synth (clk54, reset, mode_sel, aud_32k_sel, gc_data, gc_csel, gc_bclk, gc_side, gc_bit);

    wire [9:0] t0, t1, t2, t3;
    wire       fast_clk, shown;
    cube #(.SECOND(1000)) dut (
        clk54, gc_data, gc_csel, gc_bclk, gc_side, gc_bit, 1'b0,
        1'b1, 2'b00,
        2'd1, 2'd0, 1'b0, 2'd0, 3'd0, 1'b1, 1'b0, 1'b0, 3'd0, 3'd0, 2'd0, 3'd0, 2'd0, 3'd0,
        1'b1, ,
        , , , 1'b1,
        reset,
        clk, reset, 1'b1,
        fast_clk, t0, t1, t2, t3, shown
    );

    integer fail = 0;
    task test_mode(input [1:0] m, input a32, input [255:0] name);
        integer waited;
        begin
            mode_sel    = m;
            aud_32k_sel = a32;
            reset       = 1'b1;
            repeat (20) @(posedge clk);
            reset       = 1'b0;
            waited      = 0;
            while (!shown && waited < 18000000) begin
                @(posedge clk);
                waited = waited + 1;
            end
            // Wait a bit more for 32/48 kHz rate streak (8 samples)
            repeat (200000) @(posedge clk);
            if (shown && dut.aud_active && dut.aud_32k == a32)
                $display("ok   gc_synth %0s: shown=1 aud_active=1 aud_32k=%0d (wait=%0d)", name, dut.aud_32k, waited);
            else begin
                $display("BAD  gc_synth %0s: shown=%0d aud_active=%0d aud_32k=%0d (want %0d)", name, shown, dut.aud_active, dut.aud_32k, a32);
                fail = fail + 1;
            end
        end
    endtask

    initial begin
        test_mode(2'd0, 1'b0, "480p + 48kHz");
        test_mode(2'd1, 1'b1, "240p + 32kHz");
        test_mode(2'd2, 1'b0, "480i + 48kHz");
        test_mode(2'd3, 1'b0, "240p262 + 48kHz");
        if (fail != 0) $display("FAIL %0d synth checks", fail);
        else $display("ALL SYNTH CHECKS PASSED");
        $finish;
    end
endmodule
