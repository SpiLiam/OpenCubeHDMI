// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
// Settings & 2-page 10-line menu living in the console's 54 MHz clock (never stops during PLL switches).
// Page 0: 0 SCREEN, 1 ASPECT, 2 EDGES, 3 SCAN, 4 MASK, 5 DEINT, 6 RANGE, 7 HDMI, 8 TEST, 9 OK.
// Page 1: 0 COLOR, 1 ZOOM, 2 MATRIX, 3 AUDIO, 4 GAIN, 5 I2S, 6 AUTO PROF, 7 SAVE, 8 DEFAULTS, 9 BACK.
// Controller: L+R+X+Y (1 s) opens/closes, L+R+X+Y+D-pad quick hotkeys, L/R/Z switches page inside menu,
// L+R+X+Y+Start (3 s) or S2 at boot factory-resets. 30 s inactivity auto-hide; 15 s auto-revert guards new resolutions.
// Integrates Flash persistence (80-bit load/save), per-mode auto-profiles, 2 s mode-change toast, and UART commands.
module menu #(
    parameter SECOND = 54_000_000
) (
    input  wire        clk54,
    input  wire        reset,
    input  wire [1:0]  first_resolution, // 0: 720p, 1: 1080p, 2: 1440p
    input  wire [1:0]  first_edge,       // 0: SHARP, 1: SMOOTH, 2: CRISP
    input  wire        first_wide,
    input  wire [1:0]  first_scan,
    input  wire [2:0]  first_mask,       // 0: OFF, 1: GRILLE, 2: SLOT, 3: SHADOW, 4: RGB 3PX, 5: LCD GRID
    input  wire        first_deint,
    input  wire        first_tv_range,
    input  wire        first_bt709,
    input  wire [2:0]  first_color_prof, // 0..7
    input  wire [2:0]  first_zoom,       // 0..3
    input  wire [1:0]  first_hdmi,       // 0: GAME, 1: ALLM, 2: DVI
    input  wire [2:0]  first_test_pat,   // 0: OFF, 1: BARS, 2: GRID, 3: PLUGE, 4: CHECK
    input  wire [1:0]  first_aud_route,  // 0: STEREO, 1: SWAP, 2: MONO, 3: MUTE
    input  wire [2:0]  first_aud_gain,   // 0: 0dB, 1:+3, 2:+6, 3:+9, 4:+12, 5:-3, 6:-6, 7:-12
    input  wire        first_i2s_delay,
    input  wire        pad_wire,
    input  wire [1:0]  board,            // 1 when pressed: next (S1), change (S2)
    input  wire [2:0]  input_mode,       // {pal, fast, interlaced} synced in clk54
    input  wire        shown_54,         // synced in clk54 (used to arm mode-change toast)
    // Flash persistence handshake (clk54)
    input  wire        flash_load_valid,
    input  wire [79:0] flash_load_data,
    input  wire        flash_save_done,
    // UART command strobe (clk54)
    input  wire        uart_cmd_stb,
    input  wire [7:0]  uart_cmd_id,
    input  wire [3:0]  uart_cmd_val,
    // Atomic frozen CDC outputs (via prev_cfg / cfg_tog)
    output wire [1:0]  resolution,
    output wire        wide,
    output wire [1:0]  edge_mode,
    output wire [1:0]  scan_mode,
    output wire [2:0]  mask_mode,
    output wire        deint_ela,
    output wire        tv_range,
    output wire        bt709,
    output wire [2:0]  color_prof,
    output wire [2:0]  zoom_mode,
    output wire [1:0]  hdmi_mode,
    output wire [2:0]  test_pat,
    output wire [1:0]  aud_route,
    output wire [2:0]  aud_gain,
    output wire        i2s_delay,
    output wire        auto_prof,
    output wire [2:0]  preset,
    output wire        open,
    output wire        asking,
    output wire        page,
    output wire        toast,
    output wire        flash_saved,
    output wire [3:0]  line,
    output wire [1:0]  offered,
    output wire [3:0]  seconds,
    output wire        pad_seen,
    // Flash save request (clk54)
    output reg         flash_save_req,
    output wire [79:0] flash_save_data,
    output reg         cfg_tog
);
    localparam UP = 0, DOWN = 1, LEFT = 2, RIGHT = 3, YES = 4, NO = 5;
    wire [15:0] buttons;
    wire [3:0]  stick_dir;
    wire        answered, pad_connected;
    pad #(.SECOND(SECOND)) pad (clk54, pad_wire, buttons, stick_dir, answered, pad_connected);

    // Independent 5 ms debounce counters for board[0] (S1 next) and board[1] (S2 change).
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

    // Internal working regs (never exported directly to clk domain -> zero CDC tearing!).
    reg [1:0]  res_r, edge_r, scan_r, hdmi_r, aroute_r, offered_r;
    reg [2:0]  mask_r, color_r, zoom_r, pat_r, again_r, preset_r;
    reg [3:0]  line_r, seconds_r;
    reg        wide_r, deint_r, tv_r, bt709_r, i2s_r, auto_prof_r;
    reg        open_r, open_prev, asking_r, page_r, toast_r, flash_saved_r, pad_seen_r;
    reg [10:0] prof0, prof1, prof2; // {edge[1:0], scan[1:0], mask[2:0], deint, zoom[2:0]}

    // Exact GCVideo-standard L+R+X+Y combo avoids F-Zero GX / Melee / Swiss IGR (L+R+Z) collisions.
    wire       combo = buttons[11] && buttons[10] && buttons[6] && buttons[5]
                    && !buttons[12] && !buttons[9] && !buttons[8] && !buttons[4];
    wire       rst_combo = buttons[11] && buttons[10] && buttons[6] && buttons[5] && buttons[12];
    wire [2:0] sh_keys = {buttons[6], buttons[5], buttons[4]}; // L, R, Z
    reg  [2:0] sh_before;
    wire       page_key_press = open_r && !asking_r && !buttons[11] && !buttons[10]
                             && (|(sh_keys & ~sh_before));

    // Combine analog stick with D-pad only after menu was already open (prevents false press on open edge).
    wire [3:0] nav_dir = (open_r && open_prev) ? ({buttons[3], buttons[2], buttons[1], buttons[0]} | stick_dir)
                                               :  {buttons[3], buttons[2], buttons[1], buttons[0]};
    wire [5:0] keys  = {buttons[9], buttons[8], nav_dir[1:0], nav_dir[2], nav_dir[3]};
    reg  [5:0] keys_before;
    reg  [1:0] held_before;
    reg  [5:0] press;
    reg        next, change;
    reg [25:0] combo_time, tick;
    reg [27:0] rst_combo_time;
    reg [4:0]  inact_sec;
    reg [1:0]  toast_sec;
    reg        combo_done, combo_used, rst_combo_done;
    reg        flash_applied, s2_boot_rst, reset_d;
    reg        mode_armed;
    reg [2:0]  last_mode;
    reg  [1:0] previous;
    reg  [1:0] cdc_hold;

    function [1:0] prof_bucket(input [2:0] m);
        if (m[1])      prof_bucket = 2'd0; // 480p / 576p
        else if (m[0]) prof_bucket = 2'd1; // 480i / 576i
        else           prof_bucket = 2'd2; // 240p / 288p
    endfunction

    wire [1:0]  bucket   = prof_bucket(last_mode);
    wire [10:0] cur_prof = {edge_r, scan_r, mask_r, deint_r, zoom_r};
    assign flash_save_data = {
        res_r, wide_r, edge_r, scan_r, mask_r, deint_r, tv_r, bt709_r,
        color_r, zoom_r, hdmi_r, pat_r, aroute_r, again_r, i2s_r, auto_prof_r,
        auto_prof_r && mode_armed && bucket == 2'd0 ? cur_prof : prof0,     // the profile in use is the settings themselves
        auto_prof_r && mode_armed && bucket == 2'd1 ? cur_prof : prof1,
        auto_prof_r && mode_armed && bucket == 2'd2 ? cur_prof : prof2, preset_r, 13'd0
    };

    reg  [49:0] prev_cfg;
    wire [49:0] cur_cfg = {
        res_r, wide_r, edge_r, scan_r, mask_r, deint_r, tv_r, bt709_r,
        color_r, zoom_r, hdmi_r, pat_r, aroute_r, again_r, i2s_r, auto_prof_r, preset_r,
        open_r, asking_r, page_r, toast_r, flash_saved_r,
        line_r, offered_r, seconds_r, pad_seen_r
    };
    assign {
        resolution, wide, edge_mode, scan_mode, mask_mode, deint_ela, tv_range, bt709,
        color_prof, zoom_mode, hdmi_mode, test_pat, aud_route, aud_gain, i2s_delay, auto_prof, preset,
        open, asking, page, toast, flash_saved,
        line, offered, seconds, pad_seen
    } = prev_cfg;

    wire any_activity = (|press) || next || change || page_key_press;

    task load_defaults;
        begin
            res_r     <= first_resolution; previous <= first_resolution; offered_r <= first_resolution;
            wide_r    <= first_wide;
            edge_r    <= first_edge;
            scan_r    <= first_scan;
            mask_r    <= first_mask;
            deint_r   <= first_deint;
            tv_r      <= first_tv_range;
            bt709_r   <= first_bt709;
            color_r   <= first_color_prof;
            zoom_r    <= first_zoom;
            hdmi_r    <= first_hdmi;
            pat_r     <= first_test_pat;
            aroute_r  <= first_aud_route;
            again_r   <= first_aud_gain;
            i2s_r     <= first_i2s_delay;
            auto_prof_r <= 1'b0;
            preset_r  <= 3'd0;
            prof0     <= {first_edge, first_scan, first_mask, first_deint, first_zoom};
            prof1     <= {first_edge, first_scan, first_mask, first_deint, first_zoom};
            prof2     <= {first_edge, first_scan, first_mask, first_deint, first_zoom};
            flash_saved_r <= 1'b0;
        end
    endtask

    // ULTRA without ELA: with it the learned filter is off in 480i and 576i, and the picture is 1.1 dB further from a true one
    task apply_preset(input [2:0] p);
        begin
            preset_r <= p;
            case (p)
                3'd1: begin edge_r <= 2'd0; scan_r <= 2'd0; mask_r <= 3'd0; deint_r <= 1'b1; tv_r <= 1'b0; bt709_r <= 1'b0; color_r <= 3'd0; zoom_r <= 3'd0; end // HD PURE
                3'd2: begin edge_r <= 2'd3; scan_r <= 2'd0; mask_r <= 3'd0; deint_r <= 1'b0; tv_r <= 1'b0; bt709_r <= 1'b0; color_r <= 3'd6; zoom_r <= 3'd0; end // HD ULTRA
                3'd3: begin edge_r <= 2'd2; scan_r <= 2'd2; mask_r <= 3'd1; deint_r <= 1'b1; tv_r <= 1'b0; bt709_r <= 1'b0; color_r <= 3'd1; zoom_r <= 3'd0; end // CRT PVM
                3'd4: begin edge_r <= 2'd1; scan_r <= 2'd1; mask_r <= 3'd2; deint_r <= 1'b1; tv_r <= 1'b0; bt709_r <= 1'b0; color_r <= 3'd3; zoom_r <= 3'd0; end // CRT TV
                3'd5: begin edge_r <= 2'd0; scan_r <= 2'd3; mask_r <= 3'd4; deint_r <= 1'b1; tv_r <= 1'b0; bt709_r <= 1'b0; color_r <= 3'd1; zoom_r <= 3'd0; end // CRT BVM
                3'd6: begin edge_r <= 2'd0; scan_r <= 2'd0; mask_r <= 3'd5; deint_r <= 1'b1; tv_r <= 1'b0; bt709_r <= 1'b0; color_r <= 3'd4; zoom_r <= 3'd1; end // GBP LCD
                3'd7: begin edge_r <= 2'd3; scan_r <= 2'd0; mask_r <= 3'd0; deint_r <= 1'b0; tv_r <= 1'b0; bt709_r <= 1'b0; color_r <= 3'd0; zoom_r <= 3'd0; end // HD RAISR
                default: ;
            endcase
            flash_saved_r <= 1'b0;
        end
    endtask

    task apply_prof(input [10:0] p);
        begin
            edge_r  <= p[10:9];
            scan_r  <= p[8:7];
            mask_r  <= p[6:4];
            deint_r <= p[3];
            zoom_r  <= p[2:0] == 3'd4 ? 3'd0 : p[2:0];
            if (p != cur_prof) preset_r <= 3'd0;
        end
    endtask

    task trigger_toast;
        begin
            if (!open_r) begin
                toast_r   <= 1'b1;
                toast_sec <= 2'd2;
            end
        end
    endtask

    always @(posedge clk54) begin
        reset_d        <= reset;
        pad_seen_r     <= pad_connected;
        open_prev      <= open_r;
        keys_before    <= keys;
        sh_before      <= sh_keys;
        held_before    <= held;
        press          <= keys & ~keys_before;
        next           <= held[0] && !held_before[0];
        change         <= held[1] && !held_before[1];
        combo_done     <= 1'b0;
        rst_combo_done <= 1'b0;
        flash_save_req <= 1'b0;

        if (!combo) begin
            combo_time <= 26'd0;
            combo_used <= 1'b0;
        end else if (!combo_used && combo_time != SECOND) begin
            combo_time <= combo_time + 26'd1;
            combo_done <= combo_time == SECOND - 1;
        end

        if (!rst_combo) rst_combo_time <= 28'd0;
        else if (rst_combo_time != SECOND * 3) begin
            rst_combo_time <= rst_combo_time + 28'd1;
            rst_combo_done <= rst_combo_time == SECOND * 3 - 1;
        end

        tick <= tick == SECOND - 1 ? 26'd0 : tick + 26'd1;
        if (reset) begin
            load_defaults;
            open_r <= 1'b0; open_prev <= 1'b0; asking_r <= 1'b0; page_r <= 1'b0;
            toast_r <= 1'b0; toast_sec <= 2'd0; line_r <= 4'd0; seconds_r <= 4'd0;
            press <= 6'd0; next <= 1'b0; change <= 1'b0;
            combo_time <= 26'd0; combo_used <= 1'b0; rst_combo_time <= 28'd0;
            tick <= 26'd0; inact_sec <= 5'd0;
            flash_applied <= 1'b0; s2_boot_rst <= 1'b0;
            mode_armed <= 1'b0; last_mode <= input_mode;
            pad_seen_r <= 1'b0; cfg_tog <= 1'b0; cdc_hold <= 2'd0;
            prev_cfg <= {
                first_resolution, first_wide, first_edge, first_scan, first_mask, first_deint, first_tv_range, first_bt709,
                first_color_prof, first_zoom, first_hdmi, first_test_pat, first_aud_route, first_aud_gain, first_i2s_delay, 1'b0, 3'd0,
                1'b0, 1'b0, 1'b0, 1'b0, 1'b0,
                4'd0, first_resolution, 4'd0, 1'b0
            };
        end else begin
            if (reset_d && board1[1]) s2_boot_rst <= 1'b1;

            // Flash boot load (once, unless S2 was held at boot for factory reset)
            if (flash_load_valid && !flash_applied) begin
                flash_applied <= 1'b1;
                if (!s2_boot_rst) begin
                    res_r       <= flash_load_data[79:78]; offered_r <= flash_load_data[79:78]; previous <= flash_load_data[79:78];
                    wide_r      <= flash_load_data[77];
                    edge_r      <= flash_load_data[76:75];
                    scan_r      <= flash_load_data[74:73];
                    mask_r      <= flash_load_data[72:70];
                    deint_r     <= flash_load_data[69];
                    tv_r        <= flash_load_data[68];
                    bt709_r     <= flash_load_data[67];
                    color_r     <= flash_load_data[66:64];
                    zoom_r      <= flash_load_data[63:61] == 3'd4 ? 3'd0 : flash_load_data[63:61];   // 4 was GBP, now gone
                    hdmi_r      <= flash_load_data[60:59];
                    pat_r       <= flash_load_data[58:56];
                    aroute_r    <= flash_load_data[55:54];
                    again_r     <= flash_load_data[53:51];
                    i2s_r       <= flash_load_data[50];
                    auto_prof_r <= flash_load_data[49];
                    prof0       <= flash_load_data[48:38];
                    prof1       <= flash_load_data[37:27];
                    prof2       <= flash_load_data[26:16];
                    preset_r    <= flash_load_data[15:13];
                end else
                    flash_save_req <= 1'b1;     // or the settings just left behind would be back at the next start
            end
            if (flash_save_done) flash_saved_r <= 1'b1;

            // Hold-off >= 4 clk54 cycles before toggling cfg_tog; outputs stay frozen in prev_cfg.
            if (cdc_hold != 2'd0)
                cdc_hold <= cdc_hold - 2'd1;
            else if (cur_cfg != prev_cfg) begin
                prev_cfg <= cur_cfg;
                cfg_tog  <= !cfg_tog;
                cdc_hold <= 2'd3;
            end

            // Mode-change toast + optional auto-profiles (ONLY armed AFTER initial lock -> never breaks single-mode pixel checks!)
            if (!mode_armed) begin
                if (shown_54) begin
                    mode_armed <= 1'b1;
                    last_mode  <= input_mode;
                    if (auto_prof_r) case (prof_bucket(input_mode))
                        2'd0: apply_prof(prof0);
                        2'd1: apply_prof(prof1);
                        default: apply_prof(prof2);
                    endcase
                end
            end else if (input_mode != last_mode) begin
                last_mode <= input_mode;
                trigger_toast;
                if (auto_prof_r) begin
                    case (prof_bucket(last_mode))
                        2'd0: prof0 <= cur_prof;
                        2'd1: prof1 <= cur_prof;
                        default: prof2 <= cur_prof;
                    endcase
                    case (prof_bucket(input_mode))
                        2'd0: apply_prof(prof0);
                        2'd1: apply_prof(prof1);
                        default: apply_prof(prof2);
                    endcase
                end
            end

            // Toast countdown
            if (toast_r && tick == SECOND - 1) begin
                if (toast_sec <= 2'd1) begin toast_r <= 1'b0; toast_sec <= 2'd0; end
                else toast_sec <= toast_sec - 2'd1;
            end

            // Factory reset via L+R+X+Y+Start held 3 s
            if (rst_combo_done) begin
                load_defaults;
                flash_save_req <= 1'b1;
                open_r <= 1'b0; asking_r <= 1'b0; page_r <= 1'b0;
                trigger_toast;
            end

            // UART command overrides (direct in clk54, zero extra CDC)
            if (uart_cmd_stb) begin
                flash_saved_r <= 1'b0;
                case (uart_cmd_id)
                    "r": if (uart_cmd_val <= 4'd2) begin res_r <= uart_cmd_val[1:0]; offered_r <= uart_cmd_val[1:0]; end
                    "w": wide_r      <= uart_cmd_val[0];
                    "e": if (uart_cmd_val <= 4'd3) begin edge_r   <= uart_cmd_val[1:0]; preset_r <= 3'd0; end
                    "k": if (uart_cmd_val <= 4'd3) begin scan_r   <= uart_cmd_val[1:0]; preset_r <= 3'd0; end
                    "m": if (uart_cmd_val <= 4'd5) begin mask_r   <= uart_cmd_val[2:0]; preset_r <= 3'd0; end
                    "d": begin deint_r <= uart_cmd_val[0]; preset_r <= 3'd0; end
                    "v": begin tv_r    <= uart_cmd_val[0]; preset_r <= 3'd0; end
                    "b": begin bt709_r <= uart_cmd_val[0]; preset_r <= 3'd0; end
                    "c": if (uart_cmd_val <= 4'd7) begin color_r  <= uart_cmd_val[2:0]; preset_r <= 3'd0; end
                    "z": if (uart_cmd_val <= 4'd3) begin zoom_r   <= uart_cmd_val[2:0]; preset_r <= 3'd0; end
                    "q": if (uart_cmd_val >= 4'd1 && uart_cmd_val <= 4'd7) apply_preset(uart_cmd_val[2:0]);
                    "h": if (uart_cmd_val <= 4'd2) hdmi_r   <= uart_cmd_val[1:0];
                    "p": if (uart_cmd_val <= 4'd4) pat_r    <= uart_cmd_val[2:0];
                    "a": if (uart_cmd_val <= 4'd3) aroute_r <= uart_cmd_val[1:0];
                    "g": if (uart_cmd_val <= 4'd7) again_r  <= uart_cmd_val[2:0];
                    "i": i2s_r       <= uart_cmd_val[0];
                    "f": begin
                        if (!auto_prof_r && uart_cmd_val[0]) begin prof0 <= cur_prof; prof1 <= cur_prof; prof2 <= cur_prof; end
                        auto_prof_r <= uart_cmd_val[0];
                    end
                    "s": if (!asking_r) flash_save_req <= 1'b1;        // not a resolution that nobody has confirmed
                    "X": load_defaults;
                    default: ;
                endcase
                trigger_toast;
            end

            // Main OSD state machine
            if (asking_r) begin
                inact_sec <= 5'd0; toast_r <= 1'b0;
                if (press[YES] || change) begin
                    asking_r <= 1'b0; open_r <= 1'b0;
                end else if (press[NO] || next || (tick == SECOND - 1 && seconds_r == 4'd1)) begin
                    asking_r <= 1'b0; res_r <= previous; offered_r <= previous;
                end else if (tick == SECOND - 1)
                    seconds_r <= seconds_r - 4'd1;
            end else if (!open_r) begin
                inact_sec <= 5'd0;
                // Quick GameCube-safe hotkeys while OSD is closed: L+R+X+Y + D-pad
                if (combo && press[LEFT])       begin wide_r <= !wide_r; combo_time <= 26'd0; combo_used <= 1'b1; trigger_toast; end
                else if (combo && press[RIGHT]) begin edge_r <= edge_r + 2'd1; preset_r <= 3'd0; combo_time <= 26'd0; combo_used <= 1'b1; trigger_toast; end
                else if (combo && press[DOWN])  begin scan_r <= scan_r + 2'd1; preset_r <= 3'd0; combo_time <= 26'd0; combo_used <= 1'b1; trigger_toast; end
                else if (combo && press[UP])    begin mask_r <= mask_r == 3'd5 ? 3'd0 : mask_r + 3'd1; preset_r <= 3'd0; combo_time <= 26'd0; combo_used <= 1'b1; trigger_toast; end
                else if (combo_done || next)    begin open_r <= 1'b1; page_r <= 1'b0; line_r <= 4'd0; offered_r <= res_r; toast_r <= 1'b0; flash_saved_r <= 1'b0; combo_used <= 1'b1; end
            end else begin
                toast_r <= 1'b0;
                if (any_activity) inact_sec <= 5'd0;
                else if (tick == SECOND - 1) begin
                    if (inact_sec == 5'd29) begin open_r <= 1'b0; inact_sec <= 5'd0; end
                    else inact_sec <= inact_sec + 5'd1;
                end

                if (combo_done)               begin open_r <= 1'b0; combo_used <= 1'b1; end
                else if (page_key_press)      begin page_r <= !page_r; line_r <= 4'd0; flash_saved_r <= 1'b0; end
                else if (press[UP])           line_r <= line_r == 4'd0 ? 4'd9 : line_r - 4'd1;
                else if (next && line_r == 4'd9) begin page_r <= !page_r; line_r <= 4'd0; flash_saved_r <= 1'b0; end // no L or R on the board
                else if (press[DOWN] || next) line_r <= line_r == 4'd9 ? 4'd0 : line_r + 4'd1;
                else if (press[NO])           open_r <= 1'b0;
                else if (!page_r) case (line_r)
                    4'd0: begin // SCREEN
                        if (press[RIGHT] || change) offered_r <= offered_r == 2'd2 ? 2'd0 : offered_r + 2'd1;
                        else if (press[LEFT])       offered_r <= offered_r == 2'd0 ? 2'd2 : offered_r - 2'd1;
                        else if (press[YES])        line_r <= 4'd9;
                    end
                    4'd1: if (press[RIGHT] || press[LEFT] || press[YES] || change) begin wide_r <= !wide_r; flash_saved_r <= 1'b0; end
                    4'd2: begin // EDGES
                        if (press[RIGHT] || press[YES] || change) begin edge_r <= edge_r + 2'd1; preset_r <= 3'd0; flash_saved_r <= 1'b0; end
                        else if (press[LEFT])                     begin edge_r <= edge_r - 2'd1; preset_r <= 3'd0; flash_saved_r <= 1'b0; end
                    end
                    4'd3: begin // SCAN
                        if (press[RIGHT] || press[YES] || change) begin scan_r <= scan_r + 2'd1; preset_r <= 3'd0; flash_saved_r <= 1'b0; end
                        else if (press[LEFT])                     begin scan_r <= scan_r - 2'd1; preset_r <= 3'd0; flash_saved_r <= 1'b0; end
                    end
                    4'd4: begin // MASK (0..5)
                        if (press[RIGHT] || press[YES] || change) begin mask_r <= mask_r == 3'd5 ? 3'd0 : mask_r + 3'd1; preset_r <= 3'd0; flash_saved_r <= 1'b0; end
                        else if (press[LEFT])                     begin mask_r <= mask_r == 3'd0 ? 3'd5 : mask_r - 3'd1; preset_r <= 3'd0; flash_saved_r <= 1'b0; end
                    end
                    4'd5: if (press[RIGHT] || press[LEFT] || press[YES] || change) begin deint_r <= !deint_r; preset_r <= 3'd0; flash_saved_r <= 1'b0; end
                    4'd6: if (press[RIGHT] || press[LEFT] || press[YES] || change) begin tv_r    <= !tv_r;    preset_r <= 3'd0; flash_saved_r <= 1'b0; end
                    4'd7: begin // HDMI
                        if (press[RIGHT] || press[YES] || change) begin hdmi_r <= hdmi_r == 2'd2 ? 2'd0 : hdmi_r + 2'd1; flash_saved_r <= 1'b0; end
                        else if (press[LEFT])                     begin hdmi_r <= hdmi_r == 2'd0 ? 2'd2 : hdmi_r - 2'd1; flash_saved_r <= 1'b0; end
                    end
                    4'd8: begin // TEST
                        if (press[RIGHT] || press[YES] || change) begin pat_r <= pat_r == 3'd4 ? 3'd0 : pat_r + 3'd1; flash_saved_r <= 1'b0; end
                        else if (press[LEFT])                     begin pat_r <= pat_r == 3'd0 ? 3'd4 : pat_r - 3'd1; flash_saved_r <= 1'b0; end
                    end
                    default: if (press[YES] || change) begin // OK
                        if (offered_r == res_r) open_r <= 1'b0;
                        else begin
                            previous <= res_r; res_r <= offered_r;
                            asking_r <= 1'b1; seconds_r <= 4'd15; tick <= 26'd0;
                        end
                    end
                endcase else case (line_r)
                    4'd0: begin // PRESET (1..7 one-click styles; manual tweak resets to 0 CUSTOM)
                        if (press[RIGHT] || press[YES] || change) apply_preset((preset_r == 3'd7 || preset_r == 3'd0) ? 3'd1 : preset_r + 3'd1);
                        else if (press[LEFT])                     apply_preset((preset_r <= 3'd1) ? 3'd7 : preset_r - 3'd1);
                    end
                    4'd1: begin // COLOR (0..7)
                        if (press[RIGHT] || press[YES] || change) begin color_r <= color_r + 3'd1; preset_r <= 3'd0; flash_saved_r <= 1'b0; end
                        else if (press[LEFT])                     begin color_r <= color_r - 3'd1; preset_r <= 3'd0; flash_saved_r <= 1'b0; end
                    end
                    4'd2: begin // ZOOM (0..4)
                        if (press[RIGHT] || press[YES] || change) begin zoom_r <= zoom_r == 3'd3 ? 3'd0 : zoom_r + 3'd1; preset_r <= 3'd0; flash_saved_r <= 1'b0; end
                        else if (press[LEFT])                     begin zoom_r <= zoom_r == 3'd0 ? 3'd3 : zoom_r - 3'd1; preset_r <= 3'd0; flash_saved_r <= 1'b0; end
                    end
                    4'd3: if (press[RIGHT] || press[LEFT] || press[YES] || change) begin bt709_r <= !bt709_r; preset_r <= 3'd0; flash_saved_r <= 1'b0; end
                    4'd4: begin // AUDIO ROUTE (0..3)
                        if (press[RIGHT] || press[YES] || change) begin aroute_r <= aroute_r + 2'd1; flash_saved_r <= 1'b0; end
                        else if (press[LEFT])                     begin aroute_r <= aroute_r - 2'd1; flash_saved_r <= 1'b0; end
                    end
                    4'd5: begin // GAIN (0..7)
                        if (press[RIGHT] || press[YES] || change) begin again_r <= again_r + 3'd1; flash_saved_r <= 1'b0; end
                        else if (press[LEFT])                     begin again_r <= again_r - 3'd1; flash_saved_r <= 1'b0; end
                    end
                    4'd6: if (press[RIGHT] || press[LEFT] || press[YES] || change) begin i2s_r <= !i2s_r; flash_saved_r <= 1'b0; end
                    4'd7: if (press[RIGHT] || press[LEFT] || press[YES] || change) begin
                        if (!auto_prof_r) begin prof0 <= cur_prof; prof1 <= cur_prof; prof2 <= cur_prof; end
                        auto_prof_r <= !auto_prof_r; flash_saved_r <= 1'b0;
                    end
                    4'd8: if (press[RIGHT] || press[LEFT] || press[YES] || change) begin // SAVE FLASH
                        flash_save_req <= 1'b1;     // SAVED appears when it is written
                        flash_saved_r  <= 1'b0;
                    end
                    default: if (press[YES] || change) begin // DEFAULTS
                        load_defaults;
                        if (res_r != first_resolution) begin    // this screen may not show it: ask, as for SCREEN
                            previous <= res_r;
                            asking_r <= 1'b1; seconds_r <= 4'd15; tick <= 26'd0;
                        end
                    end
                endcase
            end
        end
    end
endmodule
