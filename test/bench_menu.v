// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
`timescale 1ns/1ps
// Tests pad.v (deglitch filter, ratio sampler, analog stick Schmitt trigger, 0x41 Origin, disconnect watchdog),
// menu.v (Page 0 lines 0..9, Page 1 lines 0..9, L/R/Z page switch, hotkeys, toast HUD, 30s auto-hide, 15s auto-revert,
// board buttons, factory reset), and menu_view.v (14-row box, DELAY=39 alignment, AUD:48/32/NO, VU bars, toast pill).
module bench_menu;
    localparam SECOND = 50000;
    reg clk = 0;
    always #9.259 clk = !clk;

    reg reset = 1;
    reg pad_wire = 1;
    reg [1:0] board = 2'b00;
    reg [2:0] input_mode = 3'b010;
    reg       shown_54 = 1'b1;
    wire [1:0] res, edge_mode, scan_mode, hdmi_mode, aud_route, offered;
    wire [2:0] mask_mode, color_prof, zoom_mode, test_pat, aud_gain, preset;
    wire [3:0] line, seconds;
    wire       wide, deint_ela, tv_range, bt709, i2s_delay, auto_prof;
    wire       open, asking, page, toast, flash_saved, pad_seen, cfg_tog;
    wire       flash_save_req;
    wire [79:0] flash_save_data;
    reg        saw_save_req = 1'b0;

    menu #(.SECOND(SECOND)) dut (
        clk, reset,
        2'd1, 2'd0, 1'b0, 2'd0, 3'd0, 1'b0, 1'b0, 1'b0, 3'd0, 3'd0, 2'd0, 3'd0, 2'd0, 3'd0, 1'b0,
        pad_wire, board,
        input_mode, shown_54,
        1'b0, 80'd0, 1'b0,
        1'b0, 8'd0, 4'd0,
        res, wide, edge_mode, scan_mode, mask_mode, deint_ela, tv_range, bt709,
        color_prof, zoom_mode, hdmi_mode, test_pat, aud_route, aud_gain, i2s_delay, auto_prof, preset,
        open, asking, page, toast, flash_saved, line, offered, seconds, pad_seen,
        flash_save_req, flash_save_data, cfg_tog
    );
    always @(posedge clk) if (flash_save_req) saw_save_req <= 1'b1;

    task send_bit_skew(input b, input integer t_short, input integer t_long);
        begin
            pad_wire = 0;
            repeat (b ? t_short : t_long) @(posedge clk);
            pad_wire = 1;
            repeat (b ? t_long : t_short) @(posedge clk);
        end
    endtask

    task send_joybus(input [23:0] q, input [15:0] btns, input [7:0] sx, input [7:0] sy,
                      input integer t_short, input integer t_long, input integer turn_gap);
        integer i;
        reg [63:0] ans;
        begin
            ans = {btns, sx, sy, 32'h80800000};
            for (i = 23; i >= 0; i = i - 1) send_bit_skew(q[i], t_short, t_long);
            send_bit_skew(1'b1, t_short, t_long);
            if (turn_gap > 0) begin pad_wire = 1; repeat (turn_gap) @(posedge clk); end
            for (i = 63; i >= 0; i = i - 1) send_bit_skew(ans[i], t_short, t_long);
            send_bit_skew(1'b1, t_short, t_long);
            pad_wire = 1;
            repeat (6000) @(posedge clk);
        end
    endtask

    // The real question: one byte and a stop bit, then the ten bytes of the answer
    task send_origin(input [15:0] btns, input [7:0] sx, input [7:0] sy);
        integer i;
        reg [79:0] ans;
        begin
            ans = {btns, sx, sy, 48'h808000000000};
            for (i = 7; i >= 0; i = i - 1) send_bit_skew(8'h41 >> i, 54, 162);
            send_bit_skew(1'b1, 54, 162);
            for (i = 79; i >= 0; i = i - 1) send_bit_skew(ans[i], 54, 162);
            send_bit_skew(1'b1, 54, 162);
            repeat (6000) @(posedge clk);
        end
    endtask

    task send_poll_full(input [15:0] btns, input [7:0] sx, input [7:0] sy,
                        input integer t_short, input integer t_long, input integer turn_gap);
        send_joybus(24'h400300, btns | 16'h0080, sx, sy, t_short, t_long, turn_gap);
    endtask

    task send_poll_skew(input [15:0] btns, input integer t_short, input integer t_long, input integer turn_gap);
        send_poll_full(btns, 8'd128, 8'd128, t_short, t_long, turn_gap);
    endtask

    task send_poll(input [15:0] btns);
        send_poll_full(btns, 8'd128, 8'd128, 54, 162, 0);
    endtask

    task send_stick(input [7:0] sx, input [7:0] sy);
        send_poll_full(16'h0000, sx, sy, 54, 162, 0);
    endtask

    // menu_view test instance (2-page 14 rows: 768x448 / 384x224 + top-left toast pill)
    reg half = 0;
    reg [11:0] h_active = 1920, vx = 0;
    reg [10:0] v_active = 1080, vy = 0;
    wire framed, ink;
    wire [1:0] kind;
    reg mv_open = 1, mv_asking = 0, mv_page = 0, mv_toast = 0, mv_saved = 0, mv_aud = 1, mv_32k = 0;
    reg [3:0] mv_line = 0;
    reg [1:0] mv_offered = 2;
    reg [3:0] mv_sec = 12;
    reg [2:0] mv_vul = 3'd5, mv_vur = 3'd3;
    menu_view #(.DELAY(39)) mv (
        clk, half, h_active, v_active, vx, vy,
        mv_open, mv_asking, mv_page, mv_toast, mv_saved, mv_line, mv_offered,
        1'b0, 2'd0, 2'd0, 3'd0, 1'b1, 1'b0, 1'b0, 3'd0, 3'd0,
        2'd0, 3'd0, 2'd0, 3'd0, 1'b0, 1'b0, 3'd0, mv_sec,
        1'b0, 1'b1, 1'b0, 1'b1, 1'b1, mv_aud, mv_32k, mv_vul, mv_vur,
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
            half = h_in; h_active = ha; v_active = va; mv_open = 1; mv_toast = 0;
            expect_x0 = (ha / 2) - (bw / 2);
            expect_y0 = (va / 2) - (bh / 2);
            hits_frame = 0; hits_ink = 0; hits_hdr = 0; hits_bdr = 0; first_x = -1;
            sy = expect_y0 + (h_in ? 8 : 16);
            vy = sy;
            vx = expect_x0 - 20;
            repeat (48) @(posedge clk);
            for (sx = expect_x0 - 20; sx < expect_x0 + bw + 48; sx = sx + 1) begin
                vx = sx;
                @(posedge clk);
                if (framed) begin
                    hits_frame = hits_frame + 1;
                    if (first_x < 0) first_x = sx - 38;
                    if (ink) hits_ink = hits_ink + 1;
                    if (kind == 2'd1) hits_hdr = hits_hdr + 1;
                    if (kind == 2'd3) hits_bdr = hits_bdr + 1;
                end
            end
            check(hits_frame == bw, tag);
            check(first_x == expect_x0, "menu_view exact DELAY=39 alignment");
            check(hits_ink > 0 && hits_hdr > 0 && hits_bdr > 0, "menu_view draws ink, header & border");
            if (first_x != expect_x0) $display("     got first_x=%0d expect=%0d hits=%0d", first_x, expect_x0, hits_frame);
        end
    endtask

    integer ink48, ink32, inkno, inkvu0, t_hits, t_ink, t_fx;
    task count_row12(output integer cnt);
        integer tx;
        begin
            vy = (1080 / 2) - 224 + 12 * 32 + 18; // dot_y = 4 (distinguishes '4'/'8', '3'/'2', 'N'/'O')
            vx = 0;
            repeat (48) @(posedge clk);
            cnt = 0;
            for (tx = (1920 / 2) - 384; tx < (1920 / 2) + 384 + 48; tx = tx + 1) begin
                vx = tx; @(posedge clk);
                if (framed && ink) cnt = cnt + 1;
            end
        end
    endtask

    initial begin
        repeat (10) @(posedge clk);
        reset = 0;
        repeat (5) @(posedge clk);

        // 1. Verify legacy L+R+Z is IGNORED; L+R+X+Y+D-pad quick hotkeys work & fire toast!
        send_poll(16'h0071);
        send_poll(16'h0072);
        check(open == 1'b0 && wide == 1'b0 && edge_mode == 2'd0, "L+R+Z (Melee/Swiss IGR) does NOT trigger");
        send_joybus(24'h400300, 16'h4C61, 8'd128, 8'd128, 54, 162, 0);
        check(wide == 1'b0, "ERRLATCH frame rejected");
        send_poll(16'h0C61); // L+R+X+Y + Left -> wide=1
        send_poll(16'h0C62); // L+R+X+Y + Right -> edge=1
        send_poll(16'h0C64); // L+R+X+Y + Down -> scan=1
        send_poll(16'h0C68); // L+R+X+Y + Up -> mask=1
        repeat (10) @(posedge clk);
        check(open == 1'b0 && wide == 1'b1 && edge_mode == 2'd1 && scan_mode == 2'd1 && mask_mode == 2'd1 && toast == 1'b1,
              "L+R+X+Y+D-pad quick hotkeys work and trigger toast");
        send_poll(16'h0000);
        reset = 1; repeat (5) @(posedge clk); reset = 0; repeat (5) @(posedge clk);

        // 2. Hold L+R+X+Y across SECOND clocks to open menu (Page 0)
        send_poll(16'h0C60);
        repeat (4) begin
            repeat (SECOND / 4) @(posedge clk);
            send_poll(16'h0C60);
        end
        repeat (200) @(posedge clk);
        check(open == 1'b1 && page == 1'b0 && line == 4'd0 && pad_seen == 1'b1, "L+R+X+Y opens menu Page 0 & pad_seen=1");

        // 3. Test all 10 lines of Page 0 (0 SCREEN .. 9 OK)
        send_poll(16'h0002); check(offered == 2'd2 && res == 2'd1, "line 0 SCREEN: 1440p offered");
        send_poll(16'h0004); send_poll(16'h0100); check(line == 4'd1 && wide == 1'b1, "line 1 ASPECT: 16:9");
        send_poll(16'h0004); send_poll(16'h0100); send_poll(16'h0000); send_poll(16'h0100);
        check(line == 4'd2 && edge_mode == 2'd2, "line 2 EDGES: CRISP");
        send_poll(16'h0004); send_poll(16'h0100); send_poll(16'h0000); send_poll(16'h0100);
        check(line == 4'd3 && scan_mode == 2'd2, "line 3 SCAN: MED");
        send_poll(16'h0004); send_poll(16'h0100); send_poll(16'h0000); send_poll(16'h0100);
        check(line == 4'd4 && mask_mode == 2'd2, "line 4 MASK: SLOT");
        send_poll(16'h0004); send_poll(16'h0100); check(line == 4'd5 && deint_ela == 1'b1, "line 5 DEINT: ELA");
        send_poll(16'h0004); send_poll(16'h0100); check(line == 4'd6 && tv_range == 1'b1, "line 6 RANGE: TV LIM");
        send_poll(16'h0004); send_poll(16'h0100); check(line == 4'd7 && hdmi_mode == 2'd1, "line 7 HDMI: ALLM");
        send_poll(16'h0004); send_poll(16'h0100); send_poll(16'h0000); send_poll(16'h0100);
        send_poll(16'h0000); send_poll(16'h0100);
        check(line == 4'd8 && test_pat == 3'd3, "line 8 TEST: PLUGE");
        send_poll(16'h0004); send_poll(16'h0100);
        check(line == 4'd9 && res == 2'd2 && asking == 1'b1 && seconds == 4'd15, "line 9 OK applies 1440p & asks 15s");

        // 4. Auto-revert after 15s + disconnect watchdog
        repeat (SECOND * 16) @(posedge clk);
        check(res == 2'd1 && asking == 1'b0 && offered == 2'd1, "Auto-reverts to 1080p after 15s");
        check(pad_seen == 1'b0 && dut.buttons == 16'd0, "Disconnect watchdog clears buttons & pad_seen");

        // 5. 0x41 Origin stick-drift auto-calibration + analog stick navigation
        send_origin(16'h0080, 8'd128, 8'd148);
        send_stick(8'd128, 8'd196);
        check(line == 4'd9, "0x41 Origin stick drift neutral (center=148, y=196)");
        send_stick(8'd128, 8'd210); send_stick(8'd128, 8'd148);
        check(line == 4'd8, "Analog stick UP moves line 9 -> 8");
        send_stick(8'd128, 8'd80);  send_stick(8'd128, 8'd148);
        check(line == 4'd9, "Analog stick DOWN moves line 8 -> 9");

        // 6. Universal Joybus stress: +25%, -25%+turnaround, 2-clk EMI glitch
        send_poll_skew(16'h0000, 68, 202, 0);
        send_poll_skew(16'h0008, 68, 202, 0);
        check(line == 4'd8 && pad_seen == 1'b1, "Joybus +25% slow clock accepted");
        send_poll_skew(16'h0000, 40, 121, 0);
        send_poll_skew(16'h0008, 40, 121, 108);
        check(line == 4'd7, "Joybus -25% fast clock + turnaround accepted");
        pad_wire = 0; repeat (2) @(posedge clk); pad_wire = 1;
        repeat (2000) @(posedge clk);
        check(line == 4'd7 && pad_seen == 1'b1, "2-clock EMI glitch rejected");

        // 6b. Switch to Page 1 with R (16'h0020) and verify PRESET 1-click + manual CUSTOM + COLOR..SAVE + R back
        send_poll(16'h0020); send_poll(16'h0000);
        check(page == 1'b1 && line == 4'd0, "R switches OSD to Page 1 line 0 (PRESET)");
        send_poll(16'h0100); send_poll(16'h0000); // PRESET -> 1 (HD PURE)
        send_poll(16'h0100); send_poll(16'h0000); // PRESET -> 2 (HD CRISP)
        send_poll(16'h0100); send_poll(16'h0000); // PRESET -> 3 (CRT PVM)
        check(preset == 3'd3 && edge_mode == 2'd2 && scan_mode == 2'd2 && mask_mode == 3'd1 && color_prof == 3'd1,
              "PRESET 3 (CRT PVM) applies edge=CRISP, scan=MED, mask=GRILLE, color=CRT2.4 in 1 click");
        send_poll(16'h0100); send_poll(16'h0000); // PRESET -> 4
        send_poll(16'h0100); send_poll(16'h0000); // PRESET -> 5
        send_poll(16'h0100); send_poll(16'h0000); // PRESET -> 6
        send_poll(16'h0100); send_poll(16'h0000); // PRESET -> 7 (HD RAISR)
        check(preset == 3'd7 && edge_mode == 2'd3 && scan_mode == 2'd0 && mask_mode == 3'd0 && color_prof == 3'd0,
              "PRESET 7 (HD RAISR) applies edge=ULTRA/RAISR, neutral color in 1 click");
        send_poll(16'h0100); send_poll(16'h0000); // PRESET wraps 7 -> 1 (HD PURE)
        send_poll(16'h0100); send_poll(16'h0000); // PRESET -> 2 (HD ULTRA)
        send_poll(16'h0100); send_poll(16'h0000); // PRESET -> 3 (CRT PVM, color=1)
        check(preset == 3'd3 && color_prof == 3'd1, "PRESET wraps 7 -> 1 -> 2 -> 3 cleanly");
        send_poll(16'h0004); send_poll(16'h0000); // line 1 COLOR
        send_poll(16'h0100); send_poll(16'h0000); // COLOR -> 2 (resets preset to 0 CUSTOM)
        send_poll(16'h0004); send_poll(16'h0000); // line 2 ZOOM
        send_poll(16'h0100); send_poll(16'h0000); // ZOOM -> 1
        send_poll(16'h0004); send_poll(16'h0000); // line 3 MATRIX
        send_poll(16'h0100); send_poll(16'h0000); // MATRIX -> BT.709
        send_poll(16'h0004); send_poll(16'h0000); // line 4 AUDIO
        send_poll(16'h0100); send_poll(16'h0000); // AUDIO -> SWAP
        send_poll(16'h0004); send_poll(16'h0000); // line 5 GAIN
        send_poll(16'h0100); send_poll(16'h0000); // GAIN -> +3 dB
        send_poll(16'h0004); send_poll(16'h0000); // line 6 I2S
        send_poll(16'h0100); send_poll(16'h0000); // I2S -> 1
        send_poll(16'h0004); send_poll(16'h0000); // line 7 AUTO PROF
        send_poll(16'h0100); send_poll(16'h0000); // AUTO PROF -> 1
        send_poll(16'h0004); send_poll(16'h0000); // line 8 SAVE
        send_poll(16'h0100); send_poll(16'h0000); // trigger Flash save
        check(preset == 3'd0 && color_prof == 3'd2 && zoom_mode == 3'd1 && bt709 == 1'b1 && aud_route == 2'd1
              && aud_gain == 3'd1 && i2s_delay == 1'b1 && auto_prof == 1'b1 && saw_save_req && !flash_saved,
              "Page 1 manual tweak resets CUSTOM + controls COLOR/ZOOM/MATRIX/AUDIO/GAIN/I2S/AUTO_PROF/SAVE");
        send_poll(16'h0020); send_poll(16'h0000); // R toggles back to Page 0
        check(page == 1'b0 && line == 4'd0, "R toggles Page 1 back to Page 0 line 0");

        // 7. 30s OSD inactivity auto-hide
        repeat (SECOND * 31) @(posedge clk);
        check(open == 1'b0, "OSD auto-hides after 30s inactivity");

        // 7b. Mode-change toast (input_mode changes after shown_54 armed)
        input_mode = 3'b000; repeat (20) @(posedge clk);
        check(toast == 1'b1, "Mode-change triggers 2s toast HUD");
        repeat (SECOND * 3) @(posedge clk);
        check(toast == 1'b0, "Toast HUD auto-hides after 2s");

        // 8. Board button opens menu + L+R+X+Y closes it
        board = 2'b01; repeat (SECOND / 100) @(posedge clk);
        board = 2'b00; repeat (SECOND / 100) @(posedge clk);
        check(open == 1'b1, "Board button opens menu");
        send_poll(16'h0C60);
        repeat (4) begin repeat (SECOND / 4) @(posedge clk); send_poll(16'h0C60); end
        repeat (200) @(posedge clk);
        check(open == 1'b0, "L+R+X+Y hold closes open menu");

        // 9. Confirm 720p apply + B cancel, then confirm 1440p + A
        board = 2'b01; repeat (SECOND / 100) @(posedge clk);
        board = 2'b00; repeat (SECOND / 100) @(posedge clk);
        send_poll(16'h0001); send_poll(16'h0000);
        repeat (9) begin send_poll(16'h0004); send_poll(16'h0000); end
        send_poll(16'h0100); send_poll(16'h0000);
        check(res == 2'd0 && asking == 1'b1, "Applies 720p and asks");
        send_poll(16'h0200); send_poll(16'h0000);
        check(res == 2'd1 && asking == 1'b0, "B cancels back to 1080p");

        repeat (9) begin send_poll(16'h0008); send_poll(16'h0000); end
        send_poll(16'h0002); send_poll(16'h0000);
        repeat (9) begin send_poll(16'h0004); send_poll(16'h0000); end
        send_poll(16'h0100); send_poll(16'h0000);
        send_poll(16'h0100); send_poll(16'h0000);
        check(res == 2'd2 && asking == 1'b0 && open == 1'b0, "A confirms 1440p and closes");

        // 10. 14-row menu_view geometry & DELAY=39 alignment on all 3 resolutions (384x224 / 768x448)
        check_view(1'b1, 12'd1280, 11'd720,  12'd384, 11'd224, "menu_view 720p 14-row box");
        check_view(1'b0, 12'd1920, 11'd1080, 12'd768, 11'd448, "menu_view 1080p 14-row box");
        check_view(1'b0, 12'd1920, 11'd1440, 12'd768, 11'd448, "menu_view 1440p 14-row box");

        // Selected row tag (line 0 => row 2)
        half = 0; h_active = 1920; v_active = 1080; mv_line = 4'd0; mv_open = 1; mv_page = 0;
        vy = (1080 / 2) - 224 + 2 * 32 + 16; vx = (1920 / 2);
        repeat (48) @(posedge clk);
        check(framed && kind == 2'd2, "menu_view emits selected row kind=2");

        // Telemetry row 12 AUD:48 vs AUD:32 vs AUD:NO + VU bars
        mv_aud = 1; mv_32k = 0; mv_vul = 3'd5; mv_vur = 3'd3; repeat (10) @(posedge clk); count_row12(ink48);
        mv_aud = 1; mv_32k = 1; repeat (10) @(posedge clk); count_row12(ink32);
        mv_aud = 0; mv_32k = 0; repeat (10) @(posedge clk); count_row12(inkno);
        mv_aud = 1; mv_32k = 0; mv_vul = 3'd0; mv_vur = 3'd0; repeat (10) @(posedge clk); count_row12(inkvu0);
        check(ink48 > 50 && ink32 > 50 && inkno > 50 && ink48 != ink32 && ink48 != inkno && inkvu0 != ink48,
              "menu_view draws telemetry row 12 AUD:48/32/NO + VU bars");

        // Toast pill geometry at 1080p (384x32 at x=32, y=32, DELAY=39)
        mv_open = 0; mv_toast = 1; half = 0; h_active = 1920; v_active = 1080;
        vy = 32 + 16; vx = 0; t_hits = 0; t_ink = 0; t_fx = -1;
        repeat (48) @(posedge clk);
        begin : toast_chk
            integer tx;
            for (tx = 0; tx < 500; tx = tx + 1) begin
                vx = tx; @(posedge clk);
                if (framed) begin
                    t_hits = t_hits + 1;
                    if (t_fx < 0) t_fx = tx - 38;
                    if (ink) t_ink = t_ink + 1;
                end
            end
        end
        check(t_hits == 384 && t_fx == 32 && t_ink > 10, "menu_view toast pill exact 384px at x=32 DELAY=39");

        // Page 1 menu_view smoke test (non-empty ink on row 2 COLOR)
        mv_open = 1; mv_toast = 0; mv_page = 1; mv_line = 4'd0;
        vy = (1080 / 2) - 224 + 2 * 32 + 16;
        begin : p1_chk
            integer tx, p1_ink;
            p1_ink = 0;
            for (tx = (1920 / 2) - 384; tx < (1920 / 2) + 384; tx = tx + 1) begin
                vx = tx; @(posedge clk);
                if (framed && ink) p1_ink = p1_ink + 1;
            end
            check(p1_ink > 50, "menu_view Page 1 renders COLOR row & Bank 1 value");
        end

        if (fail != 0) $display("FAIL %0d checks", fail);
        else $display("ALL MENU CHECKS PASSED");
        $finish;
    end
endmodule
