// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
`timescale 1fs/1fs
// The console's port (see console.py) on one side, the wire of the screen on the other, for check.py.
module bench_cube;
    reg clk54 = 0, clk = 0, reset = 1;
    always #9259250 clk54 = !clk54;     // 250 and 91 parts: the exact ratio
    always #3370367 clk = !clk;

    reg [8:0] port [0:1801799];
    reg [8:0] after [0:1801799];        // with +change: what the console sends from the 5th picture on
    reg       changed = 0;
    integer   size = 900900, size_after = 900900, cycles = 0;
    reg       smooth = 0;
    reg [8:0] now = 0;
    integer at = 811111;                // the console was on before us, somewhere in a picture
    initial begin
        $readmemh("port.hex", port);
        if ($value$plusargs("size=%d", size)) ;
        if ($test$plusargs("smooth")) smooth = 1;
        if ($value$plusargs("change=%d", size_after)) $readmemh("after.hex", after);
    end
    always @(posedge clk54) begin
        now    <= changed ? after[at] : port[at];
        cycles <= cycles + 1;
        if ($test$plusargs("change") && cycles == 900900 * 5) begin changed <= 1; at <= 123457; end
        else at <= at == (changed ? size_after : size) - 1 ? 0 : at + 1;
    end

    // 48000 samples a second, 32 bits each
    reg bit_clock = 0, side = 0, bit_in = 0;
    reg [15:0] l = 1, r = 7;
    integer n = 0, s, f;
    always #325520833 bit_clock = !bit_clock;
    always @(negedge bit_clock) begin
        side   <= n < 16;
        bit_in <= n < 16 ? l[15 - n] : r[31 - n];
        if (n == 31) begin
            $fwrite(s, "%h %h\n", l, r);
            l <= l + 16'd40503; r <= r + 16'd30011;
        end
        n <= n == 31 ? 0 : n + 1;
    end

    wire [9:0] t0, t1, t2;
    wire shown;
    cube dut (clk54, now[7:0], now[8], bit_clock, side, bit_in, clk, reset, 1'b1, smooth, t0, t1, t2, shown);
    integer restarts = 0, waited;
    always @(posedge clk) if (dut.restart) restarts <= restarts + 1;
    initial begin
        f = $fopen("wire.txt"); s = $fopen("sound.txt");
        repeat (10) @(posedge clk);
        reset = 0;
        waited = 0;
        while (!shown && waited < 2200 * 1125 * 6) begin @(posedge clk); waited = waited + 1; end
        if (!shown) begin $display("BAD  no picture (restarts %0d)", restarts); $finish; end
        if ($test$plusargs("change")) begin
            while (cycles < 900900 * 6) @(posedge clk);
            waited = 0;
            while (!shown && waited < 2200 * 1125 * 6) begin @(posedge clk); waited = waited + 1; end
            repeat (2200 * 1125 * 2) @(posedge clk);
            $display("%0s   a change of mode: the picture is back (%0d) and in step (%0d)", restarts <= 3 && shown ? "ok" : "BAD", shown, restarts);
            $finish;
        end
        repeat (2200 * 2240) begin
            @(negedge clk);
            $fwrite(f, "%h%h%h\n", t2, t1, t0);
        end
        $display("%0s   the picture is set once and stays in step (%0d)", restarts == 1 && shown ? "ok" : "BAD", restarts);
        $finish;
    end
endmodule
