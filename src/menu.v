// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
// Settings & 8-line menu living in the console's 54 MHz clock (never stops during PLL switches).
// Lines: 0 SCREEN, 1 ASPECT, 2 EDGES, 3 SCAN, 4 DEINT, 5 RANGE, 6 TEST, 7 OK.
// Controller: L+R+Z for 1 s opens, Up/Down selects, Left/Right changes, A on OK applies, B exits.
// Board buttons: S1 opens/moves down, S2 changes/applies. 15 s auto-revert guards new resolutions.
module menu #(
    parameter SECOND = 54_000_000
) (
    input  wire       clk54,
    input  wire       reset,
    input  wire [1:0] first_resolution, // 0: 720p, 1: 1080p, 2: 1440p
    input  wire [1:0] first_edge,       // 0: SHARP, 1: SMOOTH, 2: CRISP
    input  wire       first_wide,
    input  wire [1:0] first_scan,
    input  wire       first_deint,
    input  wire       first_tv_range,
    input  wire [1:0] first_test_pat,
    input  wire       pad_wire,
    input  wire [1:0] board,            // 1 when pressed: next, change
    output reg  [1:0] resolution,       // 0: 1280x720, 1: 1920x1080, 2: 1920x1440
    output reg        wide,             // 0: 4:3, 1: 16:9
    output reg  [1:0] edge_mode,        // 0: SHARP, 1: SMOOTH, 2: CRISP
    output reg  [1:0] scan_mode,        // 0: OFF, 1: LOW, 2: MED, 3: HIGH
    output reg        deint_ela,        // 0: BOB, 1: ELA
    output reg        tv_range,         // 0: FULL, 1: TV LIM
    output reg  [1:0] test_pat,         // 0: OFF, 1: BARS, 2: GRID
    output reg        open,
    output reg        asking,           // "keep it?"
    output reg  [2:0] line,             // 0..7
    output reg  [1:0] offered,          // resolution written in the menu
    output reg  [3:0] seconds,          // left to answer
    output reg        pad_seen,         // 1 while pad replies arrive
    output reg        cfg_tog           // toggles whenever any output changes (atomic CDC)
);
    localparam UP = 0, DOWN = 1, LEFT = 2, RIGHT = 3, YES = 4, NO = 5;
    wire [15:0] buttons;
    wire        answered, pad_connected;
    pad #(.SECOND(SECOND)) pad (clk54, pad_wire, buttons, answered, pad_connected);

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
    wire [5:0] keys  = {buttons[9], buttons[8], buttons[1], buttons[0], buttons[2], buttons[3]};
    reg  [5:0] keys_before;
    reg  [1:0] held_before;
    reg  [5:0] press;
    reg        next, change;
    reg [25:0] combo_time, tick;
    reg        combo_done;
    reg  [1:0] previous;
    reg  [22:0] prev_cfg;
    wire [22:0] cur_cfg = {resolution, wide, edge_mode, scan_mode, deint_ela, tv_range, test_pat,
                           open, asking, line, offered, seconds, pad_seen};
    always @(posedge clk54) begin
        pad_seen    <= pad_connected;
        keys_before <= keys;
        held_before <= held;
        press       <= keys & ~keys_before;
        next        <= held[0] && !held_before[0];
        change      <= held[1] && !held_before[1];
        combo_done  <= 1'b0;
        if (!combo) combo_time <= 0;
        else if (combo_time != SECOND) begin
            combo_time <= combo_time + 26'd1;
            combo_done <= combo_time == SECOND - 1;
        end

        tick <= tick == SECOND - 1 ? 26'd0 : tick + 26'd1;
        prev_cfg <= cur_cfg;
        if (reset) begin
            resolution <= first_resolution; previous <= first_resolution; offered <= first_resolution;
            wide       <= first_wide;
            edge_mode  <= first_edge;
            scan_mode  <= first_scan;
            deint_ela  <= first_deint;
            tv_range   <= first_tv_range;
            test_pat   <= first_test_pat;
            open <= 1'b0; asking <= 1'b0; line <= 3'd0; seconds <= 4'd0;
            press <= 6'd0; next <= 1'b0; change <= 1'b0; combo_time <= 26'd0;
            pad_seen <= 1'b0; cfg_tog <= 1'b0;
        end else begin
            if (cur_cfg != prev_cfg) cfg_tog <= !cfg_tog;
            if (asking) begin
                if (press[YES] || change) begin
                    asking <= 1'b0; open <= 1'b0;
                end else if (press[NO] || next || (tick == SECOND - 1 && seconds == 4'd1)) begin
                    asking <= 1'b0; resolution <= previous; offered <= previous;
                end else if (tick == SECOND - 1)
                    seconds <= seconds - 4'd1;
            end else if (!open) begin
                if (combo_done || next) begin open <= 1'b1; line <= 3'd0; offered <= resolution; end
            end else begin
                if (press[UP])                line <= line == 3'd0 ? 3'd7 : line - 3'd1;
                else if (press[DOWN] || next) line <= line == 3'd7 ? 3'd0 : line + 3'd1;
                else if (press[NO])           open <= 1'b0;
                else case (line)
                    3'd0: begin // SCREEN
                        if (press[RIGHT] || change) offered <= offered == 2'd2 ? 2'd0 : offered + 2'd1;
                        else if (press[LEFT])       offered <= offered == 2'd0 ? 2'd2 : offered - 2'd1;
                        else if (press[YES])        line <= 3'd7;
                    end
                    3'd1: if (press[RIGHT] || press[LEFT] || press[YES] || change) wide <= !wide;
                    3'd2: begin // EDGES
                        if (press[RIGHT] || press[YES] || change) edge_mode <= edge_mode == 2'd2 ? 2'd0 : edge_mode + 2'd1;
                        else if (press[LEFT])                     edge_mode <= edge_mode == 2'd0 ? 2'd2 : edge_mode - 2'd1;
                    end
                    3'd3: begin // SCAN
                        if (press[RIGHT] || press[YES] || change) scan_mode <= scan_mode + 2'd1;
                        else if (press[LEFT])                     scan_mode <= scan_mode - 2'd1;
                    end
                    3'd4: if (press[RIGHT] || press[LEFT] || press[YES] || change) deint_ela <= !deint_ela;
                    3'd5: if (press[RIGHT] || press[LEFT] || press[YES] || change) tv_range  <= !tv_range;
                    3'd6: begin // TEST
                        if (press[RIGHT] || press[YES] || change) test_pat <= test_pat == 2'd2 ? 2'd0 : test_pat + 2'd1;
                        else if (press[LEFT])                     test_pat <= test_pat == 2'd0 ? 2'd2 : test_pat - 2'd1;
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
