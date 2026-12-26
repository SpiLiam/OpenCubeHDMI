// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
`timescale 1ns/1ps
// Tests pad.v (deglitch filter, self-calibrating ratio sampler for OEM/WaveBird skew & short turnaround,
// disconnect watchdog), menu.v (all 8 lines, 15s auto-revert, confirm, cancel, board buttons),
// and menu_view.v (12-row box geometry, border/header/selected/body kind tags, telemetry tokens, DELAY=25).
module bench_menu;
    localparam SECOND = 50000;
    reg clk = 0;
    always #9.259 clk = !clk;

    reg reset = 1;
    reg pad_wire = 1;
    reg [1:0] board = 2'b00;
    wire [1:0] res, edge_mode, scan_mode, test_pat, offered;
    wire [2:0] line;
    wire wide, deint_ela, tv_range, open, asking, pad_seen, cfg_tog;
    wire [3:0] seconds;

    menu #(.SECOND(SECOND)) dut (
        clk, reset,
        2'd1, 2'd0, 1'b0, 2'd0, 1'b0, 1'b0, 2'd0,
        pad_wire, board,
        res, wide, edge_mode, scan_mode, deint_ela, tv_range, test_pat,
        open, asking, line, offered, seconds, pad_seen, cfg_tog
    );

    // Send one Joybus bit with configurable low/high clock counts (nominal: 54/162 for 1, 162/54 for 0).
    task send_bit_skew(input b, input integer t_short, input integer t_long);
        begin
            pad_wire = 0;
            repeat (b ? t_short : t_long) @(posedge clk);
            pad_wire = 1;
            repeat (b ? t_long : t_short) @(posedge clk);
        end
    endtask

    task send_poll_skew(input [15:0] btns, input integer t_short, input integer t_long, input integer turn_gap);
        integer i;
        reg [23:0] q;
        reg [63:0] ans;
        begin
            q = 24'h400300;
            ans = {btns | 16'h0080, 48'h808080800000};
            for (i = 23; i >= 0; i = i - 1) send_bit_skew(q[i], t_short, t_long);
            send_bit_skew(1'b1, t_short, t_long);
            if (turn_gap > 0) begin pad_wire = 1; repeat (turn_gap) @(posedge clk); end
            for (i = 63; i >= 0; i = i - 1) send_bit_skew(ans[i], t_short, t_long);
            send_bit_skew(1'b1, t_short, t_long);
            pad_wire = 1;
            repeat (6000) @(posedge clk);
        end
    endtask

    task send_poll(input [15:0] btns);
        send_poll_skew(btns, 54, 162, 0);
    endtask

    // menu_view test instance
    reg half = 0;
    reg [11:0] h_active = 1920, vx = 0;
    reg [10:0] v_active = 1080, vy = 0;
    wire framed, ink;
    wire [1:0] kind;
    reg mv_open = 1, mv_asking = 0;
    reg [2:0] mv_line = 0;
    reg [1:0] mv_offered = 2;
    reg [3:0] mv_sec = 12;
    menu_view #(.DELAY(37)) mv (
        clk, half, h_active, v_active, vx, vy,
        mv_open, mv_asking, mv_line, mv_offered,
        1'b0, 2'd0, 2'd0, 1'b1, 1'b0, 2'd0, mv_sec,
        1'b0, 1'b1, 1'b0, 1'b1, 1'b1, 1'b1,
        framed, ink, kind
    );

    integer fail = 0;
    task check(input cond, input [511:0] msg);
        begin
            if (!cond) begin $display("BAD  %0s", msg); fail = fail + 1; end
            else $display("ok   %0s", msg);
        end
    endtask

    integer hits_frame, hits_ink, hits_hdr, hits_bdr, first_x;
    task check_view(input h_in, input [11:0] ha, input [10:0] va, input [11:0] bw, input [10:0] bh, input [255:0] tag);
        integer sx, sy, expect_x0, expect_y0;
        begin
            half = h_in; h_active = ha; v_active = va;
            expect_x0 = (ha / 2) - (bw / 2);
            expect_y0 = (va / 2) - (bh / 2);
            hits_frame = 0; hits_ink = 0; hits_hdr = 0; hits_bdr = 0; first_x = -1;
            sy = expect_y0 + (h_in ? 8 : 16);  // middle of row 0 ("OPENCUBEHDMI" header)
            vy = sy;
            vx = expect_x0 - 20;
            repeat (45) @(posedge clk);
            for (sx = expect_x0 - 20; sx < expect_x0 + bw + 45; sx = sx + 1) begin
                vx = sx;
                @(posedge clk);
                if (framed) begin
                    hits_frame = hits_frame + 1;
                    if (first_x < 0) first_x = sx - 36;  // 37 posedges inclusive
                    if (ink) hits_ink = hits_ink + 1;
                    if (kind == 2'd1) hits_hdr = hits_hdr + 1;
                    if (kind == 2'd3) hits_bdr = hits_bdr + 1;
                end
            end
            check(hits_frame == bw, tag);
            check(first_x == expect_x0, "menu_view exact DELAY=37 alignment");
            check(hits_ink > 0 && hits_hdr > 0 && hits_bdr > 0, "menu_view draws ink, header & border");
            if (first_x != expect_x0) $display("     got first_x=%0d expect=%0d hits=%0d", first_x, expect_x0, hits_frame);
        end
    endtask

    initial begin
        repeat (10) @(posedge clk);
        reset = 0;
        repeat (5) @(posedge clk);

        // 1. Hold L+R+Z across SECOND clocks (re-polling like a real GameCube)
        send_poll(16'h0070);
        repeat (4) begin
            repeat (SECOND / 4) @(posedge clk);
            send_poll(16'h0070);
        end
        repeat (200) @(posedge clk);
        check(open == 1'b1 && line == 3'd0 && pad_seen == 1'b1, "L+R+Z opens menu & pad_seen=1");

        // 2. Test all 8 lines (0 SCREEN .. 7 OK)
        send_poll(16'h0002); check(offered == 2'd2 && res == 2'd1, "line 0 SCREEN: 1440p offered");
        send_poll(16'h0004); send_poll(16'h0100); check(line == 3'd1 && wide == 1'b1, "line 1 ASPECT: 16:9");
        send_poll(16'h0004); send_poll(16'h0100); send_poll(16'h0000); send_poll(16'h0100);
        check(line == 3'd2 && edge_mode == 2'd2, "line 2 EDGES: CRISP");
        send_poll(16'h0004); send_poll(16'h0100); send_poll(16'h0000); send_poll(16'h0100);
        check(line == 3'd3 && scan_mode == 2'd2, "line 3 SCAN: MED");
        send_poll(16'h0004); send_poll(16'h0100); check(line == 3'd4 && deint_ela == 1'b1, "line 4 DEINT: ELA");
        send_poll(16'h0004); send_poll(16'h0100); check(line == 3'd5 && tv_range == 1'b1, "line 5 RANGE: TV LIM");
        send_poll(16'h0004); send_poll(16'h0100); check(line == 3'd6 && test_pat == 2'd1, "line 6 TEST: BARS");
        send_poll(16'h0004); send_poll(16'h0100);
        check(line == 3'd7 && res == 2'd2 && asking == 1'b1 && seconds == 4'd15, "line 7 OK applies 1440p & asks 15s");

        // 3. Auto-revert after 15s (keeping pad disconnected also tests watchdog!)
        repeat (SECOND * 16) @(posedge clk);
        check(res == 2'd1 && asking == 1'b0 && offered == 2'd1, "Auto-reverts to 1080p after 15s");
        check(pad_seen == 1'b0 && dut.buttons == 16'd0, "Disconnect watchdog clears buttons & pad_seen");

        // 4. Universal Joybus stress: +25% slow clock (WaveBird/3rd-party), -25% fast clock, short turnaround, 2-clk EMI glitch
        send_poll_skew(16'h0000, 68, 202, 0);    // +25% slow
        send_poll_skew(16'h0008, 68, 202, 0);    // Up -> line 6
        check(line == 3'd6 && pad_seen == 1'b1, "Joybus +25% slow clock accepted");
        send_poll_skew(16'h0000, 40, 121, 0);    // -25% fast
        send_poll_skew(16'h0008, 40, 121, 108);  // -25% fast + 2 us turnaround gap
        check(line == 3'd5, "Joybus -25% fast clock + turnaround accepted");
        // Inject 2-clock EMI glitch during idle (must be rejected cleanly!)
        pad_wire = 0; repeat (2) @(posedge clk); pad_wire = 1;
        repeat (2000) @(posedge clk);
        check(line == 3'd5 && pad_seen == 1'b1, "2-clock EMI glitch rejected");

        // 5. Confirm 720p apply + B cancel, then confirm 1440p + A
        send_poll(16'h0000);
        repeat (5) begin send_poll(16'h0008); send_poll(16'h0000); end  // line 5 -> 0
        send_poll(16'h0001); send_poll(16'h0000);  // Left -> 720p
        repeat (7) begin send_poll(16'h0004); send_poll(16'h0000); end  // line 0 -> 7
        send_poll(16'h0100); send_poll(16'h0000);  // apply 720p
        check(res == 2'd0 && asking == 1'b1, "Applies 720p and asks");
        send_poll(16'h0200); send_poll(16'h0000);  // B cancels
        check(res == 2'd1 && asking == 1'b0, "B cancels back to 1080p");

        repeat (7) begin send_poll(16'h0008); send_poll(16'h0000); end  // line 7 -> 0
        send_poll(16'h0002); send_poll(16'h0000);  // Right -> 1440p
        repeat (7) begin send_poll(16'h0004); send_poll(16'h0000); end  // line 0 -> 7
        send_poll(16'h0100); send_poll(16'h0000);  // apply 1440p
        send_poll(16'h0100); send_poll(16'h0000);  // confirm 1440p
        check(res == 2'd2 && asking == 1'b0 && open == 1'b0, "A confirms 1440p and closes");

        // 6. Board button opens menu
        board = 2'b01; repeat (SECOND / 100) @(posedge clk);
        board = 2'b00; repeat (SECOND / 100) @(posedge clk);
        check(open == 1'b1, "Board button opens menu");

        // 7. 12-row menu_view geometry & DELAY=25 alignment on all 3 resolutions (384x192 / 768x384)
        check_view(1'b1, 12'd1280, 11'd720,  12'd384, 11'd192, "menu_view 720p 12-row box");
        check_view(1'b0, 12'd1920, 11'd1080, 12'd768, 11'd384, "menu_view 1080p 12-row box");
        check_view(1'b0, 12'd1920, 11'd1440, 12'd768, 11'd384, "menu_view 1440p 12-row box");

        // Verify selected row tag (line 0 => row 2)
        half = 0; h_active = 1920; v_active = 1080; mv_line = 3'd0;
        vy = (1080 / 2) - 192 + 2 * 32 + 16; vx = (1920 / 2);
        repeat (45) @(posedge clk);
        check(framed && kind == 2'd2, "menu_view emits selected row kind=2");

        // Verify telemetry row 10 draws ink (LOCK:OK PAD:OK AUD:OK)
        vy = (1080 / 2) - 192 + 10 * 32 + 16;
        hits_ink = 0;
        for (integer tx = (1920 / 2) - 384; tx < (1920 / 2) + 384; tx = tx + 1) begin
            vx = tx; @(posedge clk);
            if (framed && ink) hits_ink = hits_ink + 1;
        end
        check(hits_ink > 50, "menu_view draws telemetry row 10");

        if (fail != 0) $display("FAIL %0d checks", fail);
        else $display("ALL MENU CHECKS PASSED");
        $finish;
    end
endmodule
