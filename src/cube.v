// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
// From the wires of the console to the three HDMI words and clock word.
// Supports 1280x720 (half=1, 148.35 MHz), 1920x1080 (148.35 MHz), and 1920x1440 (178.02 MHz),
// with atomic toggle CDC, 16:9 widescreen, CRISP (with RGB565 dither coring), 5-dir ELA,
// bloom-preserving CRT scanlines & phosphor masks (0..5), 1D color LUTs (0..7), zoom/crop (0..4),
// Full/TV-Limited RGB, BT.601/BT.709, BARS/GRID/PLUGE/CHECK, 32/48 kHz auto-detect Audio Pro
// (route/gain/soft-clip/VU), SPD & ALLM HDMI InfoFrames, 2-page GameCube OSD + toast HUD,
// SPI NOR Flash persistence, and USB-C UART telemetry/control bridge.
module cube #(
    parameter SECOND = 54_000_000
) (
    input  wire       clk54,
    input  wire [7:0] data,
    input  wire       csel,
    input  wire       bit_clock, side, bit_in,
    input  wire       i2s_delay,        // default 0: GC DOL-001 0-BCLK, 1: Philips 1-BCLK I2S
    input  wire       pad_wire,
    input  wire [1:0] board,            // 1 when pressed: next (S1), change (S2)
    input  wire [1:0] first_resolution, // 0: 720p, 1: 1080p, 2: 1440p
    input  wire [1:0] first_edge,       // 0: SHARP, 1: SMOOTH, 2: CRISP
    input  wire       first_wide,
    input  wire [1:0] first_scan,
    input  wire [2:0] first_mask,       // 0: OFF, 1: GRILLE, 2: SLOT, 3: SHADOW, 4: RGB 3PX, 5: LCD GRID
    input  wire       first_deint,
    input  wire       first_tv_range,
    input  wire       first_bt709,      // 0: BT.601, 1: BT.709 color matrix
    input  wire [2:0] first_color_prof, // 0..7 1D gamma/color LUT presets
    input  wire [2:0] first_zoom,       // 0: FIT, 1: INT, 2: CROP640, 3: CROP704, 4: GBP
    input  wire [1:0] first_hdmi,       // 0: GAME, 1: ALLM, 2: DVI
    input  wire [2:0] first_test_pat,   // 0: OFF, 1: BARS, 2: GRID, 3: PLUGE, 4: CHECK
    input  wire [1:0] first_aud_route,  // 0: STEREO, 1: SWAP, 2: MONO, 3: MUTE
    input  wire [2:0] first_aud_gain,   // 0: 0dB, 1:+3, 2:+6, 3:+9, 4:+12, 5:-3, 6:-6, 7:-12 dB
    input  wire       uart_rx,
    output wire       uart_tx,
    output wire       flash_cs_n,
    output wire       flash_sclk,
    output wire       flash_mosi,
    input  wire       flash_miso,
    input  wire       menu_reset,
    input  wire       clk,
    input  wire       reset,
    input  wire       sound_on,
    output wire       fast_clk,         // 1 when 1920x1440 needs 178.02 MHz
    output wire [9:0] tmds0, tmds1, tmds2, tmds_clock,
    output reg        shown
);
    // ------------------------------------------------------------ console input (clk54)
    wire        write, write_first, write_last, started, pal, fast, interlaced, lower, mode_tog54, short_240p;
    wire [5:0]  write_row;
    wire [9:0]  write_column;
    wire [15:0] write_point;
    cube_port port (clk54, data, csel, write, write_row, write_column, write_point, write_first, write_last, started,
                    pal, fast, interlaced, lower, mode_tog54, short_240p);

    // ------------------------------------------------------------ feedback CDC (clk -> clk54)
    wire       aud_active, aud_32k;
    wire [2:0] vu_l, vu_r;
    wire       vu_clip, vu_tog;
    reg [1:0]  shown_s54, aud_act_s54, aud_32k_s54;
    reg [2:0]  vu_tog_s54;
    reg [2:0]  vu_l_54, vu_r_54;
    reg        vu_clip_54;
    always @(posedge clk54) begin
        shown_s54   <= {shown_s54[0], shown};
        aud_act_s54 <= {aud_act_s54[0], aud_active};
        aud_32k_s54 <= {aud_32k_s54[0], aud_32k};
        vu_tog_s54  <= {vu_tog_s54[1:0], vu_tog};
        if (menu_reset) begin
            vu_l_54 <= 3'd0; vu_r_54 <= 3'd0; vu_clip_54 <= 1'b0;
        end else if (vu_tog_s54[2] != vu_tog_s54[1]) begin
            vu_l_54    <= vu_l;
            vu_r_54    <= vu_r;
            vu_clip_54 <= vu_clip;
        end
    end

    // ------------------------------------------------------------ SPI Flash persistence & UART bridge (clk54)
    wire        flash_boot_done, flash_load_valid, flash_busy, flash_save_done, flash_save_req;
    wire [79:0] flash_load_data, flash_save_data;
    flash_cfg flash (
        clk54, menu_reset, flash_save_req, flash_save_data,
        flash_boot_done, flash_load_valid, flash_load_data, flash_busy, flash_save_done,
        flash_cs_n, flash_sclk, flash_mosi, flash_miso
    );

    wire [1:0] resolution54, edge54, scan54, hdmi54, aroute54, menu_offered;
    wire [2:0] mask54, color54, zoom54, pat54, again54, preset54;
    wire [3:0] menu_line, menu_seconds;
    wire       wide54, deint54, tv54, bt709_54, i2s54, aprof54;
    wire       menu_open, menu_asking, menu_page, menu_toast, menu_saved, pad_seen54, cfg_tog54;
    wire       uart_cmd_stb;
    wire [7:0] uart_cmd_id;
    wire [3:0] uart_cmd_val;

    uart_bridge uart (
        clk54, menu_reset, uart_rx, uart_tx,
        resolution54, wide54, edge54, scan54, mask54, deint54, tv54, bt709_54,
        color54, zoom54, hdmi54, pat54, aroute54, again54, i2s54, aprof54, preset54,
        {pal, fast, interlaced}, shown_s54[1], pad_seen54, aud_act_s54[1], aud_32k_s54[1],
        vu_l_54, vu_r_54, vu_clip_54,
        uart_cmd_stb, uart_cmd_id, uart_cmd_val
    );

    // ------------------------------------------------------------ settings & 2-page menu (clk54)
    menu #(.SECOND(SECOND)) menu (
        clk54, menu_reset,
        first_resolution, first_edge, first_wide, first_scan, first_mask,
        first_deint, first_tv_range, first_bt709, first_color_prof, first_zoom,
        first_hdmi, first_test_pat, first_aud_route, first_aud_gain, i2s_delay,
        pad_wire, board,
        {pal, fast, interlaced}, shown_s54[1],
        flash_load_valid && flash_boot_done, flash_load_data, flash_save_done,     // the last record, not the first found
        uart_cmd_stb, uart_cmd_id, uart_cmd_val,
        resolution54, wide54, edge54, scan54, mask54, deint54, tv54, bt709_54,
        color54, zoom54, hdmi54, pat54, aroute54, again54, i2s54, aprof54, preset54,
        menu_open, menu_asking, menu_page, menu_toast, menu_saved,
        menu_line, menu_offered, menu_seconds, pad_seen54,
        flash_save_req, flash_save_data, cfg_tog54
    );
    assign fast_clk = resolution54 == 2'd2;

    // ------------------------------------------------------------ atomic toggle CDC (clk54 -> clk)
    reg [2:0] cfg_sync, mode_sync;
    reg [1:0] res_in, res_prev, edge_c, scan_c, hdmi_c, aroute_c, menu_offered_c;
    reg [2:0] mask_c, color_c, zoom_c, pat_c, again_c, preset_c;
    reg [3:0] menu_line_c, menu_seconds_c;
    reg       wide_c, deint_c, tv_c, bt709_c, i2s_c, aprof_c;
    reg       menu_open_c, menu_asking_c, menu_page_c, menu_toast_c, menu_saved_c, pad_seen_c;
    reg       pal_c, fast_c, interlaced_c, lower_c, short_240p_c;
    reg [3:0] res_chg_d;
    reg       res_restart;
    reg [2:0] kind;
    always @(posedge clk) begin
        cfg_sync  <= {cfg_sync[1:0], cfg_tog54};
        mode_sync <= {mode_sync[1:0], mode_tog54};
        if (reset) begin
            res_in         <= resolution54;
            res_prev       <= resolution54;
            wide_c         <= wide54;
            edge_c         <= edge54;
            scan_c         <= scan54;
            mask_c         <= mask54;
            deint_c        <= deint54;
            tv_c           <= tv54;
            bt709_c        <= bt709_54;
            color_c        <= color54;
            zoom_c         <= zoom54;
            hdmi_c         <= hdmi54;
            pat_c          <= pat54;
            aroute_c       <= aroute54;
            again_c        <= again54;
            i2s_c          <= i2s54;
            aprof_c        <= aprof54;
            preset_c       <= preset54;
            menu_open_c    <= menu_open;
            menu_asking_c  <= menu_asking;
            menu_page_c    <= menu_page;
            menu_toast_c   <= menu_toast;
            menu_saved_c   <= menu_saved;
            menu_line_c    <= menu_line;
            menu_offered_c <= menu_offered;
            menu_seconds_c <= menu_seconds;
            pad_seen_c     <= pad_seen54;
            pal_c          <= pal;
            fast_c         <= fast;
            interlaced_c   <= interlaced;
            lower_c        <= lower;
            short_240p_c   <= short_240p;
            res_chg_d      <= 4'd0;
            res_restart    <= 1'b0;
        end else begin
            res_prev    <= res_in;
            // Delay res_restart 4 clocks so formats/hdmi_tx settle h_end/v_last first.
            res_chg_d   <= {res_chg_d[2:0], res_in != res_prev};
            res_restart <= res_chg_d[3];
            if (cfg_sync[2] != cfg_sync[1]) begin
                res_in         <= resolution54;
                wide_c         <= wide54;
                edge_c         <= edge54;
                scan_c         <= scan54;
                mask_c         <= mask54;
                deint_c        <= deint54;
                tv_c           <= tv54;
                bt709_c        <= bt709_54;
                color_c        <= color54;
                zoom_c         <= zoom54;
                hdmi_c         <= hdmi54;
                pat_c          <= pat54;
                aroute_c       <= aroute54;
                again_c        <= again54;
                i2s_c          <= i2s54;
                aprof_c        <= aprof54;
                preset_c       <= preset54;
                menu_open_c    <= menu_open;
                menu_asking_c  <= menu_asking;
                menu_page_c    <= menu_page;
                menu_toast_c   <= menu_toast;
                menu_saved_c   <= menu_saved;
                menu_line_c    <= menu_line;
                menu_offered_c <= menu_offered;
                menu_seconds_c <= menu_seconds;
                pad_seen_c     <= pad_seen54;
            end
            if (mode_sync[2] != mode_sync[1]) begin
                pal_c        <= pal;
                fast_c       <= fast;
                interlaced_c <= interlaced;
                lower_c      <= lower;
                short_240p_c <= short_240p;
            end
        end
    end

    wire        half, v_neg;
    wire [11:0] h_active, h_total, h_sync, h_sync_end;
    wire [10:0] v_active, v_total, v_sync, v_sync_end;
    wire [4:0]  lines;
    wire [1:0]  stretch;
    wire [7:0]  shape, code;
    formats formats (
        clk, res_in, kind, wide_c, bt709_c, half, v_neg,
        h_active, h_total, h_sync, h_sync_end,
        v_active, v_total, v_sync, v_sync_end,
        lines, stretch, shape, code
    );

    // ------------------------------------------------------------ enlarge & translucent GameCube OSD (clk)
    wire        pf_write;
    wire [5:0]  pf_row;
    wire [9:0]  pf_col;
    wire [15:0] pf_point;
    pre_filter u_pre (
        clk54, menu_reset, (edge54 >= 2'd2), (edge54 == 2'd2), fast,
        write, write_first, write_last, write_row, write_column, write_point,
        pf_write, pf_row, pf_col, pf_point
    );

    localparam PIC_DELAY = 67;
    wire [11:0] x, x_ext;
    wire [10:0] y, y_ext;
    wire        even, odd;
    wire [23:0] pic_rgb;
    wire        menu_framed, menu_ink;
    wire [1:0]  menu_kind;
    reg         settle_pulse;
    enlarge #(.PICTURE_DELAY(PIC_DELAY)) enlarge (
        clk54, pf_write, pf_row, pf_col, pf_point,
        clk, shown, wide_c, edge_c, scan_c, mask_c, deint_c, tv_c, bt709_c, color_c, zoom_c, pat_c,
        pal_c, fast_c, interlaced_c, lower_c,
        res_in, h_active, v_total, settle_pulse, x_ext, y_ext, even, odd, pic_rgb
    );
    menu_view #(.DELAY(PIC_DELAY)) menu_view (
        clk, half, h_active, v_active, x_ext, y_ext,
        menu_open_c, menu_asking_c, menu_page_c, menu_toast_c, menu_saved_c,
        menu_line_c, menu_offered_c,
        wide_c, edge_c, scan_c, mask_c, deint_c, tv_c, bt709_c, color_c, zoom_c,
        hdmi_c, pat_c, aroute_c, again_c, i2s_c, aprof_c, preset_c, menu_seconds_c,
        pal_c, fast_c, interlaced_c, shown, pad_seen_c, aud_active, aud_32k, vu_l, vu_r,
        menu_framed, menu_ink, menu_kind
    );
    // Translucent GameCube-styled OSD blending: (pic_rgb >> 2) + tint (0 DSP, 0 overflow!)
    wire [7:0] pr = {2'b00, pic_rgb[23:18]};
    wire [7:0] pg = {2'b00, pic_rgb[15:10]};
    wire [7:0] pb = {2'b00, pic_rgb[7:2]};
    reg [23:0] rgb_out;
    always @(posedge clk) begin
        if (!menu_framed)
            rgb_out <= pic_rgb;
        else case (menu_kind)
            2'd3:    rgb_out <= 24'h8878D8;                                                  // crisp outer border
            2'd1:    rgb_out <= menu_ink ? 24'hFFFFFF : {pr + 8'h34, pg + 8'h20, pb + 8'h70}; // purple header / toast
            2'd2:    rgb_out <= menu_ink ? 24'h101028 : {pr + 8'h88, pg + 8'h78, pb + 8'hC0}; // bright lavender selection
            default: rgb_out <= menu_ink ? 24'hF4F4FF : {pr + 8'h10, pg + 8'h14, pb + 8'h28}; // translucent dark body
        endcase
    end

    // ------------------------------------------------------------ lock output frame to console
    reg [11:0] x_sync;
    reg [10:0] y_sync;
    reg        even_sync;
    reg        [2:0]  arrive;
    reg        [1:0]  lower_in;
    reg        [2:0]  kind_in0, kind_in;
    reg               arrived, near, restart, seen, shown_once;
    reg        [4:0]  moving;
    reg signed [12:0] ahead, past, early, error;
    reg        [11:0] h_near;
    reg        [10:0] v_last, v_before, v_settle;
    reg               on_last, beside, settle_y, settle_x, settle_match, kind_same;
    reg signed [3:0]  correction;
    reg        [4:0]  lines_c, extra;
    wire       [4:0]  corr_step = stretch >= 2'd2 ? 5'd1 : 5'd2;
    always @(posedge clk) begin
        x_sync       <= x_ext;
        y_sync       <= y_ext;
        even_sync    <= even;
        arrive       <= {arrive[1:0], started};
        arrived      <= arrive[2] != arrive[1];
        lower_in     <= {lower_in[0], lower_c};
        kind_in0     <= {short_240p_c, pal_c, !fast_c && !interlaced_c};
        kind_in      <= kind_in0;
        kind_same    <= kind == kind_in;
        h_near       <= h_total - 12'd10;
        v_last       <= v_total - 11'd1;
        v_before     <= v_total - 11'd2;
        v_settle     <= v_active + 11'd4;
        on_last      <= y_sync == v_last;
        beside       <= y_sync == v_last || y_sync == v_before;
        past         <= $signed({1'b0, x_sync}) + 13'sd10;
        early        <= $signed({1'b0, x_sync}) - $signed({1'b0, h_near});
        ahead        <= on_last ? past : early;
        near         <= beside && (&ahead[12:5] || ~|ahead[12:5]);
        error        <= ahead;
        moving       <= {moving[3:0], arrived && !lower_in[1] && (!near || !kind_same)};
        restart      <= moving[4];
        lines_c      <= lines;
        extra        <= lines_c + {correction[3], correction};
        settle_y     <= y_sync == v_settle;
        settle_x     <= x_sync == 12'd0 && even_sync;
        settle_match <= settle_y && settle_x;
        settle_pulse <= moving[3];
        if (reset) begin
            seen <= 1'b0; shown <= 1'b0; shown_once <= 1'b0; correction <= 4'sd0; kind <= 3'b000;
        end else if (arrived) begin
            seen       <= !lower_in[1] || (shown && kind_same);
            correction <= 4'sd0;
            if (!lower_in[1]) begin
                kind       <= kind_in;
                correction <= !near || !kind_same || lines == 5'd0 ? 4'sd0
                            : error > 13'sd2 ? $signed(corr_step[3:0])
                            : error < -13'sd2 ? -$signed(corr_step[3:0]) : 4'sd0;
            end
        end else if (settle_match) begin
            settle_pulse <= 1'b1;
            shown        <= seen;
            if (seen) shown_once <= 1'b1;
            seen         <= 1'b0;
        end
    end

    // ------------------------------------------------------------ Audio Pro & HDMI output (clk)
    wire        strobe, aud_flush;
    wire [15:0] left, right;
    wire [19:0] cts;
    wire        aud_mute    = shown_once && !shown;
    wire        tx_sound_on = sound_on && (hdmi_c != 2'd2);
    wire        tx_allm     = (hdmi_c == 2'd1);
    // The screen is told to show nothing for a change of resolution: 3 pictures, as the packet leaves once a picture
    reg  [1:0]  mute_left = 2'd0;       // in pictures
    reg         tx_avmute = 1'b0;
    always @(posedge clk) begin
        tx_avmute <= mute_left != 2'd0;
        if (reset)                                   mute_left <= 2'd0;
        else if (res_restart)                        mute_left <= 2'd3;
        else if (settle_match && mute_left != 2'd0)  mute_left <= mute_left - 2'd1;
    end
    cube_sound sound (
        clk, reset, res_in, half, aud_mute, i2s_c, again_c, aroute_c,
        bit_clock, side, bit_in,
        strobe, left, right, cts, aud_active, aud_32k, aud_flush,
        vu_l, vu_r, vu_clip, vu_tog
    );
    hdmi_tx #(.PICTURE_DELAY(PIC_DELAY + 1)) tx (
        clk, reset, half,
        h_active, h_total, h_sync, h_sync_end,
        v_active, v_total, v_sync, v_sync_end,
        extra, stretch, shape, code, restart || res_restart, tx_sound_on, tv_c, aud_32k, tx_allm, tx_avmute, aud_flush, v_neg,
        x, y, x_ext, y_ext, even, odd, rgb_out, cts, strobe, left, right,
        tmds0, tmds1, tmds2, tmds_clock
    );
endmodule
