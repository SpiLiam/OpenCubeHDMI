// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
`timescale 1fs/1fs
// Settings and console modes that change while the picture is on the screen, and zooms. The console sends the numbered rows
// of "console.py MODE rows": every row read from the 40-row ring must be the one asked for, all from one picture or field.
//   +res=N +edge=N +zoom=N +ela    settings from the start
//   +say=HHHH        two characters sent to the serial port at clock +when, in hexadecimal (6533 is "e3")
//   +change=N        the console sends after.hex (N clocks long) instead of port.hex from clock +when on
//   +restarts=N      how many times the picture may jump after that (a screen may go black at each)
//   +tell            prints where each picture is announced
module bench_live;
    reg clk54 = 0, clk = 0, reset = 1;
    reg [1:0] res = 2'd1;
    always #9259250 clk54 = !clk54;
    initial begin
        if ($value$plusargs("res=%d", res)) ;
        if (res == 2'd2) forever #2808639 clk = !clk;
        else             forever #3370367 clk = !clk;
    end

    reg [8:0] port [0:2200000];
    reg [8:0] after [0:2200000];
    reg       changed = 0, changing = 0, tell = 0, ela = 0;
    integer   size = 900900, size_after = 900900, points = 2475000, when = 3000000, cycles = 0, pictures = 9, allowed = 0;
    reg [1:0] edge_mode = 0;
    reg [2:0] zoom = 0;
    reg [15:0] say = 0;
    reg [8:0] now = 0;
    integer   at = 811111;
    initial begin
        $readmemh("port.hex", port);
        if ($value$plusargs("size=%d", size)) ;
        if ($value$plusargs("points=%d", points)) ;
        if ($value$plusargs("edge=%d", edge_mode)) ;
        if ($value$plusargs("say=%h", say)) ;
        if ($value$plusargs("when=%d", when)) ;
        if ($value$plusargs("pictures=%d", pictures)) ;
        if ($test$plusargs("ela")) ela = 1;
        if ($test$plusargs("tell")) tell = 1;
        if ($value$plusargs("zoom=%d", zoom)) ;
        if ($value$plusargs("restarts=%d", allowed)) ;
        if ($value$plusargs("change=%d", size_after)) begin $readmemh("after.hex", after); changing = 1; end
    end
    always @(posedge clk54) begin
        now    <= changed ? after[at] : port[at];
        cycles <= cycles + 1;
        if (changing && cycles == when) begin changed <= 1; at <= 123457; end
        else at <= at == (changed ? size_after : size) - 1 ? 0 : at + 1;
    end

    // the serial port: 115200 bauds are 469 clocks a bit
    reg rx = 1;
    task send(input [7:0] c);
        integer b;
        begin
            rx = 0; repeat (469) @(posedge clk54);
            for (b = 0; b < 8; b = b + 1) begin rx = c[b]; repeat (469) @(posedge clk54); end
            rx = 1; repeat (469 * 2) @(posedge clk54);
        end
    endtask
    initial if ($test$plusargs("say")) begin
        #1;
        wait (cycles == when);
        send(say[15:8]); send(say[7:0]);
    end

    reg bit_clock = 0, side = 0, bit_in = 0;
    reg [15:0] l = 1, r = 7;
    integer n = 0;
    always #325520833 bit_clock = !bit_clock;
    always @(negedge bit_clock) begin
        side   <= n < 16;
        bit_in <= (n < 16) ? l[15 - n] : r[31 - n];
        if (n == 31) begin l <= l + 16'd40503; r <= r + 16'd30011; end
        n <= n == 31 ? 0 : n + 1;
    end

    wire [9:0] t0, t1, t2, t3;
    wire shown, fast_clk;
    cube #(.SECOND(100000)) dut (
        clk54, now[7:0], now[8], bit_clock, side, bit_in, 1'b0,
        1'b1, 2'b00,
        res, edge_mode, 1'b0, 2'd0, 3'd0, ela, 1'b0, 1'b0, 3'd0, zoom, 2'd0, 3'd0, 2'd0, 3'd0,
        rx, ,
        , , , 1'b1,
        reset,
        clk, reset, 1'b1,
        fast_clk, t0, t1, t2, t3, shown
    );

    // what the screen could notice: jumps of the picture's position
    integer restarts = 0;
    reg     started_before = 0;
    always @(posedge clk) begin
        if (dut.restart && cycles > when) restarts <= restarts + 1;
    end
    always @(posedge clk54) begin
        started_before <= dut.started;
        if (!reset && dut.started != started_before && tell && cycles > when - size) begin
            $display("     %s at clock %0d: picture announced at row %0d (edge %0d, pal %0d fast %0d interlaced %0d, shown %0d)",
                     cycles > when ? "after " : "before", cycles, $signed(dut.port.row), dut.edge54, dut.pal, dut.fast, dut.interlaced, shown);
        end
    end

    // the rows read: two advances give a blue and a red, which give the number of the row and the picture it is from
    integer past = 0, past_max = 0, checked = 0, wrong = 0, torn = 0, wrong_field = 0, lead_min = 999, lead_max = -999, lead, n_a, n_b, asked;
    reg     first = 0, last = 0;
    reg     asked_to = 0, looking = 0, odd = 0, have_tag = 0, tag = 0, t_a, t_b;
    reg [7:0] blue_a, blue_b;
    function integer number(input [7:0] blue, input [7:0] red);
        number = (red < 8'd20) ? 9999 : blue - 16 + 220 * ((red - 20) / 60);
    endfunction
    function which(input [7:0] red);
        which = ((red - 20) % 60) >= 12;
    endfunction
    always @(posedge clk) if (asked_to && dut.enlarge.turn_row && dut.enlarge.next_first) looking <= 1;    // whole pictures only
    always @(posedge clk) if (looking && dut.enlarge.shown_e) begin
        if (dut.enlarge.turn_row && dut.enlarge.next_first) have_tag <= 0;
        if (dut.enlarge.wr_fill) past <= 0;
        else if (dut.enlarge.advance_e && dut.enlarge.col_e_719) begin
            past <= past + 1;
            if (past >= past_max) past_max <= past + 1;
        end
        if (dut.enlarge.wr_fill) begin
            odd  <= 0;
            // the row of this line: upper already moves on while the last columns are read
            asked <= $signed(dut.enlarge.upper); first <= dut.enlarge.above_all; last <= dut.enlarge.below_all;
            lead = $signed({1'b0, dut.port.row}) - $signed(dut.enlarge.upper);
            if (dut.port.row < 600) begin
                if (lead < lead_min) lead_min <= lead;
                if (lead > lead_max) lead_max <= lead;
            end
        end
        if (dut.enlarge.adv_ela) begin
            odd <= !odd;
            if (!odd) begin blue_a <= dut.enlarge.a3[7:0]; blue_b <= dut.enlarge.b3[7:0]; end
            else if (dut.enlarge.v_in_win) begin        // not the black line above the picture, read for nothing
                n_a = number(blue_a, dut.enlarge.a3[7:0]); t_a = which(dut.enlarge.a3[7:0]);
                n_b = number(blue_b, dut.enlarge.b3[7:0]); t_b = which(dut.enlarge.b3[7:0]);
                checked <= checked + 1;
                if ((!first && n_a != asked) || (!last && n_b != asked + 1)) begin
                    if (wrong < 3) $display("     line %0d: rows %0d and %0d, not %0d and the next", dut.enlarge.y_turn, n_a, n_b, asked);
                    wrong <= wrong + 1;
                end else begin
                    if (first) t_a = t_b;
                    if (last) t_b = t_a;
                    have_tag <= 1; tag <= t_a;
                    if (t_a != t_b || (have_tag && tag != t_a)) torn <= torn + 1;
                    if (dut.enlarge.field && t_a != dut.enlarge.held[0]) wrong_field <= wrong_field + 1;
                end
            end
        end
    end

    initial begin
        repeat (10) @(posedge clk);
        reset = 0;
        wait (cycles > when);
        repeat (points * (pictures - 3) * (res == 2'd0 ? 2 : 1)) @(posedge clk);
        asked_to = 1;
        repeat (points * 3 * (res == 2'd0 ? 2 : 1)) @(posedge clk);
        $display("%0s   %0d points read, %0d from a wrong row, %0d torn, %0d of the wrong field; the console leads by %0d to %0d rows; %0d jumps; %0d columns past the last",
                 shown && checked > 500000 && wrong + torn + wrong_field == 0 && restarts <= allowed && past_max <= 8 ? "ok" : "BAD",
                 checked, wrong, torn, wrong_field, lead_min, lead_max, restarts, past_max);
        $finish;
    end
endmodule
