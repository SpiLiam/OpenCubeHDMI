// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
`timescale 1fs/1fs
// The console's port (see console.py) on one side, the wire of the screen on the other, for check.py.
// Supports +res=0 (720p), +res=1 (1080p), +res=2 (1440p), +smooth, +crisp, +wide, +ela, +tvrange,
// +scan=N, +mask=N, +allm, +dvi, +aud32k, +pat=N, +change=N, +nosig, +switch720, +audpause.
module bench_cube;
    reg clk54 = 0, clk = 0, reset = 1;
    reg [1:0] res = 2'd1;
    always #9259250 clk54 = !clk54;
    initial begin
        if ($value$plusargs("res=%d", res)) ;
        if (res == 2'd2) forever #2808639 clk = !clk;   // 54 x 300 / 91 = 178.022 MHz
        else             forever #3370367 clk = !clk;   // 54 x 250 / 91 = 148.352 MHz
    end

    reg [8:0] port [0:2159999];
    reg [8:0] after [0:2159999];
    reg       changed = 0;
    integer   size = 900900, size_after = 900900, cycles = 0, frame = 900900, points = 2475000, more = 0;
    reg       wide = 0, ela = 0, tvrange = 0, bt709 = 0, nosig = 0, switch720 = 0, audpause = 0, aud32k = 0, audswitch = 0, i2s1 = 0;
    reg [1:0] edge_mode = 0, scan = 0, hdmi_mode = 0, aud_route = 0;
    reg [2:0] mask = 0, color_prof = 0, zoom_mode = 0, pat = 0, aud_gain = 0;
    reg [1:0] board = 2'b00;
    reg [8:0] now = 0;
    integer at = 811111;
    initial begin
        if ($test$plusargs("nosig")) nosig = 1;
        else $readmemh("port.hex", port);
        if ($value$plusargs("size=%d", size)) ;
        if ($value$plusargs("frame=%d", frame)) ;
        if ($value$plusargs("points=%d", points)) ;
        if ($value$plusargs("more=%d", more)) ;
        if ($test$plusargs("smooth"))    edge_mode = 2'd1;
        if ($test$plusargs("crisp"))     edge_mode = 2'd2;
        if ($test$plusargs("ultra"))     edge_mode = 2'd3;
        if ($test$plusargs("wide"))      wide      = 1;
        if ($test$plusargs("ela"))       ela       = 1;
        if ($test$plusargs("tvrange"))   tvrange   = 1;
        if ($test$plusargs("bt709"))     bt709     = 1;
        if ($test$plusargs("allm"))      hdmi_mode = 2'd1;
        if ($test$plusargs("dvi"))       hdmi_mode = 2'd2;
        if ($test$plusargs("aud32k"))    aud32k    = 1;
        if ($test$plusargs("audswitch")) audswitch = 1;
        if ($test$plusargs("i2s1"))      i2s1      = 1;
        if ($test$plusargs("switch720")) switch720 = 1;
        if ($test$plusargs("audpause"))  audpause  = 1;
        if ($value$plusargs("scan=%d", scan)) ;
        if ($value$plusargs("mask=%d", mask)) ;
        if ($value$plusargs("color=%d", color_prof)) ;
        if ($value$plusargs("zoom=%d", zoom_mode)) ;
        if ($value$plusargs("pat=%d", pat)) ;
        if ($value$plusargs("audgain=%d", aud_gain)) ;
        if ($value$plusargs("audroute=%d", aud_route)) ;
        if ($value$plusargs("change=%d", size_after)) $readmemh("after.hex", after);
    end
    always @(posedge clk54) begin
        if (nosig) begin
            now <= 9'd0;
        end else begin
            now    <= changed ? after[at] : port[at];
            cycles <= cycles + 1;
            if ($test$plusargs("change") && cycles == frame * 5) begin changed <= 1; at <= 123457; end
            else at <= at == (changed ? size_after : size) - 1 ? 0 : at + 1;
        end
    end

    // 48000 samples/s (half-period 325.52 ns) or 32000 samples/s (half-period 488.28 ns)
    reg bit_clock = 0, side = 0, bit_in = 0, aud_paused = 0, aud_rate_32 = 0, r_prev0 = 0;
    reg [15:0] l = 1, r = 7;
    integer n = 0, s, f, samp_sent = 0;
    always begin
        if (aud32k || aud_rate_32) #488281250;
        else                       #325520833;
        if (!aud_paused) bit_clock = !bit_clock;
    end
    always @(negedge bit_clock) begin
        side <= n < 16;
        if (i2s1)
            bit_in <= (n == 0) ? r_prev0 : (n <= 16) ? l[16 - n] : r[32 - n];
        else
            bit_in <= (n < 16) ? l[15 - n] : r[31 - n];
        if (n == 31) begin
            $fwrite(s, "%h %h\n", l, r);
            r_prev0 <= r[0];
            l <= l + 16'd40503; r <= r + 16'd30011;
            samp_sent <= samp_sent + 1;
            if (audswitch && samp_sent == 180) aud_rate_32 <= 1'b1;
        end
        n <= n == 31 ? 0 : n + 1;
    end

    wire [9:0] t0, t1, t2, t3;
    wire shown, fast_clk;
    cube #(.SECOND(1000)) dut (
        clk54, now[7:0], now[8], bit_clock, side, bit_in, i2s1,
        1'b1, board,
        res, edge_mode, wide, scan, mask, ela, tvrange, bt709, color_prof, zoom_mode, hdmi_mode, pat, aud_route, aud_gain,
        1'b1, ,
        , , , 1'b1,
        reset,
        clk, reset, 1'b1,
        fast_clk, t0, t1, t2, t3, shown
    );
    integer restarts = 0, waited, away = 0, moved = 0, distance;
    reg saw_pause_inactive = 0, saw_resume_active = 0;
    always @(posedge clk) begin
        if (dut.restart) restarts <= restarts + 1;
        if (shown && dut.arrived && !dut.lower_in[1]) begin
            distance = dut.error;
            if (distance < 0) distance = -distance;
            if (distance > away) away <= distance;
        end
        if (shown && dut.settle_pulse && dut.correction != 0) moved <= moved + 1;
    end

    integer told_set = 0, told_clear = 0;
    reg     gcp_before = 0;
    always @(posedge clk) begin
        gcp_before <= dut.tx.is_gcp;
        if (dut.tx.is_gcp && !gcp_before) begin if (dut.tx.avmute_t) told_set <= told_set + 1; else told_clear <= told_clear + 1; end
    end

    task press_board(input [1:0] btn);
        begin
            board = btn;
            repeat (20) @(posedge clk54);
            board = 2'b00;
            repeat (20) @(posedge clk54);
        end
    endtask

    integer max_clocks, k;
    initial begin
        f = $fopen("wire.txt"); s = $fopen("sound.txt");
        repeat (10) @(posedge clk);
        reset = 0;
        max_clocks = points * (res == 2'd0 ? 2 : 1);

        if (nosig) begin
            repeat (max_clocks * 2 + 220000) begin
                @(negedge clk);
                $fwrite(f, "%h%h%h\n", t2, t1, t0);
            end
            $display("%0s   nosig pat=%0d: shown=%0d", (!shown) ? "ok" : "BAD", pat, shown);
            $finish;
        end

        waited = 0;
        while (!shown && waited < max_clocks * 6) begin @(posedge clk); waited = waited + 1; end
        if (!shown) begin $display("BAD  no picture (restarts %0d)", restarts); $finish; end

        if ($test$plusargs("change")) begin
            while (cycles < frame * 6) @(posedge clk);
            waited = 0;
            while (!shown && waited < 3500000 * 6) begin @(posedge clk); waited = waited + 1; end
            repeat (3500000 * 5) @(posedge clk);
            $display("%0s   a change of mode: the picture is back (%0d) and in step (%0d)",
                     restarts <= 3 && shown ? "ok" : "BAD", shown, restarts);
            $finish;
        end

        if (switch720) begin
            // Live 1080p -> 720p switch via board buttons (same 148.35 MHz clock, no PLL reset):
            // S1 open -> S2 (1440p) -> S2 (720p) -> 9x S1 (line 9 OK) -> S2 (apply) -> S2 (confirm)
            press_board(2'b01);
            press_board(2'b10);
            press_board(2'b10);
            repeat (9) press_board(2'b01);
            press_board(2'b10);
            waited = 0;
            while (dut.res_in != 2'd0 && waited < 100000) begin @(posedge clk); waited = waited + 1; end
            if (dut.res_in != 2'd0) begin $display("BAD  switch720: res_in stayed %0d", dut.res_in); $finish; end
            press_board(2'b10);
            repeat (2475000 * 2) @(posedge clk);
            repeat (2475000 * 2 + 220000) begin
                @(negedge clk);
                $fwrite(f, "%h%h%h\n", t2, t1, t0);
            end
            $display("%0s   the screen is told to show nothing in %0d pictures, then to show again in %0d",
                     told_set >= 2 && told_clear >= 1 ? "ok" : "BAD", told_set, told_clear);
            $display("%0s   switch720: res_in=%0d shown=%0d fast_clk=%0d restarts=%0d",
                     (dut.res_in == 2'd0 && shown && !fast_clk) ? "ok" : "BAD",
                     dut.res_in, shown, fast_clk, restarts);
            $finish;
        end

        if (audpause) begin
            for (k = 0; k < max_clocks * 2 + 220000; k = k + 1) begin
                if (k == 800000)  aud_paused = 1'b1;
                if (k == 1000000 && !dut.aud_active) saw_pause_inactive = 1'b1;
                if (k == 3025000) aud_paused = 1'b0;
                if (k == 3500000 && dut.aud_active)  saw_resume_active  = 1'b1;
                @(negedge clk);
                $fwrite(f, "%h%h%h\n", t2, t1, t0);
            end
            $display("%0s   audpause: inactive_during_pause=%0d active_after_resume=%0d",
                     (saw_pause_inactive && saw_resume_active) ? "ok" : "BAD",
                     saw_pause_inactive, saw_resume_active);
            $finish;
        end

        repeat (max_clocks * 2 + 220000) begin
            @(negedge clk);
            $fwrite(f, "%h%h%h\n", t2, t1, t0);
        end
        repeat (more) repeat (max_clocks) @(posedge clk);
        $display("%0s   res=%0d fast_clk=%0d aud32k=%0d: %0d restart, at most %0d clocks away, %0d corrections in %0d pictures",
                 restarts == 1 && shown && away <= 8 && fast_clk == (res == 2'd2) && (!aud32k || dut.aud_32k) ? "ok" : "BAD",
                 res, fast_clk, dut.aud_32k, restarts, away, moved, more + 2);
        $finish;
    end
endmodule
