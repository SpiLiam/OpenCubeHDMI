// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
// Settings & 10-line menu living in the console's 54 MHz clock (never stops during PLL switches).
// Lines: 0 SCREEN, 1 ASPECT, 2 EDGES, 3 SCAN, 4 MASK, 5 DEINT, 6 RANGE, 7 HDMI, 8 TEST, 9 OK.
// Controller: L+R+Z for 1 s opens/closes, L+R+Z+D-pad quick hotkeys, D-pad/analog stick selects/changes,
// A on OK applies, B exits. 30 s inactivity auto-hide; 15 s auto-revert guards new resolutions.
// Board buttons: S1 opens/moves down, S2 changes/applies.
module menu #(
    parameter SECOND = 54_000_000
) (
    input  wire       clk54,
    input  wire       reset,
    input  wire [1:0] first_resolution, // 0: 720p, 1: 1080p, 2: 1440p
    input  wire [1:0] first_edge,       // 0: SHARP, 1: SMOOTH, 2: CRISP
    input  wire       first_wide,
    input  wire [1:0] first_scan,
    input  wire [1:0] first_mask,       // 0: OFF, 1: GRILLE, 2: SLOT, 3: SHADOW
    input  wire       first_deint,
    input  wire       first_tv_range,
    input  wire [1:0] first_hdmi,       // 0: GAME, 1: ALLM, 2: DVI
    input  wire [2:0] first_test_pat,   // 0: OFF, 1: BARS, 2: GRID, 3: PLUGE, 4: CHECK
    input  wire       pad_wire,
    input  wire [1:0] board,            // 1 when pressed: next, change
    output reg  [1:0] resolution,       // 0: 1280x720, 1: 1920x1080, 2: 1920x1440
    output reg        wide,             // 0: 4:3, 1: 16:9
    output reg  [1:0] edge_mode,        // 0: SHARP, 1: SMOOTH, 2: CRISP
    output reg  [1:0] scan_mode,        // 0: OFF, 1: LOW, 2: MED, 3: HIGH
    output reg  [1:0] mask_mode,        // 0: OFF, 1: GRILLE, 2: SLOT, 3: SHADOW
    output reg        deint_ela,        // 0: BOB, 1: ELA
    output reg        tv_range,         // 0: FULL, 1: TV LIM
    output reg  [1:0] hdmi_mode,        // 0: GAME, 1: ALLM, 2: DVI
    output reg  [2:0] test_pat,         // 0: OFF, 1: BARS, 2: GRID, 3: PLUGE, 4: CHECK
    output reg        open,
    output reg        asking,           // "keep it?"
    output reg  [3:0] line,             // 0..9
    output reg  [1:0] offered,          // resolution written in the menu
    output reg  [3:0] seconds,          // left to answer
    output reg        pad_seen,         // 1 while pad replies arrive
    output reg        cfg_tog           // toggles atomically (>=4 clk54 apart) whenever any output changes
);
    localparam UP = 0, DOWN = 1, LEFT = 2, RIGHT = 3, YES = 4, NO = 5;
    wire [15:0] buttons;
    wire [3:0]  stick_dir;
    wire        answered, pad_connected;
    pad #(.SECOND(SECOND)) pad (clk54, pad_wire, buttons, stick_dir, answered, pad_connected);

    // Independent 5 ms debounce counters for board[0] (next) and board[1] (change).
    reg [1:0]  board0, board1, held;
    reg [18:0] settle0, settle1;
    always @(posedge clk54) begin
        board0 <= board; board1 <= board0;
        if (reset) begin
            held <= 2'b00; settle0 <= 19'd0; settle1 <= 19'd0;
        end else begin
            if (board1[0] == held[0]) settle0 <= 19'd0;
            else begin
                settle0 <= settle0 + 19'd1;
                if (settle0 >= SECOND / 200) begin held[0] <= board1[0]; settle0 <= 19'd0; end
            end
            if (board1[1] == held[1]) settle1 <= 19'd0;
            else begin
                settle1 <= settle1 + 19'd1;
                if (settle1 >= SECOND / 200) begin held[1] <= board1[1]; settle1 <= 19'd0; end
            end
        end
    end

    wire       combo = buttons[6] && buttons[5] && buttons[4];
    // Combine analog stick with D-pad only while the menu is open (order: {UP, DOWN, RIGHT, LEFT}).
    wire [3:0] nav_dir = open ? ({buttons[3], buttons[2], buttons[1], buttons[0]} | stick_dir)
                              :  {buttons[3], buttons[2], buttons[1], buttons[0]};
    wire [5:0] keys  = {buttons[9], buttons[8], nav_dir[1:0], nav_dir[2], nav_dir[3]};
    // Map: keys[5]=YES(A), [4]=NO(B), [3]=RIGHT, [2]=LEFT, [1]=DOWN, [0]=UP
    reg  [5:0] keys_before;
    reg  [1:0] held_before;
    reg  [5:0] press;
    reg        next, change;
    reg [25:0] combo_time, tick;
    reg [4:0]  inact_sec;
    reg        combo_done, combo_used;
    reg  [1:0] previous;
    reg  [1:0] cdc_hold;
    reg  [28:0] prev_cfg;
    wire [28:0] cur_cfg = {resolution, wide, edge_mode, scan_mode, mask_mode, deint_ela, tv_range, hdmi_mode,
                           test_pat, open, asking, line, offered, seconds, pad_seen};
    wire any_activity = (|press) || next || change;
    always @(posedge clk54) begin
        pad_seen    <= pad_connected;
        keys_before <= keys;
        held_before <= held;
        press       <= keys & ~keys_before;
        next        <= held[0] && !held_before[0];
        change      <= held[1] && !held_before[1];
        combo_done  <= 1'b0;
        if (!combo) begin
            combo_time <= 26'd0;
            combo_used <= 1'b0;
        end else if (!combo_used && combo_time != SECOND) begin
            combo_time <= combo_time + 26'd1;
            combo_done <= combo_time == SECOND - 1;
        end

        tick <= tick == SECOND - 1 ? 26'd0 : tick + 26'd1;
        if (reset) begin
            resolution <= first_resolution; previous <= first_resolution; offered <= first_resolution;
            wide       <= first_wide;
            edge_mode  <= first_edge;
            scan_mode  <= first_scan;
            mask_mode  <= first_mask;
            deint_ela  <= first_deint;
            tv_range   <= first_tv_range;
            hdmi_mode  <= first_hdmi;
            test_pat   <= first_test_pat;
            open <= 1'b0; asking <= 1'b0; line <= 4'd0; seconds <= 4'd0;
            press <= 6'd0; next <= 1'b0; change <= 1'b0;
            combo_time <= 26'd0; combo_used <= 1'b0; tick <= 26'd0; inact_sec <= 5'd0;
            pad_seen <= 1'b0; cfg_tog <= 1'b0; cdc_hold <= 2'd0;
            prev_cfg <= 29'd0;
        end else begin
            // Hold-off >= 4 clk54 cycles before toggling cfg_tog prevents multi-bit CDC tearing.
            if (cdc_hold != 2'd0)
                cdc_hold <= cdc_hold - 2'd1;
            else if (cur_cfg != prev_cfg) begin
                prev_cfg <= cur_cfg;
                cfg_tog  <= !cfg_tog;
                cdc_hold <= 2'd3;
            end

            if (asking) begin
                inact_sec <= 5'd0;
                if (press[YES] || change) begin
                    asking <= 1'b0; open <= 1'b0;
                end else if (press[NO] || next || (tick == SECOND - 1 && seconds == 4'd1)) begin
                    asking <= 1'b0; resolution <= previous; offered <= previous;
                end else if (tick == SECOND - 1)
                    seconds <= seconds - 4'd1;
            end else if (!open) begin
                inact_sec <= 5'd0;
                // Quick GameCube-safe hotkeys while OSD is closed: L+R+Z + D-pad
                if (combo && press[LEFT])       begin wide <= !wide; combo_time <= 26'd0; combo_used <= 1'b1; end
                else if (combo && press[RIGHT]) begin edge_mode <= edge_mode == 2'd2 ? 2'd0 : edge_mode + 2'd1; combo_time <= 26'd0; combo_used <= 1'b1; end
                else if (combo && press[DOWN])  begin scan_mode <= scan_mode + 2'd1; combo_time <= 26'd0; combo_used <= 1'b1; end
                else if (combo && press[UP])    begin mask_mode <= mask_mode + 2'd1; combo_time <= 26'd0; combo_used <= 1'b1; end
                else if (combo_done || next)    begin open <= 1'b1; line <= 4'd0; offered <= resolution; combo_used <= 1'b1; end
            end else begin
                if (any_activity) inact_sec <= 5'd0;
                else if (tick == SECOND - 1) begin
                    if (inact_sec == 5'd29) begin open <= 1'b0; inact_sec <= 5'd0; end
                    else inact_sec <= inact_sec + 5'd1;
                end

                if (combo_done)               begin open <= 1'b0; combo_used <= 1'b1; end
                else if (press[UP])           line <= line == 4'd0 ? 4'd9 : line - 4'd1;
                else if (press[DOWN] || next) line <= line == 4'd9 ? 4'd0 : line + 4'd1;
                else if (press[NO])           open <= 1'b0;
                else case (line)
                    4'd0: begin // SCREEN
                        if (press[RIGHT] || change) offered <= offered == 2'd2 ? 2'd0 : offered + 2'd1;
                        else if (press[LEFT])       offered <= offered == 2'd0 ? 2'd2 : offered - 2'd1;
                        else if (press[YES])        line <= 4'd9;
                    end
                    4'd1: if (press[RIGHT] || press[LEFT] || press[YES] || change) wide <= !wide;
                    4'd2: begin // EDGES
                        if (press[RIGHT] || press[YES] || change) edge_mode <= edge_mode == 2'd2 ? 2'd0 : edge_mode + 2'd1;
                        else if (press[LEFT])                     edge_mode <= edge_mode == 2'd0 ? 2'd2 : edge_mode - 2'd1;
                    end
                    4'd3: begin // SCAN
                        if (press[RIGHT] || press[YES] || change) scan_mode <= scan_mode + 2'd1;
                        else if (press[LEFT])                     scan_mode <= scan_mode - 2'd1;
                    end
                    4'd4: begin // MASK
                        if (press[RIGHT] || press[YES] || change) mask_mode <= mask_mode + 2'd1;
                        else if (press[LEFT])                     mask_mode <= mask_mode - 2'd1;
                    end
                    4'd5: if (press[RIGHT] || press[LEFT] || press[YES] || change) deint_ela <= !deint_ela;
                    4'd6: if (press[RIGHT] || press[LEFT] || press[YES] || change) tv_range  <= !tv_range;
                    4'd7: begin // HDMI
                        if (press[RIGHT] || press[YES] || change) hdmi_mode <= hdmi_mode == 2'd2 ? 2'd0 : hdmi_mode + 2'd1;
                        else if (press[LEFT])                     hdmi_mode <= hdmi_mode == 2'd0 ? 2'd2 : hdmi_mode - 2'd1;
                    end
                    4'd8: begin // TEST
                        if (press[RIGHT] || press[YES] || change) test_pat <= test_pat == 3'd4 ? 3'd0 : test_pat + 3'd1;
                        else if (press[LEFT])                     test_pat <= test_pat == 3'd0 ? 3'd4 : test_pat - 3'd1;
                    end
                    default: if (press[YES] || change) begin // OK
                        if (offered == resolution) open <= 1'b0;
                        else begin
                            previous <= resolution; resolution <= offered;
                            asking <= 1'b1; seconds <= 4'd15; tick <= 26'd0;
                        end
                    end
                endcase
            end
        end
    end
endmodule
